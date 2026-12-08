# 文档索引

本仓库只做一件事：构建两个 Node.js 镜像。两套流水线（CNB / GitHub Actions）各自发布到自己的制品库，镜像内容与标签规则保持一致。

| 镜像    | 地址示例（GitHub）          | 说明                                                                                             |
|---------|-----------------------------|--------------------------------------------------------------------------------------------------|
| Node.js | `ghcr.io/dtapps/node`       | Node LTS + npm + pnpm / yarn / deno / bun + gh / cnb + edgeone / wrangler / esa-cli + git / make |
| 技能    | `ghcr.io/dtapps/node/skill` | 派生自 `node`，追加 skillhub / clawhub / secure-skills（额外装 python3）                         |

第一个直接 FROM 官方 `node:lts-trixie`，第二个 FROM 本仓库已发布的基础镜像。两个镜像共用的内容放在 `common/`，镜像文件夹只写各自的差异。

## 先看哪一篇

| 你要做的事                                     | 看这里                                                                              |
|------------------------------------------------|-------------------------------------------------------------------------------------|
| 拉镜像、在项目里用                             | [node/README.md](node/README.md)                                                    |
| 技能镜像（skillhub / clawhub / secure-skills） | [common/toolchain.md](common/toolchain.md)、[node/README.md](node/README.md#技能版) |
| 工具链、版本策略、git 包装                     | [common/toolchain.md](common/toolchain.md)                                          |
| 在 GitHub Actions 里用 composite action        | [common/action.md](common/action.md)                                                |
| 本地构建、手动触发 CI                          | [common/build.md](common/build.md)                                                  |
| 查标签、digest、固定产物                       | [common/images-and-tags.md](common/images-and-tags.md)                              |
| CNB 平台层（变量、地址、元数据）               | [cnb.md](cnb.md)                                                                    |
| GitHub Actions / GHCR 平台层                   | [github.md](github.md)                                                              |
| 构建失败排查                                   | [troubleshooting.md](troubleshooting.md)                                            |

## 事实来源

- 镜像内容：`.cnb/docker/Dockerfile.node`、`.cnb/docker/Dockerfile.skill`（GitHub 侧同名文件在 `.github/docker/`）。
- 标签与发布顺序：`.cnb/scripts/build-{node,skill}.sh`（GitHub 侧同名文件在 `.github/scripts/`）。
- 触发器：`.cnb.yml`（仅 include；cron 在各 workflow 内）、`.cnb/workflows/build-{node,skill}.yml`、`.cnb/web_trigger.yml`、`.github/workflows/build-{node,skill}.yml`。
- 文档与脚本冲突时，以脚本和 Dockerfile 为准，并回头修文档。
