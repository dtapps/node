# 安全说明

本仓库是一个自建镜像仓库，包含两个镜像：

- `node`：基于官方 `node:lts-trixie`（Debian，自动跟随最新 LTS），增加 `pnpm`、三个部署 CLI（`edgeone` / `wrangler` / `esa-cli`）与系统包 `ca-certificates` / `curl` / `git` / `tzdata`。
- `node/alpine`：基于官方 `node:lts-alpine`（musl），内容与 Debian 版相同，系统包用 apk 安装。

两者都没有业务代码，也没有自研二进制；所有工具都是官方基座或 npm 全局包。

## 支持范围

| 标签                              | 说明                                           |
|-----------------------------------|------------------------------------------------|
| `<node 版本>`（如 `24.11.0`）     | 版本标签：每次构建推送，同名标签每天可能被覆盖 |
| `<major.minor>`（如 `24.11`）     | 该 minor 的最新一次成功构建                    |
| `latest`                          | 最近一次成功构建                               |
| `<node 版本>-linux-{amd64,arm64}` | 单平台标签，从同一份 manifest 派生             |

两个镜像的标签合同相同，但彼此独立：都直接 `FROM` 官方镜像，不存在谁等谁的构建顺序。`<major.minor>` / `latest` 只在本镜像冒烟通过后才提升。

固定产物请用 annotation 里的 digest，而不是标签：

```bash
docker pull ghcr.io/dtapps/node@sha256:<node_digest>
docker pull ghcr.io/dtapps/node/alpine@sha256:<alpine_digest>
docker pull docker.cnb.cool/dtapp/node@sha256:<node_digest>
docker pull docker.cnb.cool/dtapp/node/alpine@sha256:<alpine_digest>
```

## 补丁节奏

- 每天自动重建一次，两个镜像错开：`node`（CNB 00:05 Asia/Shanghai / GitHub 00:05 UTC）、`node/alpine`（CNB 00:35 Asia/Shanghai / GitHub 00:35 UTC）。
- 每次重建都会重新拉取上游基座、重新执行 `npm install -g`，因此上游重新推送同一 tag 时的安全修复能进入镜像。
- Node 基座默认浮动标签（`node:lts-trixie` / `node:lts-alpine`），自动跟随最新 LTS；手动触发填 `version` 可钉住 `lts` / `24` / `24.11` / `24.11.0`。
- 工具版本（pnpm、edgeone、wrangler、esa-cli）默认 `latest`，构建时用 `npm view <pkg> version` 解析成具体版本再传入；解析失败回退 `latest`。需要时可用 `--build-arg` 钉回具体版本。

## 信任面

| 来源                                              | 用途                                                   |
|---------------------------------------------------|--------------------------------------------------------|
| Docker Hub `node:lts-trixie`                      | Debian 基础镜像                                        |
| Docker Hub `node:lts-alpine`                      | Alpine 基础镜像                                        |
| `deb.debian.org`（GitHub）/ 腾讯云（CNB）         | Debian 系统包（ca-certificates / curl / git / tzdata） |
| `dl-cdn.alpinelinux.org`（GitHub）/ 腾讯云（CNB） | Alpine 系统包                                          |
| npm：`pnpm`                                       | 包管理器                                               |
| npm：`edgeone`                                    | 腾讯云 EdgeOne Pages 部署 CLI                          |
| npm：`wrangler`                                   | Cloudflare Workers CLI                                 |
| npm：`esa-cli`                                    | 阿里云 ESA CLI                                         |
| `registry.npmjs.org`（GitHub）/ 腾讯云（CNB）     | npm registry                                           |
| `cnbcool/annotations:latest`                      | 写 commit 元数据的 CI 插件                             |

GitHub 侧直连官方站，APT / APK / npm 用默认源；CNB 侧 APT / APK / npm 走腾讯云镜像，Dockerfile 内配置。代理站本身也是供应链的一部分。

镜像内的 `/usr/local/bin/git` 是包装脚本，默认透传；仅当 `CI=true` 且 CI 平台变量匹配（CNB：`CNB=true`；GitHub：`GITHUB_ACTIONS=true`）并且显式设置 `GIT_SHIM_SAFE_DIRECTORY=true` 时，才写入系统级 `safe.directory '*'`。

## 可复现性

- 同一 digest = 同一份产物（按 `@sha256:...` 拉取）。
- 每次构建都能回查，元数据按镜像分开写：
  - `node`：`.cnb/annotation.json` / `.github/annotation.json`，含 `node_digest`、`node_size`、`node_version`、`base_image`、`base_digest`、`apt_versions`、`pnpm_version`、`edgeone_version`、`wrangler_version`、`esa_cli_version`、`tools`、`built_at`、`revision`。
  - `node/alpine`：`.cnb/annotation-alpine.json` / `.github/annotation-alpine.json`，含 `alpine_digest`、`alpine_size`、`node_version`、`base_image`、`base_digest`、`apk_versions`、同名工具版本字段与 `built_at`。
- 标签会随重建前移，不能作为固定点；也不承诺「同样的命令每次都产出相同的字节」。
- 构建启用 buildx 层缓存（CNB：`<镜像>:buildcache`；GitHub：`<镜像>:buildcache-{amd64,arm64}`），缓存键跟着「解析出的工具版本 + 基座 digest」走：上游没发新版才命中。需要干净的全量重建时设 `CACHE=off`。

## 已知取舍

- **工具自动追最新**：默认 `latest` 意味着上游发版当天就进入镜像；冒烟只保证工具可执行、不保证行为不变。出问题按上面的说明钉回版本。
- **以 root 运行**：作为构建环境，不创建非 root 用户；生产运行镜像请自行降权。
- **镜像体积**：包含完整 Node 与 npm 全局包；为保持精简，不装 Python / 编译链，需要 node-gyp 的调用方自行补包。
- **pnpm 允许 postinstall**：镜像里 `pnpm config set ignore-scripts false`，安装依赖时会执行包的 postinstall 脚本。这是运行构建项目所需，也让依赖脚本成为执行面的一部分。
- **无 checksum / 签名校验**：系统包依赖发行版签名，npm 包依赖 registry 完整性；镜像本身不对下载物做额外校验。
- **CI 插件未固定版本**：CNB 的 `imports` 指向组织仓库 `main`，`cnbcool/annotations` 用 `:latest`，这两处无法在本仓库内固定。发现行为变化时先看流水线日志。

## 报告漏洞

敏感问题请邮件联系维护者 `li.gc@icloud.com`（与 git 提交记录中的作者邮箱一致），标题前缀 `[security] dtapp/node`。在修复发布前请不要公开细节。

如果是上游依赖（Node、Debian / Alpine 包、pnpm、edgeone、wrangler、esa-cli 等）的 CVE：

- 上游已修复：重新触发构建即可；
- 本镜像未跟上上游：开 issue 提醒，附上上游公告链接。
