# 构建与发布（Debian）

## 本地构建

```bash
docker build -f .github/docker/Dockerfile.node -t node:local .

# 钉住 Node 版本
docker build -f .github/docker/Dockerfile.node \
  --build-arg NODE_VERSION=24.11.0 -t node:local .

# 钉住工具版本
docker build -f .github/docker/Dockerfile.node \
  --build-arg PNPM_VERSION=10.20.0 \
  --build-arg WRANGLER_VERSION=4.50.0 \
  -t node:local .
```

国内网络可用 CNB 侧 Dockerfile（APT / npm 走腾讯云）：

```bash
docker build -f .cnb/docker/Dockerfile.node -t node:local .
```

冒烟：

```bash
docker run --rm node:local sh -c '
  node -v; npm -v; pnpm -v
  edgeone --version; wrangler --version; esa-cli --version
  date +%z
'
```

## CI 触发

| 平台   | 定时                        | 手动                          | 入口                               |
|--------|-----------------------------|-------------------------------|------------------------------------|
| CNB    | 每天 00:05（Asia/Shanghai） | 按钮 `web_trigger_build_node` | `.cnb/workflows/build-node.yml`    |
| GitHub | 每天 00:05（UTC）           | `workflow_dispatch`           | `.github/workflows/build-node.yml` |

CNB 在单个 amd64 Runner 上用 buildx 跨架构构建；GitHub 在原生 amd64 / arm64 Runner 上各构建一个架构，再合并清单。最终流程一致：

1. 在基座容器里解析真实 Node 版本、基座 digest 与工具版本；
2. 推 `<node 版本>`（同名标签每天覆盖）；
3. 从同一 manifest 派生 `<node 版本>-linux-{amd64,arm64}`；
4. 在 amd64 上冒烟；
5. 冒烟通过后才提升 `<major.minor>` / `latest`；
6. 写元数据。

## 缓存

buildx 层缓存写到 `<镜像>:buildcache-{amd64,arm64}`，`mode=min`：

```sh
--cache-from type=registry,ref=<镜像>:buildcache-<arch>
--cache-to   type=registry,ref=<镜像>:buildcache-<arch>,mode=min
```

- 缓存键跟着「解析出的 Node / 工具版本 + 基座 digest」走：上游没发新版才命中。
- `CACHE=off` 关闭缓存并强制全量重建；缓存清单不可读时自动去掉缓存重试一次。
- 仓库页面会多出 `buildcache-amd64` / `buildcache-arm64` 标签，属正常现象。

## 元数据

- CNB：`.cnb/annotation.json`，由 `cnbcool/annotations` 写成 commit 元数据。
- GitHub：`.github/annotation.json`，写入 Step Summary 并作为 `node-annotation` artifact 上传。

字段见 [images-and-tags.md](images-and-tags.md#元数据)。
