# Node.js 镜像（Alpine）

[![定时构建](https://cnb.cool/dtapp/node/-/badge/git/latest/ci/status/crontab)](https://cnb.cool/dtapp/node/-/pipeline) [![流水线配置](https://cnb.cool/dtapp/node/-/badge/git/latest/ci/pipeline-as-code)](https://cnb.cool/dtapp/node/-/blob/main/.cnb.yml) [![漏洞扫描](https://cnb.cool/dtapp/node/-/badge/security/vulnerability/full/latest)](https://cnb.cool/dtapp/node/-/security) ![基础镜像](https://img.shields.io/badge/base-node%3Alts--alpine-0D597F?logo=alpinelinux&logoColor=white) ![架构](https://img.shields.io/badge/arch-amd64%20%7C%20arm64-informational) ![Node 版本](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/node_version) ![镜像大小](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/alpine_size) ![arm64 大小](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/alpine_size_arm64) ![镜像摘要](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/alpine_digest_short) ![镜像版本](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/image_version)

`ghcr.io/dtapps/node/alpine` / `docker.cnb.cool/dtapp/node/alpine`，基于官方 `node:lts-alpine`（musl）。

## 镜像内容

| 类别       | 内容                                              |
|------------|---------------------------------------------------|
| 运行时     | Node.js LTS、npm（musl 构建）                     |
| 全局工具   | `pnpm`、`edgeone`、`wrangler`、`esa-cli`          |
| 系统包     | `ca-certificates`、`curl`、`git`、`tzdata`（apk） |
| 时区与语言 | `TZ=Asia/Shanghai`、`LANG`/`LC_ALL`=`C.UTF-8`     |
| 入口       | `CMD ["sh"]`（BusyBox ash），默认用户 `root`      |

工具版本策略与 Debian 版一致，见 [../node/README.md](../node/README.md)。

## 与 Debian 版的差异

| 项       | Debian（`node`）            | Alpine（`node/alpine`）     |
|----------|-----------------------------|-----------------------------|
| libc     | glibc                       | musl                        |
| 包管理   | apt / dpkg                  | apk                         |
| shell    | `bash`                      | `sh`（BusyBox）             |
| 入口     | `bash`                      | `sh`                        |
| 体积     | 较大                        | 较小                        |
| 定时构建 | 每天 00:05（Asia/Shanghai） | 每天 00:35（Asia/Shanghai） |

## 选择建议

- 依赖里有 **glibc 原生二进制**（下载来的预编译工具、部分 CLI、旧版 native addon）→ 用 Debian 版。
- 项目只跑纯 JS 与已提供 musl 预编译包的依赖（如 esbuild、sharp）→ Alpine 版更小。
- 以 `#!/bin/bash` 或 bash 语法写的脚本在 Alpine 下会失败；改用 `sh` 或自己 `apk add bash`。

## 使用

```bash
docker run --rm -it ghcr.io/dtapps/node/alpine:latest sh
docker run --rm ghcr.io/dtapps/node/alpine:latest sh -c 'node -v; pnpm -v; wrangler --version'
```

## 本地构建

```bash
docker build -f .github/docker/Dockerfile.alpine -t node-alpine:local .
docker run --rm node-alpine:local sh -c 'node -v; pnpm -v; edgeone --version; wrangler --version; esa-cli --version; date +%z'
```

## 相关文档

- 标签与元数据：[../node/images-and-tags.md](../node/images-and-tags.md)
- 构建与缓存：[../node/build.md](../node/build.md)
- GitHub Action：[../node/action.md](../node/action.md)
