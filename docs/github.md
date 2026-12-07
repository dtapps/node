# GitHub Actions 流水线

GitHub 侧构建四个镜像，推送到 `ghcr.io/dtapps/node`、`/alpine`、`/skill`、`/alpine/skill`（仓库改名时随 `GITHUB_REPOSITORY` 自动变化，统一转小写）。

## 文件

| 文件                                       | 作用                                          |
|--------------------------------------------|-----------------------------------------------|
| `.github/workflows/build-node.yml`         | Debian 镜像                                   |
| `.github/workflows/build-alpine.yml`       | Alpine 镜像                                   |
| `.github/workflows/build-skill.yml`        | Debian 技能镜像                               |
| `.github/workflows/build-alpine-skill.yml` | Alpine 技能镜像                               |
| `.github/scripts/build-node.sh`            | Debian 构建脚本                               |
| `.github/scripts/build-alpine.sh`          | Alpine 构建脚本                               |
| `.github/scripts/build-skill.sh`           | Debian 技能构建脚本                           |
| `.github/scripts/build-alpine-skill.sh`    | Alpine 技能构建脚本                           |
| `.github/scripts/prepare.sh`               | 构建前释放 Runner 磁盘（四个镜像 / 架构共用） |
| `.github/docker/Dockerfile.node`           | Debian Dockerfile                             |
| `.github/docker/Dockerfile.alpine`         | Alpine Dockerfile                             |
| `.github/docker/Dockerfile.skill`          | Debian 技能 Dockerfile                        |
| `.github/docker/Dockerfile.alpine-skill`   | Alpine 技能 Dockerfile                        |
| `.github/annotation*.json`                 | 构建产物元数据（不提交）                      |

## 触发

| 方式 | node                                | alpine         | skill          | alpine-skill   |
|------|-------------------------------------|----------------|----------------|----------------|
| 定时 | 每天 00:05 UTC                      | 每天 01:05 UTC | 每天 02:05 UTC | 每天 03:05 UTC |
| 手动 | `workflow_dispatch`，可填 `version` | 同左           | 同左           | 同左           |

基础镜像的 `version` 留空跟随 `node:lts-trixie` / `node:lts-alpine`；技能镜像留空用基础镜像的 `latest`，也可填它已发布的标签（`24.11` / `24.11.0`）。脚本内用正则校验后经 `env` 传入，不拼进命令行。

## 流程

1. `build` job 用 matrix 在两个原生 Runner 上并行：`ubuntu-26.04`（amd64）与 `ubuntu-26.04-arm`（arm64），各自 `checkout` → `prepare.sh`（释放预装 SDK 磁盘）→ `setup-buildx`；
2. `source` 构建脚本（`STAGE=build`），在本机架构上解析 Node 版本、基座 digest 与工具版本，构建并推送 `<node 版本>-linux-<arch>`；技能镜像的基座是本仓库已发布的 `node` / `node/alpine` 版本标签；
3. `merge` job 等两个架构都成功后，`imagetools create` 把两份清单合并成多架构 `<node 版本>`；
4. 从同一 manifest 派生单平台标签；
5. amd64 冒烟；
6. 冒烟通过后提升 `<major.minor>` / `latest`；
7. 写 `.github/annotation*.json`、Step Summary，并上传 artifact。

标签写入带 3 次重试（间隔 5 秒），应对 GHCR 短暂 5xx。

## 权限与并发

```yaml
permissions:
  contents: read
  packages: write
concurrency:
  group: build-node-${{ github.ref }}
  cancel-in-progress: false
  queue: max
```

- `packages: write` 是推镜像、写 `buildcache-<arch>`、`imagetools create` 的必需权限；未列出的权限一律不授予。
- 同一 ref 的多次触发排队执行，不取消正在运行的构建。`queue: max` 不能与 `cancel-in-progress: true` 同用。

## 变量

脚本从 Actions 内置变量派生，无需额外 secrets：

| 变量            | 来源                                       |
|-----------------|--------------------------------------------|
| `IMAGE`         | `ghcr.io/<GITHUB_REPOSITORY 小写>`         |
| `REGISTRY_USER` | `GITHUB_ACTOR`                             |
| `REVISION`      | `GITHUB_SHA`                               |
| `IMAGE_SOURCE`  | `https://github.com/<GITHUB_REPOSITORY>`   |
| 推送凭证        | `secrets.GITHUB_TOKEN`（`REGISTRY_TOKEN`） |
| `version`       | `inputs.version`                           |

## 镜像源

GitHub 侧不设镜像源：Node 基座、APT、npm、GitHub Release 全走官方默认（`registry.npmjs.org` / `github.com`）。`GITHUB_MIRROR` 默认空，需要时可手动传镜像前缀。工具版本用基座自带的 npm / node fetch 解析，不依赖 runner 上额外装 curl / jq。

## 缓存与产物

- 层缓存按架构分开写到 `<镜像>:buildcache-{amd64,arm64}`（`mode=min`）；清单不可读时自动去掉缓存重试一次。
- `annotation.json` 写入 Step Summary，并作为 `node-annotation` / `alpine-annotation` / `skill-annotation` / `alpine-skill-annotation` artifact 保留 30 天。
- 冒烟失败时版本标签已推，但 `<major.minor>` / `latest` 不提升。

## 与 CNB 的差异

| 项         | GitHub                                 | CNB                                                    |
|------------|----------------------------------------|--------------------------------------------------------|
| 构建方式   | 原生 amd64 / arm64 Runner 并行再合并   | 原生 amd64 / arm64 Runner 并行再合并                   |
| 镜像源     | 官方默认（含 github.com）              | 腾讯云 APT / APK / npm；GitHub Release 走 DaoCloud     |
| 标签派生   | `imagetools create` + 重试             | Registry API 直接 PUT manifest                         |
| 元数据落地 | Step Summary + artifact                | `cnbcool/annotations` commit 元数据                    |
| 定时       | 每天 00:05 / 01:05 / 02:05 / 03:05 UTC | 周一/三/五 00:05 / 01:05 / 02:05 / 03:05 Asia/Shanghai |

标签契约与冒烟断言两边必须一致；只改平台胶水（变量来源、镜像源、元数据落地）时各改各的。

排障见 [troubleshooting.md](troubleshooting.md)。
