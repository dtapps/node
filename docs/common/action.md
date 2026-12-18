# GitHub Action：node-run

根目录 `action.yml` 提供 composite action，在**原生 runner（Linux / macOS / Windows）**上编排 Node.js 项目：检查 Node、按需安装 CLI、执行命令、上传产物。不拉镜像、不起容器、不假设 Docker。

Node.js 由调用方准备（如 `actions/setup-node`），本 action 不安装、不校验 Node 版本——版本完全由调用方决定。

```yaml
- uses: actions/checkout@v7
- uses: actions/setup-node@v4
  with:
    node-version: 'lts/*'
- uses: dtapps/node@main
  with:
    tools: pnpm                         # 按需装 CLI；留空则用调用方已有的
    command: pnpm install --frozen-lockfile && pnpm build
    bin-dir: dist
```

可直接抄的完整示例在 [`.github/examples/node-run/`](../../.github/examples/node-run/)：npm / pnpm / monorepo 子目录 / 固定版本 / wrangler 部署。

## 输入

| 输入                | 默认值  | 说明                                                                                       |
|---------------------|---------|--------------------------------------------------------------------------------------------|
| `command`           | 空      | 在 runner 上执行的命令串，由 `native-shell` 执行；`setup-only=true` 时可留空，其他情况必填 |
| `working-directory` | `.`     | 命令执行目录，相对仓库根；也是 `bin-dir` 的基准                                            |
| `tools`             | 空      | 逗号分隔的 CLI 列表，见下表；留空则不安装任何工具（用调用方已有的）                        |
| `native-shell`      | `bash`  | `Run` 步骤的 shell；Windows 上需要 PowerShell 时设 `pwsh`                                  |
| `env`               | 空      | 多行 `KEY=VALUE`，逐行校验后写入 `GITHUB_ENV`，对安装工具与 `Run` 步骤都生效               |
| `setup-only`        | `false` | 只准备环境（装 `tools` + 导出 PATH），不执行命令、不上传产物                               |
| `bin-dir`           | 空      | 产物目录，相对 `working-directory`；留空则不上传 artifact                                  |
| `artifact-name`     | 空      | artifact 名称，留空 = `node-<OS>`                                                          |

### `tools` 可选值

| 工具            | 安装方式                                 | 对应版本 env            |
|-----------------|------------------------------------------|-------------------------|
| `pnpm`          | npm 全局                                 | `PNPM_VERSION`          |
| `yarn`          | npm 全局                                 | `YARN_VERSION`          |
| `deno`          | npm 全局（postinstall 落地二进制）       | `DENO_VERSION`          |
| `bun`           | npm 全局（postinstall 落地二进制）       | `BUN_VERSION`           |
| `gh`            | GitHub Releases 官方二进制               | `GH_VERSION`            |
| `cnb`           | npm 全局（`@cnbcool/cnb-cli`）           | `CNB_CLI_VERSION`       |
| `edgeone`       | npm 全局                                 | `EDGEONE_VERSION`       |
| `wrangler`      | npm 全局                                 | `WRANGLER_VERSION`      |
| `esa-cli`       | npm 全局                                 | `ESA_CLI_VERSION`       |
| `skillhub`      | 官方安装脚本（Python CLI，需 `python3`） | `SKILLHUB_VERSION`      |
| `clawhub`       | npm 全局（`clawhub`）                    | `CLAWHUB_VERSION`       |
| `secure-skills` | npm 全局（`secure-skills-cli`）          | `SECURE_SKILLS_VERSION` |

两个别名：

- `all`：全部基础工具（pnpm / yarn / deno / bun / gh / cnb / edgeone / wrangler / esa-cli）。
- `skill`：基础工具 + skillhub / clawhub / secure-skills。

重复项会自动去重。`skillhub` 需要 runner 上有 `python3`（GitHub runner 默认自带），本 action 不改系统包。

## 行为

- 全平台原生执行，无需 Docker；不挂卷、不进容器。
- `Check Node` 步骤检查 `node` / `npm` 是否在 PATH 中，并把 npm 全局 bin 目录输出给后续步骤；没有则直接报错。
- `Install tools` 在原生 runner 上用 npm 全局 / GitHub Releases / 官方脚本安装 CLI，不改软件源配置。
- `Export CLI path` 把 npm 全局目录与 `~/.local/bin`（skillhub 落点）写进 `GITHUB_PATH`，后续步骤可直接调用这些 CLI。
- `bin-dir` 非空时用 `actions/upload-artifact@v7` 上传；目录为空会按 `if-no-files-found: error` 失败。
- 私有 npm registry 由调用方在仓库里配 `.npmrc`；本 action 不改 registry、不处理登录。

## 版本固定

工具版本默认 `latest`，可通过 `env` 输入或 job / workflow 级 `env` 传同名变量固定，例如：

```yaml
- uses: dtapps/node@main
  with:
    tools: pnpm
    env: |
      PNPM_VERSION=10.5.0
    command: pnpm install --frozen-lockfile && pnpm build
```

Node 版本由 `actions/setup-node` 的 `node-version` 固定。要严格复现，还应把 `dtapps/node@main` 换成具体 tag 或 commit SHA。

注意 `scripts/action/install-tools.sh` 的 `*_VERSION` 与镜像 Dockerfile / 构建脚本里的同名版本源是**两侧独立**的：改任一工具版本时两边都要改，否则原生 runner 与镜像跑的版本会漂移。

## 限制

- 原生模块（node-gyp）需要编译链：Linux / macOS / Windows 上由调用方自行准备，本 action 不装系统包。
- `command` 用 `native-shell` 执行；跨平台命令差异（路径分隔符、shell 语法）由调用方处理。
- 旧 Docker 用法（`image` / `image-tag` / `image-registry` / `container-shell` 输入）已移除；需要镜像环境请直接用 `docker run` 拉本仓库发布的镜像。
- 镜像工具链与精简策略见 [toolchain.md](toolchain.md)。
