# Node.js 镜像（Debian）

[![定时构建](https://cnb.cool/dtapp/node/-/badge/git/latest/ci/status/crontab)](https://cnb.cool/dtapp/node/-/pipeline) [![流水线配置](https://cnb.cool/dtapp/node/-/badge/git/latest/ci/pipeline-as-code)](https://cnb.cool/dtapp/node/-/blob/main/.cnb.yml) [![漏洞扫描](https://cnb.cool/dtapp/node/-/badge/security/vulnerability/full/latest)](https://cnb.cool/dtapp/node/-/security) ![基础镜像](https://img.shields.io/badge/base-node%3Alts--trixie-339933?logo=nodedotjs&logoColor=white) ![架构](https://img.shields.io/badge/arch-amd64%20%7C%20arm64-informational) ![Node 版本](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/node_version) ![镜像大小](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/node_size) ![arm64 大小](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/node_size_arm64) ![镜像摘要](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/node_digest_short) ![镜像版本](https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/image_version)

`ghcr.io/dtapps/node` / `docker.cnb.cool/dtapp/node`，基于官方 `node:lts-trixie`。

## 镜像内容

| 类别       | 内容                                                                     |
|------------|--------------------------------------------------------------------------|
| 运行时     | Node.js LTS、npm                                                         |
| 全局工具   | `pnpm`、`edgeone`、`wrangler`、`esa-cli`（均由 npm 全局安装）            |
| 系统包     | `ca-certificates`、`curl`、`git`、`tzdata`（精简，不装 Python / 编译链） |
| 时区与语言 | `TZ=Asia/Shanghai`、`LANG`/`LC_ALL`=`C.UTF-8`                            |
| 工作目录   | 不设 `WORKDIR`；默认用户 `root`，入口 `bash`                             |
| pnpm 配置  | `ignore-scripts=false`（允许依赖的 postinstall 运行）                    |

版本策略：

- 基座 `node:lts-trixie` 跟随最新 LTS；手动触发可传 `24` / `24.11` / `24.11.0` 钉版本。
- `PNPM_VERSION` / `EDGEONE_VERSION` / `WRANGLER_VERSION` / `ESA_CLI_VERSION` 默认 `latest`，CI 构建前用 `npm view <pkg> version` 解析成具体版本再传 `--build-arg`；解析失败回退 `latest`。
- 实际安装版本记录在元数据，不占标签，见 [images-and-tags.md](images-and-tags.md)。

## 使用

```bash
docker run --rm -it ghcr.io/dtapps/node:latest bash
docker run --rm ghcr.io/dtapps/node:latest sh -c 'node -v; pnpm -v; wrangler --version'
```

作为基座：

```dockerfile
FROM ghcr.io/dtapps/node:latest
RUN pnpm install --frozen-lockfile
```

需要 `python3`、`make`、`g++` 才能编译的原生模块不在本镜像范围内：本镜像刻意保持精简。请在应用镜像里自行 `apt-get install` 这些依赖。

## git 包装

镜像内 `/usr/local/bin/git` 是一层薄包装，最终调用 `/usr/bin/git`。只有同时满足以下条件时才写入系统级 `safe.directory '*'`：

- `CI=true`
- `CNB=true`（CNB 侧）或 `GITHUB_ACTIONS=true`（GitHub 侧）
- `GIT_SHIM_SAFE_DIRECTORY=true`（必须显式设置）

其余情况原样透传，不改变本地 git 行为。

## 相关文档

- 本地构建 / CI 触发 / 缓存：[build.md](build.md)
- 标签与元数据：[images-and-tags.md](images-and-tags.md)
- GitHub Action：[action.md](action.md)
- Alpine 版：[../alpine/README.md](../alpine/README.md)
