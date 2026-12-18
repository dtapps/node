# 工具链与通用行为

两个镜像：`node` 直接 `FROM` 官方 Node LTS 镜像；`node/skill` 派生自它。技能镜像在基础上追加 CLI。

## 镜像内容

| 类别           | `node`                                                                                                                   |
|----------------|--------------------------------------------------------------------------------------------------------------------------|
| 基座           | `node:lts-trixie`                                                                                                        |
| 运行时         | Node.js LTS、npm                                                                                                         |
| 包管理器       | `pnpm`、`yarn`（npm 上的 1.x classic）                                                                                   |
| 其他运行时     | `deno`、`bun`（npm 包，二进制由依赖包提供）                                                                              |
| 平台 CLI       | `gh`（GitHub 官方二进制）、`cnb`（`@cnbcool/cnb-cli`）                                                                   |
| 部署 CLI       | `edgeone`、`wrangler`、`esa-cli`（npm 全局安装）                                                                         |
| 系统包         | `ca-certificates`、`coreutils`、`curl`、`git`、`make`、`openssl`、`perl`、`tar`、`gzip`、`zip`、`unzip`、`tzdata`（apt） |
| 校验命令       | `sha256sum`（coreutils）、`openssl`、`shasum`（perl）——下载物校验用                                                      |
| 时区与语言     | `TZ=Asia/Shanghai`、`LANG`/`LC_ALL`=`C.UTF-8`                                                                            |
| 默认用户与入口 | `root`，`CMD ["bash"]`                                                                                                   |
| pnpm 配置      | `ignore-scripts=false`（允许依赖的 postinstall 运行）                                                                    |

`*/skill` 在基础镜像上追加：

| 类别     | 内容                                                                                     |
|----------|------------------------------------------------------------------------------------------|
| 技能 CLI | `skillhub`（官方脚本装的 Python CLI）、`clawhub`、`secure-skills`（`secure-skills-cli`） |
| 系统包   | `python3`（skillhub 的安装脚本与运行时）                                                 |

`gh` / `cnb` 在基础镜像里，技能镜像 `FROM` 基础镜像时直接继承，不再重复安装。

## 版本策略

- 基座跟随最新 LTS；手动触发可传 `24` / `24.11` / `24.11.0` 钉版本。
- 基础镜像的 `PNPM_VERSION` / `YARN_VERSION` / `DENO_VERSION` / `BUN_VERSION` / `GH_VERSION` / `CNB_CLI_VERSION` / `EDGEONE_VERSION` / `WRANGLER_VERSION` / `ESA_CLI_VERSION` 默认 `latest`：npm 包用 `npm view <pkg> version` 解析，`gh` 读 GitHub Releases 的 atom，解析后传 `--build-arg`；解析失败回退 `latest`。
- `GITHUB_MIRROR` 控制 GitHub Release 的下载前缀：CNB 侧默认 `https://files.m.daocloud.io`，GitHub 侧默认空（直连 `github.com`）。镜像没缓存到该版本资产时，Dockerfile 自动回退官方源。
- 技能镜像的 `CLAWHUB_VERSION` / `SECURE_SKILLS_VERSION` 同样走 `npm view`；`SKILLHUB_VERSION` 读官方 `version.json`。`gh` / `cnb` 版本随基础镜像，不单独钉。
- 技能镜像的基座版本不是浮动 `lts`：CI 先用 `latest` 解析出实际 Node 版本，再用该版本标签 `FROM` 基础镜像。
- 实际安装版本记录在元数据，不占标签，见 [images-and-tags.md](images-and-tags.md#元数据)。
- `action.yml` 的原生安装侧走 `scripts/action/install-tools.sh`，同一组 `*_VERSION` env 默认也是 `latest`，调用方可传同名变量钉版本。改工具版本时两侧（Dockerfile / 构建脚本与 `install-tools.sh`）都要改，避免原生 runner 与镜像跑的版本漂移。细节见 [action.md](action.md)。

## 精简策略

基础镜像刻意不装 Python / 编译器，只补一个 `make`。需要编译原生模块（node-gyp）时，在应用镜像里补包：

```bash
apt-get install -y python3 g++
```

`*/skill` 例外：`python3` 是 skillhub 的运行时，不是为编译准备的。

## git 包装

镜像内 `/usr/local/bin/git` 是一层薄包装，最终调用 `/usr/bin/git`。只有同时满足以下条件时才写入系统级 `safe.directory '*'`：

- `CI=true`
- `CNB=true`（CNB 侧）或 `GITHUB_ACTIONS=true`（GitHub 侧）
- `GIT_SHIM_SAFE_DIRECTORY=true`（必须显式设置）

其余情况原样透传，不改变本地 git 行为。排障示例见 [../troubleshooting.md](../troubleshooting.md)。
