# 贡献指南

本仓库只做一件事：构建四个镜像——基础镜像 `node`（Debian trixie）与 `node/alpine`（Alpine），以及派生镜像 `node/skill` 与 `node/alpine/skill`，由 CNB 与 GitHub Actions 两套流水线分别推送到 CNB 制品库与 GHCR。两个基础镜像直接 `FROM` 官方 Node 镜像、互不依赖；两个技能镜像分别 `FROM` 本仓库已发布的基础镜像。两个平台各维护一份 Dockerfile 与构建脚本（`.cnb/` 与 `.github/`，各自维护、不互相引用）。它没有应用代码、没有测试用例，所以「贡献」通常意味着改 Dockerfile、改构建脚本，或修文档。

## 文件地图

| 文件                                       | 职责                                          | 注意事项                       |
|--------------------------------------------|-----------------------------------------------|--------------------------------|
| `.cnb/docker/Dockerfile.node`              | CNB 侧：Debian 基础镜像（基座、工具、镜像源） | 与 `.github/` 同名文件同步     |
| `.cnb/docker/Dockerfile.alpine`            | CNB 侧：Alpine 基础镜像                       | 与 `.github/` 同名文件同步     |
| `.cnb/docker/Dockerfile.skill`             | CNB 侧：Debian 技能镜像（FROM 基础镜像）      | 与 `.github/` 同名文件同步     |
| `.cnb/docker/Dockerfile.alpine-skill`      | CNB 侧：Alpine 技能镜像                       | 与 `.github/` 同名文件同步     |
| `.cnb/docker/git-shim.sh`                  | 容器内 git 包装（默认关）                     | 两平台同源                     |
| `.github/docker/Dockerfile.node`           | GitHub 侧：同上                               | 与 `.cnb/` 同步                |
| `.github/docker/Dockerfile.alpine`         | GitHub 侧：同上                               | 与 `.cnb/` 同步                |
| `.github/docker/Dockerfile.skill`          | GitHub 侧：同上                               | 与 `.cnb/` 同步                |
| `.github/docker/Dockerfile.alpine-skill`   | GitHub 侧：同上                               | 与 `.cnb/` 同步                |
| `.github/docker/git-shim.sh`               | GitHub 侧：同上                               | 与 `.cnb/` 同步                |
| `.cnb/scripts/build-node.sh`               | CNB 侧：构建并发布 Debian 基础镜像            | POSIX `sh`；失败显式退出       |
| `.cnb/scripts/build-alpine.sh`             | CNB 侧：构建并发布 Alpine 基础镜像            | 与另一侧标签/冒烟同步          |
| `.cnb/scripts/build-skill.sh`              | CNB 侧：构建并发布 Debian 技能镜像            | 先解析基础镜像版本再 FROM      |
| `.cnb/scripts/build-alpine-skill.sh`       | CNB 侧：构建并发布 Alpine 技能镜像            | 与另一侧标签/冒烟同步          |
| `.cnb/scripts/announce-build.sh`           | CNB 侧：构建记录 Issue                        | 非构建必需，失败只告警         |
| `.github/scripts/build-node.sh`            | GitHub 侧：同上                               | 与另一侧标签/冒烟同步          |
| `.github/scripts/build-alpine.sh`          | GitHub 侧：同上                               | 与另一侧标签/冒烟同步          |
| `.github/scripts/build-skill.sh`           | GitHub 侧：同上                               | 与另一侧标签/冒烟同步          |
| `.github/scripts/build-alpine-skill.sh`    | GitHub 侧：同上                               | 与另一侧标签/冒烟同步          |
| `.github/scripts/prepare.sh`               | GitHub 构建前准备（释放 Runner 磁盘）         | 四个镜像 / 架构共用            |
| `.cnb/workflows/build-node.yml`            | CNB 触发器（Debian）                          | 定时 + 按钮                    |
| `.cnb/workflows/build-alpine.yml`          | CNB 触发器（Alpine）                          | 定时 + 按钮                    |
| `.cnb/workflows/build-skill.yml`           | CNB 触发器（Debian 技能）                     | 定时 + 按钮；排在基础镜像后    |
| `.cnb/workflows/build-alpine-skill.yml`    | CNB 触发器（Alpine 技能）                     | 定时 + 按钮；排在基础镜像后    |
| `.github/workflows/build-node.yml`         | GitHub 触发器（Debian）                       | 原生 amd64/arm64、Step Summary |
| `.github/workflows/build-alpine.yml`       | GitHub 触发器（Alpine）                       | 原生 amd64/arm64、Step Summary |
| `.github/workflows/build-skill.yml`        | GitHub 触发器（Debian 技能）                  | 定时 + 手动；排在基础镜像后    |
| `.github/workflows/build-alpine-skill.yml` | GitHub 触发器（Alpine 技能）                  | 定时 + 手动；排在基础镜像后    |
| `action.yml`                               | composite action `node-run`                   | 对外契约                       |
| `.cnb.yml`                                 | CNB 流水线入口，仅 include                    | 加镜像时在这里加一行           |
| `.cnb/web_trigger.yml`                     | CNB 手动按钮                                  | 事件名与 workflow 一致         |

