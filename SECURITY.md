# 安全说明

本仓库是一个自建镜像仓库，包含两个镜像：

- `node`：基于官方 `node:lts-trixie`（自动跟随最新 LTS），增加 `pnpm` / `yarn` / `deno` / `bun`、`gh`（GitHub 官方二进制）、`cnb`、三个部署 CLI（`edgeone` / `wrangler` / `esa-cli`）与系统包 `ca-certificates` / `coreutils` / `curl` / `git` / `make` / `openssl` / `perl` / `tar` / `gzip` / `zip` / `unzip` / `tzdata`（含校验命令 `sha256sum` / `openssl` / `shasum`）。
- `node/skill`：派生自 `node` 已发布的版本标签，在基础上追加 `skillhub`、`clawhub`、`secure-skills`，以及 skillhub 需要的 `python3`。

两者都没有业务代码，也没有自研二进制；工具来自官方基座、npm 全局包与 GitHub / skillhub 官方发布物。

## 支持范围

| 标签                              | 说明                                           |
|-----------------------------------|------------------------------------------------|
| `<node 版本>`（如 `24.11.0`）     | 版本标签：每次构建推送，同名标签每天可能被覆盖 |
| `<major.minor>`（如 `24.11`）     | 该 minor 的最新一次成功构建                    |
| `latest`                          | 最近一次成功构建                               |
| `<node 版本>-linux-{amd64,arm64}` | 单平台标签，由对应架构的原生构建直接推送       |

两个镜像的标签合同相同，但技能镜像是派生镜像：`node` 直接 `FROM` 官方 `node:lts-trixie`；`node/skill` `FROM` 本仓库已发布的 `node` 版本标签。`<major.minor>` / `latest` 只在本镜像冒烟通过后才提升，技能镜像不会因为基础镜像提升而自动变动。

固定产物请用 annotation 里的 digest，而不是标签：

```bash
docker pull ghcr.io/dtapps/node@sha256:<node_digest>
docker pull ghcr.io/dtapps/node/skill@sha256:<skill_digest>
docker pull docker.cnb.cool/dtapp/node@sha256:<node_digest>
docker pull docker.cnb.cool/dtapp/node/skill@sha256:<skill_digest>
```

## 补丁节奏

- 定时自动重建：GitHub 每天一次（UTC），CNB 每周一、三、五一次（Asia/Shanghai）；两个镜像错开：`node` 00:05、`node/skill` 02:05（两平台同为该时刻，GitHub 按 UTC 解析）。基础镜像先发布，技能镜像随后 `FROM` 当天已发布的版本标签。
- 每次重建都会重新拉取上游基座、重新执行 `npm install -g` / 下载 `gh` 二进制，因此上游重新推送同一 tag 时的安全修复能进入镜像。
- Node 基座默认浮动标签 `node:lts-trixie`，自动跟随最新 LTS；手动触发填 `version` 可钉住 `lts` / `24` / `24.11` / `24.11.0`。
- 基础镜像的工具版本（pnpm / yarn / deno / bun / gh / cnb / edgeone / wrangler / esa-cli）与技能镜像的 skillhub / clawhub / secure-skills 默认 `latest`，构建时解析成具体版本再传入；解析失败回退 `latest`。需要时可用 `--build-arg` 钉回具体版本。

## 信任面

| 来源                                              | 用途                                                                                                                     |
|---------------------------------------------------|--------------------------------------------------------------------------------------------------------------------------|
| Docker Hub `node:lts-trixie`                      | 基础镜像                                                                                                                 |
| `deb.debian.org`（GitHub）/ 腾讯云（CNB）         | 系统包（ca-certificates / coreutils / curl / git / make / openssl / perl / tar / gzip / zip / unzip / tzdata / python3） |
| npm：`pnpm` / `yarn`                              | 包管理器（基础镜像）                                                                                                     |
| npm：`deno` / `bun`                               | 运行时（基础镜像）                                                                                                       |
| npm：`@cnbcool/cnb-cli`                           | CNB 平台 CLI（基础镜像）                                                                                                 |
| npm：`edgeone`                                    | 腾讯云 EdgeOne Pages 部署 CLI                                                                                            |
| npm：`wrangler`                                   | Cloudflare Workers CLI                                                                                                   |
| npm：`esa-cli`                                    | 阿里云 ESA CLI                                                                                                           |
| npm：`clawhub` / `secure-skills-cli`              | 技能商店 CLI（技能镜像）                                                                                                 |
| `github.com/cli/cli` releases                     | GitHub CLI 官方二进制（基础镜像）                                                                                        |
| `files.m.daocloud.io`（CNB 侧 `GITHUB_MIRROR`）   | GitHub Release 下载代理                                                                                                  |
| `skillhub.cn/install/install.sh` 与对象存储发布物 | skillhub CLI（技能镜像）                                                                                                 |
| `registry.npmjs.org`（GitHub）/ 腾讯云（CNB）     | npm registry                                                                                                             |
| `cnbcool/annotations:latest`                      | 写 commit 元数据的 CI 插件                                                                                               |

