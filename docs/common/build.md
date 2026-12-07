# 构建与发布

两个镜像的本地构建、CI 触发、发布顺序与缓存策略一致，区别只在 Dockerfile 路径与镜像名。

## 本地构建

```bash
# Debian
docker build -f .github/docker/Dockerfile.node -t node:local .

# Alpine
docker build -f .github/docker/Dockerfile.alpine -t node-alpine:local .

# 钉住 Node 版本
docker build -f .github/docker/Dockerfile.node \
  --build-arg NODE_VERSION=24.11.0 -t node:local .

# 钉住工具版本
docker build -f .github/docker/Dockerfile.node \
  --build-arg PNPM_VERSION=10.20.0 \
  --build-arg WRANGLER_VERSION=4.50.0 \
  -t node:local .
```

国内网络可用 CNB 侧 Dockerfile（APT / APK 与 npm 走腾讯云）：

```bash
docker build -f .cnb/docker/Dockerfile.node -t node:local .
docker build -f .cnb/docker/Dockerfile.alpine -t node-alpine:local .
```

冒烟：

```bash
docker run --rm node:local sh -c '
  node -v; npm -v; pnpm -v
  edgeone --version; wrangler --version; esa-cli --version
  date +%z
'
docker run --rm node-alpine:local sh -c '
  node -v; npm -v; pnpm -v
  edgeone --version; wrangler --version; esa-cli --version
  date +%z
'
```

## CI 触发

| 平台   | 镜像   | 定时                              | 手动                            | 入口                                 |
|--------|--------|-----------------------------------|---------------------------------|--------------------------------------|
| CNB    | node   | 周一/三/五 00:05（Asia/Shanghai） | 按钮 `web_trigger_build_node`   | `.cnb/workflows/build-node.yml`      |
| CNB    | alpine | 周一/三/五 01:05（Asia/Shanghai） | 按钮 `web_trigger_build_alpine` | `.cnb/workflows/build-alpine.yml`    |
| GitHub | node   | 每天 00:05（UTC）                 | `workflow_dispatch`             | `.github/workflows/build-node.yml`   |
| GitHub | alpine | 每天 01:05（UTC）                 | `workflow_dispatch`             | `.github/workflows/build-alpine.yml` |

手动触发可填 `version`：留空跟随 Dockerfile 的 `lts`；也接受 `lts` / `24` / `24.11` / `24.11.0`，脚本用正则校验。

## 发布流程

两个平台最终流程一致：

1. 各自在基座容器里解析真实 Node 版本、基座 digest 与工具版本，原生 amd64 / arm64 分别构建并推 `<node 版本>-linux-<arch>`；
2. 合并两个单架构清单为 `<node 版本>`（同名标签每天覆盖）；
3. 在 amd64 上冒烟；
4. 冒烟通过后才提升 `<major.minor>` / `latest`；
5. 写元数据。

平台实现细节见 [../cnb.md](../cnb.md) 与 [../github.md](../github.md)。

## 缓存

buildx 层缓存按架构写到 `<镜像>:buildcache-{amd64,arm64}`，`mode=min`：

```sh
--cache-from type=registry,ref=<镜像>:buildcache-<arch>
--cache-to   type=registry,ref=<镜像>:buildcache-<arch>,mode=min
```

- 缓存键跟着「解析出的 Node / 工具版本 + 基座 digest」走：上游没发新版才命中。
- `CACHE=off` 关闭缓存并强制全量重建；缓存清单不可读时自动去掉缓存重试一次。
- 仓库页面会多出 `buildcache-amd64` / `buildcache-arm64` 标签，属正常现象。

## 元数据

- CNB：`.cnb/annotation.json`（node）/ `.cnb/annotation-alpine.json`，由 `cnbcool/annotations` 写成 commit 元数据。
- GitHub：`.github/annotation.json`（node）/ `.github/annotation-alpine.json`，写入 Step Summary 并作为 `node-annotation` / `alpine-annotation` artifact 上传。

字段见 [images-and-tags.md](images-and-tags.md#元数据)。
