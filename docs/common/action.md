# GitHub Action：node-run

根目录 `action.yml` 提供 composite action，在 `dtapps/node` 发布的镜像（基础版或技能版，Debian / Alpine）里执行命令。

```yaml
- uses: actions/checkout@v7
- uses: dtapps/node@main
  with:
    command: pnpm install --frozen-lockfile && pnpm build
    bin-dir: dist
```

可直接抄的完整示例在 [`.github/examples/node-run/`](../../.github/examples/node-run/)：npm / pnpm / Alpine / monorepo 子目录 / digest 固定版本 / wrangler 部署。

## 输入

| 输入                | 默认值                | 说明                                                                                            |
|---------------------|-----------------------|-------------------------------------------------------------------------------------------------|
| `image`             | `node`                | `node`（Debian）/ `alpine`（Alpine）/ `skill`（Debian 技能版）/ `alpine-skill`（Alpine 技能版） |
| `image-tag`         | `latest`              | 标签，或 `sha256:...` / `@sha256:...` digest                                                    |
| `image-registry`    | `ghcr.io/dtapps/node` | 镜像仓库根命名空间；非 `node` 时拼子路径（`/alpine`、`/skill`、`/alpine/skill`）                |
| `working-directory` | `.`                   | 仓库内目录，挂载后映射到 `/workspace/<dir>`                                                     |
| `command`           | 必填                  | 由 `container-shell` 执行的命令串                                                               |
| `container-shell`   | `/bin/sh -c`          | 容器内 shell（按空白拆 argv）                                                                   |
| `env`               | 空                    | 多行 `KEY=VALUE`，逐行校验后传给容器                                                            |
| `bin-dir`           | 空                    | 相对 `working-directory` 的产物目录；非空才上传 artifact                                        |
| `artifact-name`     | 空                    | artifact 名称，留空时用 `<image>`                                                               |

## 行为

- 仅支持 Linux runner（需要 Docker）。
- 把 `GITHUB_WORKSPACE` 挂到 `/workspace`，以 `image-tag` 对应的镜像执行 `command`。
- `image: skill` / `alpine-skill` 用技能镜像，额外带 `skillhub` / `clawhub` / `secure-skills`（`gh` / `cnb` 所有镜像都有），适合调用技能商店的步骤。
- `bin-dir` 非空时用 `actions/upload-artifact@v7` 上传；目录为空会按 `if-no-files-found: error` 失败。
- 公开镜像无需登录；私有 registry 请先 `docker login` 并给 job 加 `permissions`。

## 限制

- `image-tag` 用 `latest` / `<major.minor>` 会随标签提升漂移；要严格复现请传 digest。
- 镜像不内置任何浏览器启动参数；需要 Chromium 的调用方请在 `env` 里传自己的配置。
- 镜像工具链与精简策略见 [toolchain.md](toolchain.md)。