## 本地验证

```bash
# 1. 语法与静态检查
sh -n .cnb/scripts/build-node.sh
sh -n .cnb/scripts/build-alpine.sh
sh -n .cnb/scripts/build-skill.sh
sh -n .cnb/scripts/build-alpine-skill.sh
sh -n .cnb/scripts/announce-build.sh
sh -n .github/scripts/build-node.sh
sh -n .github/scripts/build-alpine.sh
sh -n .github/scripts/build-skill.sh
sh -n .github/scripts/build-alpine-skill.sh
sh -n .github/scripts/prepare.sh
shellcheck -s sh -S warning .cnb/scripts/*.sh .github/scripts/*.sh

# 2. 构建两个基础镜像
docker build -f .github/docker/Dockerfile.node -t node:local .
docker build -f .github/docker/Dockerfile.alpine -t node-alpine:local .

# 3. 构建两个技能镜像（FROM 上一步的本地标签）
docker build -f .github/docker/Dockerfile.skill \
  --build-arg BASE_IMAGE=node --build-arg NODE_VERSION=local -t node-skill:local .
docker build -f .github/docker/Dockerfile.alpine-skill \
  --build-arg BASE_IMAGE=node-alpine --build-arg NODE_VERSION=local -t node-alpine-skill:local .

# 4. 冒烟（与构建脚本里的断言一致）
docker run --rm node:local sh -c 'node -v; npm -v; pnpm -v; yarn --version; deno --version; bun --version; gh --version; cnb --version; edgeone --version; wrangler --version; esa-cli --version; git --version; make --version | head -n1; curl --version | head -n1; date +%z'
docker run --rm node-alpine:local sh -c 'node -v; npm -v; pnpm -v; yarn --version; deno --version; bun --version; gh --version; cnb --version; edgeone --version; wrangler --version; esa-cli --version; git --version; make --version | head -n1; curl --version | head -n1; date +%z'
docker run --rm node-skill:local sh -c 'for b in skillhub clawhub secure-skills; do command -v "$b"; "$b" --help >/dev/null 2>&1 || "$b" version >/dev/null; done; date +%z'
docker run --rm node-alpine-skill:local sh -c 'for b in skillhub clawhub secure-skills; do command -v "$b"; "$b" --help >/dev/null 2>&1 || "$b" version >/dev/null; done; date +%z'
```

国内网络本地构建时用 CNB 的 Dockerfile（APT / APK / npm 走腾讯云，`gh` 走 DaoCloud 镜像）：

```bash
docker build -f .cnb/docker/Dockerfile.node -t node:local .
docker build -f .cnb/docker/Dockerfile.alpine -t node-alpine:local .
docker build -f .cnb/docker/Dockerfile.skill \
  --build-arg BASE_IMAGE=node --build-arg NODE_VERSION=local -t node-skill:local .
docker build -f .cnb/docker/Dockerfile.alpine-skill \
  --build-arg BASE_IMAGE=node-alpine --build-arg NODE_VERSION=local -t node-alpine-skill:local .
```

## 硬性规则

