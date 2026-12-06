# 标签与元数据

两个镜像、两个平台使用同一组标签。

## 标签

| 标签                      | 示例                  | 说明                               |
|---------------------------|-----------------------|------------------------------------|
| `<node 版本>`             | `24.11.0`             | 本次构建的实际 Node 版本，每天覆盖 |
| `<major.minor>`           | `24.11`               | 该 minor 的最新成功构建            |
| `latest`                  | `latest`              | 最近一次成功构建                   |
| `<node 版本>-linux-amd64` | `24.11.0-linux-amd64` | 单平台镜像                         |
| `<node 版本>-linux-arm64` | `24.11.0-linux-arm64` | 单平台镜像                         |

提升顺序：两个原生构建分别直推 `<node 版本>-linux-amd64` / `-linux-arm64`，合并成 `<node 版本>`；冒烟通过后才提升 `<major.minor>` 与 `latest`。提升与合并都基于同一份 manifest，不会出现 digest 不一致。

`buildcache-amd64` / `buildcache-arm64` 是缓存清单，不是可运行镜像。

## 固定产物

标签会随重建前移。需要位级复现时，用元数据里的 digest（Debian 为 `node_digest`，Alpine 为 `alpine_digest`）：

```bash
docker pull ghcr.io/dtapps/node@sha256:<node_digest>
docker pull ghcr.io/dtapps/node/alpine@sha256:<alpine_digest>
docker pull docker.cnb.cool/dtapp/node@sha256:<node_digest>
docker pull docker.cnb.cool/dtapp/node/alpine@sha256:<alpine_digest>
```

## 元数据

`.cnb/annotation*.json` / `.github/annotation*.json` 常用字段；Debian 用 `node_*`，Alpine 用 `alpine_*`：

| key                                         | 内容                                                |
|---------------------------------------------|-----------------------------------------------------|
| `image_ref`                                 | 镜像仓库地址                                        |
| `node_image` / `alpine_image`               | 同 `image_ref`                                      |
| `node_digest` / `alpine_digest`             | 多架构 manifest digest                              |
| `node_digest_short` / `alpine_digest_short` | digest 前 12 位                                     |
| `node_size` / `alpine_size`                 | amd64 镜像体积                                      |
| `node_size_arm64` / `alpine_size_arm64`     | arm64 镜像体积                                      |
| `image_version`                             | 本次标签（等于 Node 版本）                          |
| `node_version`                              | 实际 Node 版本                                      |
| `base_image`                                | 基座引用，如 `node:lts-trixie` / `node:lts-alpine`  |
| `base_digest`                               | 基座 manifest digest                                |
| `pnpm_version`                              | 实际安装的 pnpm 版本                                |
| `edgeone_version`                           | 实际安装的 edgeone 版本                             |
| `wrangler_version`                          | 实际安装的 wrangler 版本                            |
| `esa_cli_version`                           | 实际安装的 esa-cli 版本                             |
| `apt_versions` / `apk_versions`             | 系统包版本表                                        |
| `tools`                                     | 工具版本汇总，如 `pnpm=10.20.0 wrangler=4.50.0 ...` |
| `built_at`                                  | 构建时间（UTC，ISO 8601）                           |
| `source_date`                               | 源码提交时间                                        |
| `revision`                                  | 提交 SHA                                            |

CNB 徽章从 `https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/{key}` 读取这些值；Alpine 用 `alpine_*` 键。GitHub 侧写入 Step Summary 与 artifact，不提供徽章。