GitHub 侧直连官方站，APT / npm 用默认源；CNB 侧 APT / npm 走腾讯云镜像，GitHub Release 走 DaoCloud（`GITHUB_MIRROR`），Dockerfile 内配置。代理站本身也是供应链的一部分。

镜像内的 `/usr/local/bin/git` 是包装脚本，默认透传；仅当 `CI=true` 且 CI 平台变量匹配（CNB：`CNB=true`；GitHub：`GITHUB_ACTIONS=true`）并且显式设置 `GIT_SHIM_SAFE_DIRECTORY=true` 时，才写入系统级 `safe.directory '*'`。

## 可复现性

- 同一 digest = 同一份产物（按 `@sha256:...` 拉取）。
- 每次构建都能回查，元数据按镜像分开写：
  - `node`：`.cnb/annotation.json` / `.github/annotation.json`，含 `node_digest`、`node_size`、`image_version`、`node_version`、`base_image`、`base_digest`、`apt_versions`、各工具版本字段（`pnpm_version` / `yarn_version` / `deno_version` / `bun_version` / `gh_version` / `cnb_cli_version` / `edgeone_version` / `wrangler_version` / `esa_cli_version`）、`tools`、`built_at`、`revision`。
  - `node/skill`：`.cnb/annotation-skill.json` / `.github/annotation-skill.json`，含 `skill_digest`、`skill_size`、`image_version`、`node_version`、`base_image`（基础镜像的版本标签）、`base_digest`、`gh_version` / `cnb_cli_version`（继承基座的实际版本）、`clawhub_version`、`secure_skills_version`、`skillhub_version`、`tools` 与 `built_at`。
- 标签会随重建前移，不能作为固定点；也不承诺「同样的命令每次都产出相同的字节」。
- 构建启用 buildx 层缓存（CNB / GitHub：`<镜像>:buildcache-{amd64,arm64}`），缓存键跟着「解析出的工具版本 + 基座 digest」走：上游没发新版才命中。需要干净的全量重建时设 `CACHE=off`。

## 已知取舍

- **工具自动追最新**：默认 `latest` 意味着上游发版当天就进入镜像；冒烟只保证工具可执行、不保证行为不变。出问题按上面的说明钉回版本。
- **以 root 运行**：作为构建环境，不创建非 root 用户；生产运行镜像请自行降权。
- **镜像体积**：包含完整 Node 与 npm 全局包；基础镜像为保持精简不装 Python / 编译链，需要 node-gyp 的调用方自行补包。技能镜像必须带 `python3` 作为 skillhub 运行时，因此体积更大。
- **技能镜像继承基础镜像的安全节奏**：它 `FROM` 当天已发布的基础镜像版本标签，基础镜像当天的修复会在随后的技能构建里带上；如果基础镜像构建失败或未推送，技能镜像沿用上一个已发布版本，不会静默回退到未测试的基座。
- **pnpm 允许 postinstall**：镜像里 `pnpm config set ignore-scripts false`，安装依赖时会执行包的 postinstall 脚本。这是运行构建项目所需，也让依赖脚本成为执行面的一部分。
- **无 checksum / 签名校验**：系统包依赖发行版签名，npm 包依赖 registry 完整性；`gh` 官方二进制（经 `GITHUB_MIRROR` 代理或直连）与 skillhub 安装脚本按 TLS 传输后直接执行，镜像本身不对下载物做额外校验。
- **代理站也是供应链**：CNB 侧的腾讯云 APT / npm 与 DaoCloud GitHub Release 镜像都在上游与镜像之间多了一跳；它们被入侵或投毒会影响构建产物。GitHub 侧不使用这些代理。
- **CI 插件未固定版本**：CNB 的 `imports` 指向组织仓库 `main`，`cnbcool/annotations` 用 `:latest`，这两处无法在本仓库内固定。发现行为变化时先看流水线日志。

## 报告漏洞

敏感问题请邮件联系维护者 `li.gc@icloud.com`（与 git 提交记录中的作者邮箱一致），标题前缀 `[security] dtapp/node`。在修复发布前请不要公开细节。

如果是上游依赖（Node、系统包、pnpm / yarn / deno / bun、edgeone、wrangler、esa-cli、gh、@cnbcool/cnb-cli、skillhub、clawhub、secure-skills-cli 等）的 CVE：

- 上游已修复：重新触发构建即可；
- 本镜像未跟上上游：开 issue 提醒，附上上游公告链接。