- **两份实现必须同步**。改镜像内容、系统包、版本 ARG、标签规则、冒烟断言时，`.cnb/` 与 `.github/` 都要改。只改平台胶水（变量来源、镜像源、元数据落地）时各改各的。
- **标签是对外契约**。只有 `<node 版本>`、`<major.minor>`、`latest`，以及 `<node 版本>-linux-{amd64,arm64}`。不要新增带日期或其他语义的标签；改名或删除标签要先在文档里写清兼容流程。
- **移动标签只在冒烟通过后提升**。先推 `<node 版本>`，冒烟通过后才提升 `<major.minor>` / `latest`。
- **两个基础镜像互不依赖**。都直接 `FROM` 官方 `node:lts-trixie` / `node:lts-alpine`；不要改成 Alpine 基于 Debian 镜像、或反过来。**两个技能镜像依赖基础镜像**：`FROM` 本仓库已发布的版本标签，不要改成 `FROM node:lts-*`，也不要让技能镜像反过来给基础镜像提供内容。
- **四个镜像的 workflow 分开**。`node` / `node/alpine` / `node/skill` / `node/alpine/skill` 各一个 workflow 与构建脚本，不要合并回一条流水线；定时顺序必须是基础镜像在前。
- **工具版本跟随上游最新**：基础镜像的 `PNPM_VERSION` / `YARN_VERSION` / `DENO_VERSION` / `BUN_VERSION` / `GH_VERSION` / `CNB_CLI_VERSION` / `EDGEONE_VERSION` / `WRANGLER_VERSION` / `ESA_CLI_VERSION`，技能镜像的 `CLAWHUB_VERSION` / `SECURE_SKILLS_VERSION` / `SKILLHUB_VERSION` 默认都是 `latest`，CI 必须在构建前解析成具体版本号再传 `--build-arg`（否则层缓存键永远是 `latest`，工具再也不升级）。npm 包用 `npm view <pkg> version`，`gh` 读 GitHub Releases 的 atom，`skillhub` 读官方 `version.json`。实际版本要写进元数据（`<tool>_version` 与 `tools` 汇总），不要靠标签承载。Alpine 的 `deno` 是 apk 包，版本跟随发行版，不要加 DENO_VERSION 构建参数。
- **`gh` 不用发行版仓库的包**。Debian 的 `gh` / Alpine 的 `github-cli` 版本偏旧，基础镜像一律从 GitHub Releases 下载官方二进制（`gh_<ver>_linux_<arch>.tar.gz`）装到 `/usr/local/bin/gh`。`GITHUB_MIRROR` 控制下载前缀：CNB 侧默认 `https://files.m.daocloud.io`，GitHub 侧默认空。
- **国内下载必须配加速**。CNB 侧 APT / APK / npm 走腾讯云，GitHub Release 走 `GITHUB_MIRROR`。新增下载源时先确认它在 CNB 侧可用、可加速。
- **不改精简策略**。基础镜像刻意不装 Python / 编译链，只补 `make`；需要 node-gyp 的调用方自行补包。技能镜像的 `python3` / Alpine 的 `bash` 只为 skillhub 服务。新增系统包要说明理由，并同步两侧 Dockerfile、冒烟列表与文档。
- **不要把构建脚本放进 CNB 的 `imports`**：imports 会改写 `${...}`。用 `source` 执行。
- **不要在仓库里写凭证**。CNB 凭证在 imports 的 `dtapp/envs`；GitHub 用 `secrets.GITHUB_TOKEN`。

## PR 检查清单

- [ ] 两份 `Dockerfile.node` 安装内容一致；两份 `Dockerfile.alpine` 安装内容一致；镜像源差异符合平台约定（CNB 腾讯云，GitHub 官方默认）
- [ ] 两份 `Dockerfile.skill` / `Dockerfile.alpine-skill` 的派生基座、`gh` 下载方式、npm 包列表一致
- [ ] 四份构建脚本的标签规则、冒烟断言一致（基础镜像断言 `pnpm` / `yarn` / `deno` / `bun` / `gh` / `cnb`，技能镜像额外断言 `skillhub` / `clawhub` / `secure-skills`）
- [ ] 技能镜像的基座版本解析一致：先 `latest` 取真实 Node 版本，再钉到 `${BASE_IMAGE}:<node 版本>`
- [ ] 四份脚本的版本解析逻辑一致（含 registry / `GITHUB_MIRROR` 来源）
- [ ] `sh -n` 与 `shellcheck -s sh` 通过
- [ ] 本地构建四个镜像成功，冒烟命令全部通过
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
