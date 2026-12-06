# 工具链与通用行为

两个镜像平级，都直接 `FROM` 官方 Node LTS 镜像。除基座与包管理器外，镜像内容一致。

## 镜像内容

| 类别           | `node`（Debian）                                         | `node/alpine`                       |
|----------------|----------------------------------------------------------|-------------------------------------|
| 基座           | `node:lts-trixie`                                        | `node:lts-alpine`                   |
| 运行时         | Node.js LTS、npm                                         | Node.js LTS、npm（musl 构建）       |
| 全局工具       | `pnpm`、`edgeone`、`wrangler`、`esa-cli`（npm 全局安装） | 同左                                |
| 系统包         | `ca-certificates`、`curl`、`git`、`tzdata`（apt）        | 同左（apk）                         |
| 时区与语言     | `TZ=Asia/Shanghai`、`LANG`/`LC_ALL`=`C.UTF-8`            | 同左                                |
| 默认用户与入口 | `root`，`CMD ["bash"]`                                   | `root`，`CMD ["sh"]`（BusyBox ash） |
| pnpm 配置      | `ignore-scripts=false`（允许依赖的 postinstall 运行）    | 同左                                |

## 版本策略

- 基座跟随最新 LTS；手动触发可传 `24` / `24.11` / `24.11.0` 钉版本。
- `PNPM_VERSION` / `EDGEONE_VERSION` / `WRANGLER_VERSION` / `ESA_CLI_VERSION` 默认 `latest`，CI 构建前在基座容器里用 `npm view <pkg> version` 解析成具体版本再传 `--build-arg`；解析失败回退 `latest`。
- 实际安装版本记录在元数据，不占标签，见 [images-and-tags.md](images-and-tags.md#元数据)。

## 精简策略

镜像刻意不装 Python / 编译链。需要编译原生模块（node-gyp）时，在应用镜像里补包：

- Debian：`apt-get install -y python3 make g++`
- Alpine：`apk add --no-cache python3 make g++`

## git 包装

镜像内 `/usr/local/bin/git` 是一层薄包装，最终调用 `/usr/bin/git`。只有同时满足以下条件时才写入系统级 `safe.directory '*'`：

- `CI=true`
- `CNB=true`（CNB 侧）或 `GITHUB_ACTIONS=true`（GitHub 侧）
- `GIT_SHIM_SAFE_DIRECTORY=true`（必须显式设置）

其余情况原样透传，不改变本地 git 行为。排障示例见 [../troubleshooting.md](../troubleshooting.md)。
