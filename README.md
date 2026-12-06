# Node.js 构建环境镜像（node / node/alpine）

[![定时构建](https://cnb.cool/dtapp/node/-/badge/git/latest/ci/status/crontab)](https://cnb.cool/dtapp/node/-/pipeline) [![流水线配置](https://cnb.cool/dtapp/node/-/badge/git/latest/ci/pipeline-as-code)](https://cnb.cool/dtapp/node/-/blob/main/.cnb.yml) [![漏洞扫描](https://cnb.cool/dtapp/node/-/badge/security/vulnerability/full/latest)](https://cnb.cool/dtapp/node/-/security) [![CNB 访问](https://commit.cool/badge/visit/dtapp/node)](https://cnb.cool/dtapp/node) [![CNB 星标](https://cnb.cool/dtapp/node/-/badge/star)](https://cnb.cool/dtapp/node) [![CNB 分叉](https://cnb.cool/dtapp/node/-/badge/fork)](https://cnb.cool/dtapp/node) [![CNB 许可证](https://commit.cool/badge/license/dtapp/node)](https://cnb.cool/dtapp/node)

[![node 构建](https://github.com/dtapps/node/actions/workflows/build-node.yml/badge.svg)](https://github.com/dtapps/node/actions/workflows/build-node.yml) [![alpine 构建](https://github.com/dtapps/node/actions/workflows/build-alpine.yml/badge.svg)](https://github.com/dtapps/node/actions/workflows/build-alpine.yml)

[![GitHub 访问](https://visitor-badge.laobi.icu/badge?page_id=github/dtapps/node)](https://github.com/dtapps/node) [![GitHub 星标](https://img.shields.io/github/stars/dtapps/node)](https://github.com/dtapps/node) [![GitHub 分叉](https://img.shields.io/github/forks/dtapps/node)](https://github.com/dtapps/node) [![GitHub 最近提交](https://img.shields.io/github/last-commit/dtapps/node)](https://github.com/dtapps/node) [![GitHub 许可证](https://img.shields.io/github/license/dtapps/node)](https://github.com/dtapps/node)

[![CNB 拉取次数（2 个镜像合计）](https://commit.cool/badge/package/docker/pulls/dtapp/node)](https://docker.cnb.cool/dtapp/node) [![GHCR node 拉取次数](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fghcr-badge.elias.eu.org%2Fapi%2Fdtapps%2Fnode&query=downloadCount&label=ghcr%20node%20pulls&logo=docker&logoColor=white&color=2496ed)](https://github.com/dtapps/node/pkgs/container/node) [![GHCR node/alpine 拉取次数](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fghcr-badge.elias.eu.org%2Fapi%2Fdtapps%25252Fnode%25252Falpine&query=downloadCount&label=ghcr%20node%2Falpine%20pulls&logo=docker&logoColor=white&color=2496ed)](https://github.com/dtapps/node/pkgs/container/node%2Falpine)

本仓库用两套平台构建两个 Node.js 镜像：CNB 推送到制品库（`docker.cnb.cool/dtapp/node`），GitHub Actions 推送到 GHCR（`ghcr.io/dtapps/node`）。每个镜像在两套平台上都有独立的 workflow / job 与构建脚本（各自维护，不互相引用），标签契约保持一致；改镜像内容或标签规则时两份都要改，见 [docs/github.md](docs/github.md)。

## 两个镜像

| 镜像              | CNB 地址                            | GitHub 地址（GHCR）          | Dockerfile（CNB / GitHub）                                           | 文档                                  |
|-------------------|-------------------------------------|------------------------------|----------------------------------------------------------------------|---------------------------------------|
| Node.js（Debian） | `docker.cnb.cool/dtapp/node`        | `ghcr.io/dtapps/node`        | `.cnb/docker/Dockerfile.node` / `.github/docker/Dockerfile.node`     | [docs/node/](docs/node/README.md)     |
| Node.js（Alpine） | `docker.cnb.cool/dtapp/node/alpine` | `ghcr.io/dtapps/node/alpine` | `.cnb/docker/Dockerfile.alpine` / `.github/docker/Dockerfile.alpine` | [docs/alpine/](docs/alpine/README.md) |

两个镜像都直接 `FROM` 官方 Node 镜像，彼此平级、互不包含：Alpine 版不是从 Debian 版再 `FROM` 出来的（跨发行版无法共用层），也没有构建先后依赖。

**镜像里有什么**

- Node.js LTS（基座 `node:lts-trixie` / `node:lts-alpine`，自动跟随最新 LTS）
- npm + pnpm（`PNPM_VERSION`，CI 构建前解析成具体版本）
- 部署 CLI（npm 全局）：腾讯 EdgeOne Pages（`edgeone`）、Cloudflare Workers（`wrangler`）、阿里云 ESA（`esa-cli`）
- 基础命令：git、curl、ca-certificates
- 时区与语言：`TZ=Asia/Shanghai`、`LANG`/`LC_ALL`=`C.UTF-8`，已装 `tzdata`
- 运行时 git 包装：只有 CI 流水线且显式设置 `GIT_SHIM_SAFE_DIRECTORY=true` 时，才自动写入 `safe.directory '*'`；本地日常使用保持原样

**两个镜像怎么选**

- 需要 glibc、原生模块预编译产物（`sharp`、`bcrypt` 等）或更完整的环境：用 `node`。
- 追求更小体积、能接受 musl：用 `node/alpine`。注意部分带预编译二进制的依赖在 Alpine 上需要源码编译，本项目不预装 Python / 编译链。

## 快速使用

```bash
# 拉 CNB 制品库或 GHCR 都行，标签规则一致
docker run --rm -it docker.cnb.cool/dtapp/node:latest bash
docker run --rm -it ghcr.io/dtapps/node:latest bash

# Alpine 版
docker run --rm -it docker.cnb.cool/dtapp/node/alpine:latest sh
docker run --rm -it ghcr.io/dtapps/node/alpine:latest sh

# 确认工具链
docker run --rm ghcr.io/dtapps/node:latest sh -c 'node -v; npm -v; pnpm -v; edgeone --version; wrangler --version; esa-cli --version'
```

作为基础镜像：

```dockerfile
FROM docker.cnb.cool/dtapp/node:latest
# 或
FROM ghcr.io/dtapps/node:latest
# Alpine：docker.cnb.cool/dtapp/node/alpine:latest / ghcr.io/dtapps/node/alpine:latest
```

作为 GitHub Action（在任意仓库里）：

```yaml
- uses: actions/checkout@v7
- uses: dtapps/node@main
  with:
    image: node            # 或 alpine
    command: pnpm install && pnpm build
    bin-dir: dist          # 非空才上传 artifact
```

`action.yml` 的输入见 [docs/common/action.md](docs/common/action.md)，可直接抄的示例在 [.github/examples/node-run/](.github/examples/node-run/)。

## 标签

```text
<node 版本>                 24.11.0
<major.minor>               24.11
latest                      latest
<node 版本>-linux-amd64     24.11.0-linux-amd64
<node 版本>-linux-arm64     24.11.0-linux-arm64
```

标签每天可能被同名覆盖，固定产物请用元数据里的 digest。完整规则见 [docs/common/images-and-tags.md](docs/common/images-and-tags.md)。

## 仓库结构

```text
.cnb/
├── docker/
│   ├── Dockerfile.node                 # CNB：Debian 版
│   ├── Dockerfile.alpine               # CNB：Alpine 版
│   └── git-shim.sh                     # 运行时 git 包装（两个镜像共用）
├── scripts/
│   ├── build-node.sh                   # CNB：构建、冒烟、发布 node
│   ├── build-alpine.sh                 # CNB：构建、冒烟、发布 node/alpine
│   └── announce-build.sh               # CNB：构建记录 Issue
├── workflows/
│   ├── build-node.yml                  # cron + 手动按钮（node）
│   └── build-alpine.yml               # cron + 手动按钮（alpine）
├── web_trigger.yml                     # 两个手动构建按钮
└── settings.yml                        # 构建播报员 NPC
.github/
├── docker/                             # GitHub 侧的两份 Dockerfile + git-shim.sh
├── scripts/                            # GitHub 侧的两份构建脚本
├── workflows/
│   ├── build-node.yml                  # GitHub：定时构建 node
│   ├── build-alpine.yml                # GitHub：定时构建 node/alpine
│   ├── renovate.yml                    # Renovate 备用依赖更新
│   └── sync-labels.yml                 # 同步 dependabot 标签
├── examples/                           # 第三方仓库可直接抄的 workflow 示例（node-run）
├── dependabot.yml                      # GitHub Actions 与 Docker 镜像依赖更新
└── renovate.json5                      # Renovate 配置（备用）
action.yml                              # node-run composite action
docs/
├── common/                             # 两个镜像共用：工具链、构建、标签、Action
├── node/                               # Debian 镜像文档
├── alpine/                             # Alpine 镜像文档
├── cnb.md                              # CNB 平台层
├── github.md                           # GitHub Actions / GHCR 平台层
└── troubleshooting.md                  # 构建失败排查
scripts/                                # 仓库级格式化脚本
```

## 镜像源

| 平台           | Node 基座        | APT / APK | npm / pnpm                |
|----------------|------------------|-----------|---------------------------|
| GitHub Actions | 官方 `node` 镜像 | 官方默认  | 官方 `registry.npmjs.org` |
| CNB            | 官方 `node` 镜像 | 腾讯云    | 腾讯云                    |

GitHub 的 Dockerfile 直连官方源；CNB 的 Dockerfile 把 APT / APK 与 npm 换成腾讯云镜像。细节见 [docs/cnb.md](docs/cnb.md) 与 [docs/github.md](docs/github.md)。

## 约定

- 提交前跑 `make format`（yamlfmt / markdownfmt / shfmt / dockerfmt）；范围包含 `.cnb/` 与 `.github/` 两侧的脚本、Dockerfile 与 workflow。
- 脚本是 POSIX `sh`（`#!/bin/sh`），改完至少跑 `sh -n <file>`，再用 `shellcheck -s sh -S warning` 过一遍。
- CI 启用 buildx 层缓存（`<镜像>:buildcache-{amd64,arm64}`）：pnpm / 部署 CLI 的版本在构建前解析成具体版本号，上游没发新版时构建只拉基座、跑冒烟。需要一次干净的全量重建时设 `CACHE=off`，见 [docs/common/build.md](docs/common/build.md)。
- 标签是对外契约：`<node 版本>` / `<major.minor>` / `latest`，外加 `<node 版本>-linux-{amd64,arm64}`。标签每天可能被同名覆盖，固定产物请用元数据里的 digest。
- pnpm / edgeone / wrangler / esa-cli 的版本跟随上游最新：默认 `latest`，CI 构建前用 `npm view <pkg> version` 解析成具体版本再传进 `--build-arg`。实际安装的版本记录在元数据 `pnpm_version` / `edgeone_version` / `wrangler_version` / `esa_cli_version`，不占标签。
- 两套平台的 Dockerfile 与脚本各自维护（`.cnb/` 与 `.github/`）：改镜像内容、标签规则或冒烟断言时两处都要改；只改平台胶水时各改各的。平台层说明见 [docs/cnb.md](docs/cnb.md) 与 [docs/github.md](docs/github.md)。
- 安全报告走 [SECURITY.md](SECURITY.md)，贡献流程与硬性规则见 [CONTRIBUTING.md](CONTRIBUTING.md)。
- 文档入口：[docs/README.md](docs/README.md)。

## 仓库

| 平台    | 地址                           |
|---------|--------------------------------|
| CNB     | https://cnb.cool/dtapp/node    |
| GitHub  | https://github.com/dtapps/node |
| GitLab  | https://gitlab.com/dtapps/node |
| Gitee   | https://gitee.com/dtapps/node  |
| GitCode | https://gitcode.com/dtapp/node |

## 许可证

见 [LICENSE](LICENSE) 文件。

## Star 走势

<details>
<summary><b>点击展开查看图表</b></summary>

**CNB**

[![CNB Star 走势](https://commit.cool/stars/dtapp/node)](https://cnb.cool/dtapp/node)

**GitHub**

[![GitHub Star 走势](https://api.star-history.com/chart?repos=dtapps/node&type=date&legend=top-left)](https://www.star-history.com/?repos=dtapps%2Fnode&type=date&legend=top-left)

</details>

## 下载量统计图

<details>
<summary><b>点击展开查看图表</b></summary>

[![下载量统计图](https://release-monitor.com/chart/dtapps/node.svg?stable=5)](https://release-monitor.com/#/dtapps/node)

</details>
