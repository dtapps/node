# Node.js 构建环境镜像（node / node/skill）

[![定时构建](https://cnb.cool/dtapp/node/-/badge/git/latest/ci/status/crontab)](https://cnb.cool/dtapp/node/-/pipeline) [![流水线配置](https://cnb.cool/dtapp/node/-/badge/git/latest/ci/pipeline-as-code)](https://cnb.cool/dtapp/node/-/blob/main/.cnb.yml) [![漏洞扫描](https://cnb.cool/dtapp/node/-/badge/security/vulnerability/full/latest)](https://cnb.cool/dtapp/node/-/security) [![CNB 访问](https://commit.cool/badge/visit/dtapp/node)](https://cnb.cool/dtapp/node) [![CNB 星标](https://cnb.cool/dtapp/node/-/badge/star)](https://cnb.cool/dtapp/node) [![CNB 分叉](https://cnb.cool/dtapp/node/-/badge/fork)](https://cnb.cool/dtapp/node) [![CNB 许可证](https://commit.cool/badge/license/dtapp/node)](https://cnb.cool/dtapp/node)

[![node 构建](https://github.com/dtapps/node/actions/workflows/build-node.yml/badge.svg)](https://github.com/dtapps/node/actions/workflows/build-node.yml)

[![GitHub 访问](https://visitor-badge.laobi.icu/badge?page_id=github/dtapps/node)](https://github.com/dtapps/node) [![GitHub 星标](https://img.shields.io/github/stars/dtapps/node)](https://github.com/dtapps/node) [![GitHub 分叉](https://img.shields.io/github/forks/dtapps/node)](https://github.com/dtapps/node) [![GitHub 最近提交](https://img.shields.io/github/last-commit/dtapps/node)](https://github.com/dtapps/node) [![GitHub 许可证](https://img.shields.io/github/license/dtapps/node)](https://github.com/dtapps/node)

[![CNB 拉取次数（2 个镜像合计）](https://commit.cool/badge/package/docker/pulls/dtapp/node)](https://docker.cnb.cool/dtapp/node) [![GHCR node 拉取次数](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fghcr-badge.elias.eu.org%2Fapi%2Fdtapps%2Fnode&query=downloadCount&label=ghcr%20node%20pulls&logo=docker&logoColor=white&color=2496ed)](https://github.com/dtapps/node/pkgs/container/node) [![GHCR node/skill 拉取次数](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fghcr-badge.elias.eu.org%2Fapi%2Fdtapps%25252Fnode%25252Fskill&query=downloadCount&label=ghcr%20node%2Fskill%20pulls&logo=docker&logoColor=white&color=2496ed)](https://github.com/dtapps/node/pkgs/container/node%2Fskill)

本仓库用两套平台构建两个 Node.js 镜像：CNB 推送到制品库（`docker.cnb.cool/dtapp/node`），GitHub Actions 推送到 GHCR（`ghcr.io/dtapps/node`）。每个镜像在两套平台上都有独立的 workflow / job 与构建脚本（各自维护，不互相引用），标签契约保持一致；改镜像内容或标签规则时两份都要改，见 [docs/github.md](docs/github.md)。

## 两个镜像

| 镜像         | CNB 地址                           | GitHub 地址（GHCR）         | Dockerfile（CNB / GitHub）                                         | 文档                              |
|--------------|------------------------------------|-----------------------------|--------------------------------------------------------------------|-----------------------------------|
| Node.js      | `docker.cnb.cool/dtapp/node`       | `ghcr.io/dtapps/node`       | `.cnb/docker/Dockerfile.node` / `.github/docker/Dockerfile.node`   | [docs/node/](docs/node/README.md) |
| Node.js 技能 | `docker.cnb.cool/dtapp/node/skill` | `ghcr.io/dtapps/node/skill` | `.cnb/docker/Dockerfile.skill` / `.github/docker/Dockerfile.skill` | [docs/node/](docs/node/README.md) |

`node` 直接 `FROM` 官方 `node:lts-trixie`；`node/skill` 是派生镜像：`FROM` 本仓库发布的 `node` 对应版本，只追加技能商店 CLI，不重复安装 Node。

**镜像里有什么**

- Node.js LTS（基座 `node:lts-trixie`，自动跟随最新 LTS）
- npm + pnpm / yarn / deno / bun（版本由 `--build-arg` 传入，CI 构建前解析成具体版本）
- GitHub CLI（`gh`，官方 release 二进制，不用发行版仓库里的旧包）
- CNB CLI（`cnb`，npm 包 `@cnbcool/cnb-cli`）
- 部署 CLI（npm 全局）：腾讯 EdgeOne Pages（`edgeone`）、Cloudflare Workers（`wrangler`）、阿里云 ESA（`esa-cli`）
- 基础命令：git、curl、ca-certificates、make、tar、gzip、zip、unzip、coreutils（`sha256sum`）、openssl（`openssl`）、perl（`shasum`）
- 时区与语言：`TZ=Asia/Shanghai`、`LANG`/`LC_ALL`=`C.UTF-8`，已装 `tzdata`
- 运行时 git 包装：只有 CI 流水线且显式设置 `GIT_SHIM_SAFE_DIRECTORY=true` 时，才自动写入 `safe.directory '*'`；本地日常使用保持原样

`*/skill` 在此之上追加（额外装 `python3`，skillhub 的运行时）：

- skillhub（`skillhub`，官方安装脚本装的 Python CLI）
- ClawHub（`clawhub`）与 Secure Skills（`secure-skills`，npm 包 `secure-skills-cli`）

**怎么选**

- 默认用 `node`：Node LTS 与 pnpm / yarn / deno / bun / gh / cnb / 部署 CLI 都在里面。
- 需要 skillhub / clawhub / secure-skills 时才用 `node/skill`（比基础镜像多了 Python 与这些 CLI）。

## 快速使用

```bash
# 拉 CNB 制品库或 GHCR 都行，标签规则一致
docker run --rm -it docker.cnb.cool/dtapp/node:latest bash
docker run --rm -it ghcr.io/dtapps/node:latest bash

# 技能版（基础镜像已带 gh / cnb，这里多 skillhub / clawhub / secure-skills）
docker run --rm -it ghcr.io/dtapps/node/skill:latest bash

# 确认工具链
docker run --rm ghcr.io/dtapps/node:latest sh -c 'node -v; npm -v; pnpm -v; yarn --version; deno --version; bun --version; gh --version; cnb --version; edgeone --version; wrangler --version; esa-cli --version; make --version | head -n1; tar --version | head -n1; gzip --version | head -n1; zip -v | head -n1; unzip -v | head -n1; sha256sum --version | head -n1; openssl version; shasum -v'
docker run --rm ghcr.io/dtapps/node/skill:latest sh -c 'skillhub --help; clawhub --help; secure-skills --help'
```

作为基础镜像：

```dockerfile
FROM docker.cnb.cool/dtapp/node:latest
# 或
FROM ghcr.io/dtapps/node:latest
# 技能版：docker.cnb.cool/dtapp/node/skill:latest / ghcr.io/dtapps/node/skill:latest
```

作为 GitHub Action（在任意仓库里，原生 runner 执行，不依赖 Docker）：

```yaml
- uses: actions/checkout@v7
- uses: actions/setup-node@v4           # Node 由调用方准备；本 action 不安装 Node
  with:
    node-version: 'lts/*'
- uses: dtapps/node@main
  with:
    tools: pnpm                         # 按需装 CLI；留空则用调用方已有的
    command: pnpm install && pnpm build
    bin-dir: dist                       # 非空才上传 artifact
```

`tools` 可装 pnpm / yarn / deno / bun / gh / cnb / edgeone / wrangler / esa-cli / skillhub / clawhub / secure-skills（别名 `all` / `skill`）。`action.yml` 的输入见 [docs/common/action.md](docs/common/action.md)，可直接抄的示例在 [.github/examples/node-run/](.github/examples/node-run/)。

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
│   ├── Dockerfile.node                 # CNB：基础镜像
│   ├── Dockerfile.skill                # CNB：技能镜像（FROM node）
│   └── git-shim.sh                     # 运行时 git 包装（两个镜像共用）
├── scripts/
│   ├── build-node.sh                   # CNB：构建、冒烟、发布 node
│   ├── build-skill.sh                  # CNB：构建、冒烟、发布 node/skill
│   └── announce-build.sh               # CNB：构建记录 Issue
├── workflows/
│   ├── build-node.yml                  # cron + 手动按钮（node）
│   └── build-skill.yml                 # cron + 手动按钮（skill）
├── web_trigger.yml                     # 两个手动构建按钮
└── settings.yml                        # 构建播报员 NPC
.github/
├── docker/                             # GitHub 侧的两份 Dockerfile + git-shim.sh
├── scripts/                            # GitHub 侧的两份构建脚本 + prepare.sh
├── workflows/
│   ├── build-node.yml                  # GitHub：定时构建 node
│   ├── build-skill.yml                 # GitHub：定时构建 node/skill
│   ├── renovate.yml                    # Renovate 备用依赖更新
│   └── sync-labels.yml                 # 同步 dependabot 标签
├── examples/                           # 第三方仓库可直接抄的 workflow 示例（node-run）
├── dependabot.yml                      # GitHub Actions 与 Docker 镜像依赖更新
└── renovate.json5                      # Renovate 配置（备用）
action.yml                              # node-run composite action
docs/
├── common/                             # 两个镜像共用：工具链、构建、标签、Action
├── node/                               # 镜像文档（含技能版）
├── cnb.md                              # CNB 平台层
├── github.md                           # GitHub Actions / GHCR 平台层
└── troubleshooting.md                  # 构建失败排查
scripts/
├── action/                             # node-run 的编排脚本（检查 / 装 CLI / 产物）
├── format.sh                           # 仓库级格式化入口
└── lib.sh                              # 格式化脚本共用的工具函数
```

## 镜像源

| 平台           | Node 基座        | APT      | npm                       | GitHub Release        |
|----------------|------------------|----------|---------------------------|-----------------------|
| GitHub Actions | 官方 `node` 镜像 | 官方默认 | 官方 `registry.npmjs.org` | 直连 github.com       |
| CNB            | 官方 `node` 镜像 | 腾讯云   | 腾讯云                    | `files.m.daocloud.io` |

GitHub 的 Dockerfile 直连官方源；CNB 的 Dockerfile 把 APT 与 npm 换成腾讯云镜像，GitHub Release（`gh`）走 DaoCloud 镜像（`GITHUB_MIRROR`，镜像没缓存到该版本时自动回退官方源，传空则直连）。细节见 [docs/cnb.md](docs/cnb.md) 与 [docs/github.md](docs/github.md)。

## 约定

- 提交前跑 `make format`（yamlfmt / markdownfmt / shfmt / dockerfmt）；范围包含 `.cnb/` 与 `.github/` 两侧的脚本、Dockerfile 与 workflow。
- 脚本是 POSIX `sh`（`#!/bin/sh`），改完至少跑 `sh -n <file>`，再用 `shellcheck -s sh -S warning` 过一遍。
- CI 启用 buildx 层缓存（`<镜像>:buildcache-{amd64,arm64}`）：工具版本在构建前解析成具体版本号，上游没发新版时构建只拉基座、跑冒烟。需要一次干净的全量重建时设 `CACHE=off`，见 [docs/common/build.md](docs/common/build.md)。
- 标签是对外契约：`<node 版本>` / `<major.minor>` / `latest`，外加 `<node 版本>-linux-{amd64,arm64}`。标签每天可能被同名覆盖，固定产物请用元数据里的 digest。
- 基础镜像的 pnpm / yarn / deno / bun / gh / cnb / edgeone / wrangler / esa-cli 默认 `latest`：npm 包用 `npm view <pkg> version` 解析，`gh` 读 GitHub Releases 的 atom，再逐个传 `--build-arg`。实际安装的版本记录在元数据里，不占标签。
- `*/skill` 的 `clawhub` / `secure-skills` / `skillhub` 同样默认 `latest`（npm 包用 `npm view`，`skillhub` 读官方 `version.json`）；`gh` / `cnb` 从基础镜像继承，不再单独安装。
- `*/skill` 的基座就是本仓库的 `node` 镜像：同一个 Node 版本标签，先有基础镜像才能构建派生镜像。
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

<!-- ## 下载量统计图

<details>
<summary><b>点击展开查看图表</b></summary>

[![下载量统计图](https://release-monitor.com/chart/dtapps/node.svg?stable=5)](https://release-monitor.com/#/dtapps/node)

</details> -->
