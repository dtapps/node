# Node.js 镜像（Alpine）

[![定时构建](https://cnb.cool/dtapp/node/-/badge/git/latest/ci/status/crontab)](https://cnb.cool/dtapp/node/-/pipeline) [![流水线配置](https://cnb.cool/dtapp/node/-/badge/git/latest/ci/pipeline-as-code)](https://cnb.cool/dtapp/node/-/blob/main/.cnb.yml) [![漏洞扫描](https://cnb.cool/dtapp/node/-/badge/security/vulnerability/full/latest)](https://cnb.cool/dtapp/node/-/security) ![基础镜像](https://img.shields.io/badge/base-node%3Alts--alpine-0D597F?logo=alpinelinux&logoColor=white) ![架构](https://img.shields.io/badge/arch-amd64%20%7C%20arm64-informational) ![Node 版本](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/node_version) ![镜像大小](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/alpine_size) ![arm64 大小](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/alpine_size_arm64) ![镜像摘要](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/alpine_digest_short) ![镜像版本](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/image_version)

`ghcr.io/dtapps/node/alpine` / `docker.cnb.cool/dtapp/node/alpine`，基于官方 `node:lts-alpine`（musl）。

## 与 Debian 版的差异

| 项       | Debian（`node`） | Alpine（`node/alpine`）         |
|----------|------------------|---------------------------------|
| libc     | glibc            | musl                            |
| 包管理   | apt / dpkg       | apk                             |
| shell    | `bash`           | `sh`（BusyBox）                 |
| 入口     | `bash`           | `sh`                            |
| deno     | npm 包（最新版） | apk community（版本跟随发行版） |
| 体积     | 较大             | 较小                            |
| 定时构建 | 00:05            | 01:05                           |

共用的工具链、版本策略与系统包见 [../common/toolchain.md](../common/toolchain.md)。

## 选择建议

- 依赖里有 **glibc 原生二进制**（下载来的预编译工具、部分 CLI、旧版 native addon）→ 用 Debian 版。
- 项目只跑纯 JS 与已提供 musl 预编译包的依赖（如 esbuild、sharp）→ Alpine 版更小。
- 以 `#!/bin/bash` 或 bash 语法写的脚本在 Alpine 下会失败；改用 `sh` 或自己 `apk add bash`。

## 使用

```bash
docker run --rm -it ghcr.io/dtapps/node/alpine:latest sh
docker run --rm ghcr.io/dtapps/node/alpine:latest sh -c 'node -v; pnpm -v; yarn --version; deno --version; bun --version; gh --version; cnb --version; wrangler --version'
```

## 技能版

`ghcr.io/dtapps/node/alpine/skill` 派生自本镜像（`FROM` 已发布的版本标签），只追加 `skillhub`、`clawhub`、`secure-skills`、`python3` 与 `bash`（skillhub 安装脚本 / 运行时需要）。`gh` / `cnb` 由本镜像提供：

```bash
docker run --rm -it ghcr.io/dtapps/node/alpine/skill:latest bash
docker run --rm ghcr.io/dtapps/node/alpine/skill:latest sh -c 'gh --version; cnb --version; skillhub --help >/dev/null && echo ok'
```

## 相关文档

- 工具链与通用行为：[../common/toolchain.md](../common/toolchain.md)
- 本地构建 / CI 触发 / 缓存：[../common/build.md](../common/build.md)
- 标签与元数据：[../common/images-and-tags.md](../common/images-and-tags.md)
- GitHub Action：[../common/action.md](../common/action.md)
- Debian 版：[../node/README.md](../node/README.md)
