# 贡献指南

本仓库只做一件事：构建两个自建镜像——`node`（Debian trixie）与 `node/alpine`（Alpine），由 CNB 与 GitHub Actions 两套流水线分别推送到 CNB 制品库与 GHCR。两个平台各维护一份 Dockerfile 与构建脚本（`.cnb/` 与 `.github/`，各自维护、不互相引用）。它没有应用代码、没有测试用例，所以「贡献」通常意味着改 Dockerfile、改构建脚本，或修文档。

## 文件地图

| 文件                                 | 职责                                      | 注意事项                       |
|--------------------------------------|-------------------------------------------|--------------------------------|
| `.cnb/docker/Dockerfile.node`        | CNB 侧：Debian 镜像（基座、工具、镜像源） | 与 `.github/` 同名文件同步     |
| `.cnb/docker/Dockerfile.alpine`      | CNB 侧：Alpine 镜像                       | 与 `.github/` 同名文件同步     |
| `.cnb/docker/git-shim.sh`            | 容器内 git 包装（默认关）                 | 两平台同源                     |
| `.github/docker/Dockerfile.node`     | GitHub 侧：同上                           | 与 `.cnb/` 同步                |
| `.github/docker/Dockerfile.alpine`   | GitHub 侧：同上                           | 与 `.cnb/` 同步                |
| `.github/docker/git-shim.sh`         | GitHub 侧：同上                           | 与 `.cnb/` 同步                |
| `.cnb/scripts/build-node.sh`         | CNB 侧：构建并发布 Debian 镜像            | POSIX `sh`；失败显式退出       |
| `.cnb/scripts/build-alpine.sh`       | CNB 侧：构建并发布 Alpine 镜像            | 与另一侧标签/冒烟同步          |
| `.cnb/scripts/announce-build.sh`     | CNB 侧：构建记录 Issue                    | 非构建必需，失败只告警         |
| `.github/scripts/build-node.sh`      | GitHub 侧：同上                           | 与另一侧标签/冒烟同步          |
| `.github/scripts/build-alpine.sh`    | GitHub 侧：同上                           | 与另一侧标签/冒烟同步          |
| `.github/scripts/prepare.sh`         | GitHub 构建前准备（释放 Runner 磁盘）     | 两个镜像 / 架构共用            |
| `.cnb/workflows/build-node.yml`      | CNB 触发器（Debian）                      | 定时 + 按钮                    |
| `.cnb/workflows/build-alpine.yml`    | CNB 触发器（Alpine）                      | 定时 + 按钮                    |
| `.github/workflows/build-node.yml`   | GitHub 触发器（Debian）                   | 原生 amd64/arm64、Step Summary |
| `.github/workflows/build-alpine.yml` | GitHub 触发器（Alpine）                   | 原生 amd64/arm64、Step Summary |
| `action.yml`                         | composite action `node-run`               | 对外契约                       |
| `.cnb.yml`                           | CNB 流水线入口，仅 include                | 加镜像时在这里加一行           |
| `.cnb/web_trigger.yml`               | CNB 手动按钮                              | 事件名与 workflow 一致         |

## 本地验证

```bash
# 1. 语法与静态检查
sh -n .cnb/scripts/build-node.sh
sh -n .cnb/scripts/build-alpine.sh
sh -n .cnb/scripts/announce-build.sh
sh -n .github/scripts/build-node.sh
sh -n .github/scripts/build-alpine.sh
sh -n .github/scripts/prepare.sh
shellcheck -s sh -S warning .cnb/scripts/*.sh .github/scripts/*.sh

# 2. 构建两个镜像
docker build -f .github/docker/Dockerfile.node -t node:local .
docker build -f .github/docker/Dockerfile.alpine -t node-alpine:local .

# 3. 冒烟
docker run --rm node:local sh -c 'node -v; npm -v; pnpm -v; edgeone --version; wrangler --version; esa-cli --version; git --version; curl --version | head -n1; date +%z'
docker run --rm node-alpine:local sh -c 'node -v; npm -v; pnpm -v; edgeone --version; wrangler --version; esa-cli --version; git --version; curl --version | head -n1; date +%z'
```

