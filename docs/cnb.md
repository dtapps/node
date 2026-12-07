# CNB 流水线

CNB 侧构建两个独立镜像，推送到 `docker.cnb.cool/dtapp/node` 与 `docker.cnb.cool/dtapp/node/alpine`。

## 文件

| 文件                              | 作用                             |
|-----------------------------------|----------------------------------|
| `.cnb.yml`                        | 入口，只做 `include`             |
| `.cnb/workflows/build-node.yml`   | Debian 镜像：cron + 手动按钮     |
| `.cnb/workflows/build-alpine.yml` | Alpine 镜像：cron + 手动按钮     |
| `.cnb/web_trigger.yml`            | 手动按钮与 `version` 输入        |
| `.cnb/settings.yml`               | NPC 角色（构建播报员）与仓库设置 |
| `.cnb/scripts/build-node.sh`      | Debian 构建脚本                  |
| `.cnb/scripts/build-alpine.sh`    | Alpine 构建脚本                  |
| `.cnb/scripts/announce-build.sh`  | 构建记录 Issue                   |
| `.cnb/docker/Dockerfile.node`     | Debian Dockerfile                |
| `.cnb/docker/Dockerfile.alpine`   | Alpine Dockerfile                |
| `.cnb/annotation*.json`           | 构建产物元数据（不提交）         |

## 触发

| 方式       | node                              | alpine                            |
|------------|-----------------------------------|-----------------------------------|
| 定时       | 周一/三/五 00:05（Asia/Shanghai） | 周一/三/五 01:05（Asia/Shanghai） |
| 手动按钮   | `web_trigger_build_node`          | `web_trigger_build_alpine`        |
| 按钮事件名 | 与 workflow 里的事件键逐字一致    | 同左                              |

手动触发可填 `version`：留空跟随 Dockerfile 的 `lts`；也接受 `lts` / `24` / `24.11` / `24.11.0`（脚本正则校验）。

停用定时任务必须把 `main:` 键**整段注释掉**。只留注释会解析成 `null`，include 合并时覆盖其它 workflow 的同名 `main`。

## 流程

两个镜像流程相同，只是路径与镜像名不同。每次事件并行启动三条 pipeline：

1. **build amd64**（`cnb:arch:amd64`）与 **build arm64**（`cnb:arch:arm64:v8`）各自原生构建：校验 `version`，从 Dockerfile 读基座，在基座容器里取实际 Node 版本与基座 digest、解析 pnpm / edgeone / wrangler / esa-cli 版本（失败回退 `latest`），再 `docker buildx build --platform linux/<arch>` 推 `<node 版本>-linux-<arch>`；
2. 两个 build pipeline 成功后分别 `cnb:resolve` 一个 key；
3. **merge**（`cnb:arch:amd64`）用两个 `cnb:await` 等 key 就绪，把两个单架构 index 的 `manifests` 拼成多架构 `<node 版本>`；
4. 在 amd64 上冒烟；
5. 冒烟通过后提升 `<major.minor>` 与 `latest`；
6. 写 `.cnb/annotation*.json`，由 `cnbcool/annotations` 写成 commit 元数据；
7. `NPC_ENABLED=true` 时更新构建记录 Issue。

任一架构构建失败时对应的 `resolve` 不会执行，死锁检测会让 merge 直接失败，`latest` 不会被提升。

两个镜像都直接 `FROM` 官方镜像，互不依赖，不需要等待另一个先完成。

## 标签提升

CNB 制品库不支持把镜像清单当 blob 读，`docker buildx imagetools create` 会稳定报 `unexpected EOF`。脚本改成直接调 Registry API：

1. 用 Basic 凭证向 `https://<registry>/v2/` 拿 `WWW-Authenticate` 挑战，换 Bearer token；
2. `GET /v2/<repo>/manifests/<源 tag 或 digest>` 取清单原文；
3. merge 时把两个单架构 index 的 `manifests` 数组拼成新 index，`PUT` 成 `<node 版本>`；
4. 提升 `<major.minor>` / `latest` 时把 `<node 版本>` 的清单原文 `PUT` 到目标 tag，并校验返回的 digest 与源一致。

源和目标同仓库时层 blob 已在制品库里，不触发复制。

## 缓存

- `--cache-from/--cache-to type=registry,ref=<镜像>:buildcache-<arch>,mode=min`，按架构分开。
- 缓存键跟着解析出的工具版本 + 基座 digest 走。
- 缓存清单读不到时自动去掉缓存重试一次。
- 手动触发时设 `CACHE=off` 可全量重建（接受 `on` / `off`）。

## 镜像源

- APT：腾讯云。
- npm：Dockerfile 内 `npm config set registry` 指向腾讯云，脚本解析版本时读同一个 registry。
- 走官方默认源的只有 GitHub 侧。

## 元数据与公告

- `.cnb/annotation.json`（node）/ `.cnb/annotation-alpine.json`：digest、体积、Node 与工具版本、系统包版本等。字段见 [common/images-and-tags.md](common/images-and-tags.md#元数据)。
- 徽章：`https://cnb.cool/dtapp/node/-/badge/annotation/commit/latest/{key}`。
- 构建记录：`announce-build.sh node|alpine` 在对应 Issue（`[镜像] <variant> 构建记录`）更新当前版本，版本变化时追加评论，周一 / 每月 1 号追加周 / 月总结。`allowFailure: true`，公告失败不影响构建结果。

## imports 限制

`imports` 引入 `dtapp/envs` 的 `docker.yml` 与 `npc.yml`。**不要把构建脚本放进 imports**：imports 会改写 `${...}`，脚本会立刻触发自检失败。脚本在仓库里由 `source` 执行，`##[set-output]` 与 `export` 才能生效。

## 排障

常见失败见 [troubleshooting.md](troubleshooting.md)，CNB 相关包括 Registry 401、manifest PUT 失败、缓存清单不可读。
