# Node.js 镜像（Debian）

[![定时构建](https://cnb.cool/dtapp/node/-/badge/git/latest/ci/status/crontab)](https://cnb.cool/dtapp/node/-/pipeline) [![流水线配置](https://cnb.cool/dtapp/node/-/badge/git/latest/ci/pipeline-as-code)](https://cnb.cool/dtapp/node/-/blob/main/.cnb.yml) [![漏洞扫描](https://cnb.cool/dtapp/node/-/badge/security/vulnerability/full/latest)](https://cnb.cool/dtapp/node/-/security) ![基础镜像](https://img.shields.io/badge/base-node%3Alts--trixie-339933?logo=nodedotjs&logoColor=white) ![架构](https://img.shields.io/badge/arch-amd64%20%7C%20arm64-informational) ![Node 版本](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/node_version) ![镜像大小](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/node_size) ![arm64 大小](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/node_size_arm64) ![镜像摘要](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/node_digest_short) ![镜像版本](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/image_version)

`ghcr.io/dtapps/node` / `docker.cnb.cool/dtapp/node`，基于官方 `node:lts-trixie`。

## 特点

- 包管理 `apt` / `dpkg`，shell 与入口都是 `bash`。
- glibc 环境，可以直接运行预编译原生二进制（`sharp`、`bcrypt`、旧版 native addon）。
- 工具链、版本策略与 git 包装见 [../common/toolchain.md](../common/toolchain.md)。

## 使用

```bash
docker run --rm -it ghcr.io/dtapps/node:latest bash
docker run --rm ghcr.io/dtapps/node:latest sh -c 'node -v; pnpm -v; yarn --version; deno --version; bun --version; gh --version; cnb --version; wrangler --version'
```

作为基座：

```dockerfile
FROM ghcr.io/dtapps/node:latest
RUN pnpm install --frozen-lockfile
```

## 技能版

`ghcr.io/dtapps/node/skill` 派生自本镜像（`FROM` 已发布的版本标签），在基础工具链之上只追加技能商店 CLI：`skillhub`、`clawhub`、`secure-skills`，以及 skillhub 需要的 `python3`。`gh` / `cnb` 由本镜像提供，技能镜像直接继承：

```bash
docker run --rm -it ghcr.io/dtapps/node/skill:latest bash
docker run --rm ghcr.io/dtapps/node/skill:latest sh -c 'gh --version; cnb --version; skillhub --help >/dev/null && echo ok'
```

## 相关文档

- 工具链与通用行为：[../common/toolchain.md](../common/toolchain.md)
- 本地构建 / CI 触发 / 缓存：[../common/build.md](../common/build.md)
- 标签与元数据：[../common/images-and-tags.md](../common/images-and-tags.md)
- GitHub Action：[../common/action.md](../common/action.md)
- Alpine 版：[../alpine/README.md](../alpine/README.md)