国内网络本地构建时用 CNB 的 Dockerfile（APT / npm 走腾讯云）：

```bash
docker build -f .cnb/docker/Dockerfile.node -t node:local .
docker build -f .cnb/docker/Dockerfile.alpine -t node-alpine:local .
```

## 硬性规则

- **两份实现必须同步**。改镜像内容、系统包、版本 ARG、标签规则、冒烟断言时，`.cnb/` 与 `.github/` 都要改。只改平台胶水（变量来源、镜像源、元数据落地）时各改各的。
- **标签是对外契约**。只有 `<node 版本>`、`<major.minor>`、`latest`，以及 `<node 版本>-linux-{amd64,arm64}`。不要新增带日期或其他语义的标签；改名或删除标签要先在文档里写清兼容流程。
- **移动标签只在冒烟通过后提升**。先推 `<node 版本>`，冒烟通过后才提升 `<major.minor>` / `latest`。
- **两个镜像互不依赖**。都直接 `FROM` 官方 `node:lts-trixie` / `node:lts-alpine`；不要改成 Alpine 基于 Debian 镜像、或反过来。
- **两个镜像的 workflow 分开**。`node` 与 `node/alpine` 各一个 workflow 与构建脚本，不要合并回一条流水线。
- **工具版本跟随上游最新**：`PNPM_VERSION` / `EDGEONE_VERSION` / `WRANGLER_VERSION` / `ESA_CLI_VERSION` 默认都是 `latest`，CI 必须在构建前在基座容器里用 `npm view <pkg> version` 解析成具体版本号再传 `--build-arg`（否则层缓存键永远是 `latest`，工具再也不升级）。实际版本要写进元数据（`pnpm_version` / `edgeone_version` / `wrangler_version` / `esa_cli_version` 与 `tools` 汇总），不要靠标签承载。
- **不改精简策略**。镜像刻意不装 Python / 编译链；需要 node-gyp 的调用方自行补包。新增系统包要说明理由，并同步两侧 Dockerfile、冒烟列表与文档。
- **不要把构建脚本放进 CNB 的 `imports`**：imports 会改写 `${...}`。用 `source` 执行。
- **不要在仓库里写凭证**。CNB 凭证在 imports 的 `dtapp/envs`；GitHub 用 `secrets.GITHUB_TOKEN`。

## PR 检查清单

- [ ] 两份 `Dockerfile.node` 安装内容一致；两份 `Dockerfile.alpine` 安装内容一致；镜像源差异符合平台约定（CNB 腾讯云，GitHub 官方默认）
- [ ] 两份 `build-node.sh` 的标签规则、冒烟断言一致
- [ ] 两份 `build-alpine.sh` 的标签规则、冒烟断言一致
- [ ] 两份脚本的 `npm view` 版本解析逻辑一致（含 registry 来源）
- [ ] `sh -n` 与 `shellcheck -s sh` 通过
- [ ] 本地构建两个镜像成功，冒烟命令全部通过
- [ ] `action.yml` 改动时 `image` / `image-tag` / `image-registry` 的映射与 `docs/common/action.md` 一致
- [ ] 没有把 `.cnb/annotation*.json` / `.github/annotation*.json` 提交进去
- [ ] 文档同步更新（至少 `docs/common/`、`docs/node/`、`docs/alpine/`；涉及平台行为时更新 `docs/cnb.md` / `docs/github.md`）

## 提交信息

用一句话说明「为什么」而不是「改了什么」，例如：

```text
把 wrangler 版本解析从 runner 移到基座容器，Alpine 构建不再依赖 curl
```

## 许可

提交即表示同意以 [MIT](LICENSE) 许可发布。
