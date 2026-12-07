# 排障

## 构建

**`npm view failed` / 版本解析拿到 `latest`**

在基座容器里执行 `npm view <pkg> version` 失败（网络或 registry 不通）时，脚本会回退到 `latest`。先看构建日志里 `解析 <pkg> 版本` 那几行，确认是否报错；需要固定版本时直接传 `--build-arg PNPM_VERSION=<版本>`。

**缓存报错后仍失败**

`cache-from` 的 manifest 不可读时会自动去掉缓存重试一次。若仍失败，设 `CACHE=off` 做一次全量构建；恢复后再打开缓存。

**多架构构建报 `exec format error`**

CI 不需要本机 QEMU：CNB 与 GitHub 都在原生 amd64 / arm64 Runner 上构建，不做跨架构模拟。只有在自己机器上跨架构构建或运行时才需要注册 binfmt：

```bash
docker run --privileged --rm tonistiigi/binfmt --install arm64
```

**`unexpected EOF` / manifest 写入失败**

网络抖动导致推 manifest 中断。CNB 侧用 registry API 直接 PUT manifest，GitHub 侧 `imagetools create` 有 3 次重试；连续失败时重新触发构建即可。

**GitHub 403 `permission_denied` / `denied`**

`GITHUB_TOKEN` 缺少 `packages: write`。检查 workflow 的 `permissions`。

**CNB 推送 401**

`registry_auth` 拿到的 token 过期或环境变量缺失。确认 `CNB_DOCKER_REGISTRY`、`CNB_REPO_SLUG_LOWERCASE`、registry 凭证存在。

## 运行

**`dubious ownership in repository`**

挂载的仓库属主与容器内用户不一致。在容器里显式打开 git 包装：

```bash
docker run --rm -e CI=true -e GITHUB_ACTIONS=true -e GIT_SHIM_SAFE_DIRECTORY=true \
  -v "$PWD":/workspace -w /workspace ghcr.io/dtapps/node:latest git status
```

包装只在 `GIT_SHIM_SAFE_DIRECTORY=true` 且 CI 平台变量匹配时写 `safe.directory '*'`，否则原样透传。

**`Error loading shared library ... not found` / `GLIBC_x not found`**

用了 Alpine 镜像但依赖需要 glibc 二进制。改用 `node`（Debian）版，或在应用镜像里补兼容层。

**原生模块编译失败（node-gyp）**

基础镜像（`node` / `node/alpine`）都不带 Python / 编译链：

- Debian：`apt-get install -y python3 make g++`
- Alpine：`apk add --no-cache python3 make g++`

技能镜像只多一个 `python3`（Alpine 还有 `bash`），是 skillhub 的运行时，并没有 `g++`；需要 node-gyp 时同样自己补编译链。

**基础镜像里 `gh` / `cnb` 缺失或版本报错**

- `gh` 从 GitHub Releases 下载官方二进制。构建日志里 `gh_<ver>_linux_<arch>.tar.gz` 404 通常是 `TARGETARCH` 为空或镜像地址不可用；手动构建时显式传 `--build-arg TARGETARCH=amd64|arm64`。
- CNB 侧 `gh` 默认经 `GITHUB_MIRROR=https://files.m.daocloud.io` 下载；代理不可用时传 `--build-arg GITHUB_MIRROR=` 直连。
- `cnb` 是 npm 包 `@cnbcool/cnb-cli`，装不上先看 registry。
- 基础镜像的版本 ARG 是 `PNPM_VERSION` / `YARN_VERSION` / `DENO_VERSION` / `BUN_VERSION` / `GH_VERSION` / `CNB_CLI_VERSION` / `EDGEONE_VERSION` / `WRANGLER_VERSION` / `ESA_CLI_VERSION`，钉版本用 `--build-arg`。Alpine 的 `deno` 是 apk 包，不能钉版本。

**技能镜像里 `skillhub` / `clawhub` / `secure-skills` 缺失或版本报错**

- `skillhub` 由官方安装脚本落到 `/root/.skillhub` 与 `/root/.local/bin/skillhub`，镜像已把 `/root/.local/bin` 加到 `PATH`。非 root 用户运行时要自己补 `PATH`。
- 技能镜像的版本 ARG 是 `CLAWHUB_VERSION` / `SECURE_SKILLS_VERSION` / `SKILLHUB_VERSION`；`gh` / `cnb` 随基础镜像，不在这里钉。
- 技能镜像依赖基础镜像的版本标签。拉不到基座时先确认 `node` / `node/alpine` 已发布对应标签，或手动传 `--build-arg BASE_IMAGE=<仓库地址> --build-arg NODE_VERSION=<node 版本>`。

**`edgeone` / `wrangler` / `esa-cli` 报未登录**

冒烟只验证 `--version`；实际部署需要各自平台的凭据（环境变量或 CLI 登录），镜像不内置任何 token。

## 冒烟断言失败

构建脚本在推完版本标签后才跑冒烟，失败即中止、不提升 `<major.minor>` / `latest`。按日志里的 `SMOKE_*` 行定位：常见原因是 Node 版本与基座不一致、某个 CLI 安装失败、或 `date +%z` 不是 `+0800`。基础镜像会逐个检查 `pnpm` / `yarn` / `deno` / `bun` / `gh` / `cnb` 等能否执行，技能镜像再检查 `skillhub` / `clawhub` / `secure-skills`，失败信息里会带 `bin:<名字>` 或 `run:<名字>`。
