#!/bin/sh
# ===================================================================
# CNB 专用（build-node 流水线）：两阶段构建 node 基础镜像
#
#   STAGE=build  → 在原生 Runner（cnb:arch:amd64 / cnb:arch:arm64:v8）上
#                  构建并推送单架构镜像：
#                    <registry>/<repo>:<node 版本>-linux-<arch>
#   STAGE=merge  → 合并 amd64 / arm64 清单为 <registry>/<repo>:<node 版本>，
#                  冒烟、提升 <major.minor> / latest、写元数据
#
# node/alpine 是独立的 <registry>/<repo>/alpine，由 build-alpine 流水线负责。
# 两个镜像都直接 FROM 官方 node 镜像，彼此独立、无构建先后依赖。
#
# CNB 侧独立实现，与 .github/scripts/build-node.sh 各自维护、不互相引用。
# 两侧的标签规则、冒烟断言必须保持一致；平台胶水（变量来源、镜像源、元数据落地）
# 各自维护。
#
# 与 GitHub 侧的差异：
#   1. 镜像名从 CNB_DOCKER_REGISTRY + CNB_REPO_SLUG_LOWERCASE 派生；
#   2. npm 走腾讯云 registry（Dockerfile 内配置）；
#   3. 元数据写 .cnb/annotation.json，并通过 ##[set-output] 输出变量；
#   4. 可变标签用 Registry API 直接 PUT 清单（CNB 制品库不支持 imagetools create）；
#   5. 多一层自检：脚本被 imports 改写时立刻停下。
#
# 设计约束（与 GitHub 侧一致）：
#   1. 基座跟随上游：Dockerfile 的 NODE_VERSION 默认 lts（node:lts-trixie 浮动标签，
#      自动跟随最新 LTS），手动触发可以钉版本；
#      实际 Node 版本由脚本解析后写进标签与 OCI label。
#   2. 先推 <node 版本>，冒烟通过后才提升 latest / <major.minor>。
#   3. 必须 source 执行：##[set-output] 与 export 只在当前 shell 生效。
#   4. 层缓存 = 先解析版本、再按版本构建：
#      buildx 的层缓存按 build-arg 的值算缓存键。如果每天都传字符串 latest，
#      缓存键永远不变，层会一直命中第一次构建的产物，工具再也不升级。
#      所以构建前先在基础镜像里把 latest 解析成具体版本号，
#      再以 --build-arg 传入：上游没发新版就全命中（只拉基座 + 冒烟），
#      发新版才重建对应那一层。缓存本身按架构走
#      <镜像>:buildcache-{amd64,arm64}（跨节点）。
#      CACHE=off 可关闭缓存并强制全量重建。
#
# 依赖：docker buildx（CNB services: docker 自带）、
#        curl（merge 阶段合并/提升标签走 Registry API，必需）、
#        jq 可选（体积精确求和）。
# ===================================================================

set -eu

# ---------- 常量 ----------
# 路径写死，不从环境变量读：imports 处理曾把 ${...} 改写成带引号的字面量。
DOCKERFILE=".cnb/docker/Dockerfile.node"
VARIANT="node"
STAGE="${STAGE:-}"
ARCH="${ARCH:-}"
EPOCH_DATE="1970-01-01T00:00:00Z"
MIN_IMAGE_BYTES=1048576
ANNOTATION_FILE=".cnb/annotation.json"
# 层缓存按架构分别写到 <镜像>:buildcache-<arch>，mode=min 只导出最终镜像里已有的层。
CACHE_REF_SUFFIX="buildcache"
CACHE_MODE="min"
# ---------- 输出助手 ----------
info() { printf '  %s\n' "$*"; }
# ---------- 心跳助手 ----------
# 长命令（版本解析 / buildx 构建）可能几分钟没有输出，CI 会当成卡死直接掐断。
# 这里在命令运行期间每 60 秒往 stderr 打一行，让流水线看到进程还活着。
with_heartbeat() (
  label=$1
  shift
  hb_pid=''
  (
    while :; do
      sleep 60
      printf '  [heartbeat] %s 仍在执行...\n' "${label}" >&2
    done
  ) &
  hb_pid=$!
  trap 'kill "${hb_pid}" 2>/dev/null || true' EXIT
  "$@"
)

warn() { printf '警告: %s\n' "$*" >&2; }
_selfcheck=ok
die() {
  printf '错误: %s\n' "$*" >&2
  exit 1
}

# ---------- 自检：脚本必须原样到达 runner ----------
case "${_selfcheck:-missing}" in
  ok) : ;;
  *) die '脚本被外部改写：${...} 没有正常展开（检查 .cnb.yml 的 imports 是否又引入了本脚本）' ;;
esac

# ---------- 阶段与目标架构 ----------
case "${STAGE}" in
  build | merge) : ;;
  *) die "STAGE 只接受 build / merge，收到：${STAGE:-空}" ;;
esac
if [ "${STAGE}" = "build" ]; then
  case "${ARCH}" in
    amd64 | arm64) : ;;
    *) die "STAGE=build 需要 ARCH=amd64 或 arm64，收到：${ARCH:-空}" ;;
  esac
  PLATFORM="linux/${ARCH}"
else
  [ -z "${ARCH}" ] || die "STAGE=merge 不接受 ARCH（收到：${ARCH}）"
  PLATFORM="linux/amd64"
fi

# ---------- manifest / 体积助手 ----------
manifest_digest_for() (
  ref=$1
  arch=$2
  digest=""
  if command -v jq >/dev/null 2>&1; then
    digest="$(docker buildx imagetools inspect "${ref}" \
      --format '{{json .Manifest.Manifests}}' 2>/dev/null \
      | jq -r --arg a "${arch}" \
        '.[]? | select((.platform.os // "") == "linux" and (.platform.architecture // "") == $a) | .digest' \
      | head -n 1 || true)"
  fi
  if [ -z "${digest}" ]; then
    digest="$(docker buildx imagetools inspect "${ref}" --format \
      "{{range \$m := .Manifest.Manifests}}{{with \$m.Platform}}{{if and (eq .OS \"linux\") (eq .Architecture \"${arch}\")}}{{\$m.Digest}}{{end}}{{end}}{{end}}" \
      2>/dev/null | tr -d '\n' || true)"
  fi
  printf '%s\n' "${digest}"
)

image_size_bytes() (
  ref=$1
  arch=$2
  bytes=""
  digest="$(manifest_digest_for "${ref}" "${arch}")"
  if [ -z "${digest}" ]; then
    printf '警告: 未取到 linux/%s 的清单 digest，体积记为 unknown\n' "${arch}" >&2
    printf '%s\n' "-1"
    return 0
  fi
  raw="$(docker buildx imagetools inspect "${ref%@*}@${digest}" --raw 2>/dev/null || true)"
  case "${raw}" in
    *'"layers"'*) : ;;
    *)
      printf '警告: linux/%s 取到的不是镜像清单（无 layers 字段），体积记为 unknown\n' "${arch}" >&2
      printf '%s\n' "-1"
      return 0
      ;;
  esac
  if command -v jq >/dev/null 2>&1; then
    bytes="$(printf '%s' "${raw}" \
      | jq -r '(([.layers[].size] | add) // 0) + (.config.size // 0)' 2>/dev/null || true)"
  fi
  case "${bytes:-}" in
    '' | *[!0-9]*)
      bytes="$(printf '%s' "${raw}" \
        | grep -o '"size":[[:space:]]*[0-9]\+' | grep -o '[0-9]\+' \
        | awk '{s+=$1} END{print s+0}')"
      ;;
  esac
  if [ "${bytes:-0}" -lt "${MIN_IMAGE_BYTES}" ]; then
    printf '警告: linux/%s 体积解析结果异常（%s 字节），记为 unknown\n' "${arch}" "${bytes:-0}" >&2
    printf '%s\n' "-1"
    return 0
  fi
  printf '%s\n' "${bytes}"
)

image_size_mb() (
  bytes="$(image_size_bytes "$1" "$2")"
  awk -v b="${bytes:--1}" \
    'BEGIN{ if (b < 0) print "unknown"; else printf "%.1fMB", b/1048576 }'
)

read_arg() (
  name=$1
  file=$2
  sed -n "s/^ARG ${name}=//p" "${file}" | head -n 1 \
    | sed 's/[[:space:]]*#.*//' | tr -d '[:space:]'
)

# 从 Dockerfile 读 npm registry：解析工具版本要用同一个源
read_npm_registry() (
  grep -o 'npm config set registry [^;]*' "$1" | head -n 1 \
    | sed 's/^npm config set registry //'
)

# 取解析结果：resolved_versions 是 KEY=VALUE 的换行列表
version_value() (
  printf '%s\n' "${resolved_versions}" | sed -n "s/^${1}=//p" | head -n 1
)

# 在基础镜像里解析 npm 包的 latest 版本与 gh 的 release 版本，输出 KEY=VALUE。
# 基础镜像里自带 node/npm，直接 `npm view` / `fetch`，不依赖 runner 是否装了 curl/jq。
resolve_versions() {
  resolve_tmp="$(mktemp)"
  cat >"${resolve_tmp}" <<'RESOLVE_EOF'
set -u
for pair in \
  PNPM_VERSION=pnpm \
  YARN_VERSION=yarn \
  DENO_VERSION=deno \
  BUN_VERSION=bun \
  CNB_CLI_VERSION=@cnbcool/cnb-cli \
  EDGEONE_VERSION=edgeone \
  WRANGLER_VERSION=wrangler \
  ESA_CLI_VERSION=esa-cli; do
  var="${pair%%=*}"
  pkg="${pair#*=}"
  pkg_ver="$(npm view "${pkg}" version --registry="${NPM_REGISTRY}" 2>/dev/null \
    | tail -n 1 | tr -d '[:space:]' || true)"
  case "${pkg_ver}" in
  [0-9]*) printf '%s=%s\n' "${var}" "${pkg_ver}" ;;
  *) echo "无法解析 ${pkg} 版本（得到：${pkg_ver:-空}），本次用 latest" >&2 ;;
  esac
done
# gh 用 GitHub Releases 的 atom（GITHUB_MIRROR 为空则直连）
if [ -n "${GITHUB_MIRROR}" ]; then gh_base="${GITHUB_MIRROR%/}/github.com"; else gh_base="https://github.com"; fi
gh_ver="$(node -e 'const u=process.argv[1];fetch(u).then(r=>r.text()).then(t=>{const m=t.match(/releases\/tag\/v([0-9]+\.[0-9]+\.[0-9]+)/);if(!m)process.exit(1);console.log(m[1])}).catch(()=>process.exit(1))' \
  "${gh_base}/cli/cli/releases.atom" 2>/dev/null || true)"
case "${gh_ver}" in
[0-9]*) printf 'GH_VERSION=%s\n' "${gh_ver}" ;;
*) echo "无法解析 gh 版本（得到：${gh_ver:-空}），本次用 latest" >&2 ;;
esac
RESOLVE_EOF
  resolve_b64="$(base64 <"${resolve_tmp}" | tr -d '\n')"
  rm -f "${resolve_tmp}"
  docker run --rm --platform "${PLATFORM}" \
    -e "NPM_REGISTRY=${NPM_REGISTRY}" \
    -e "GITHUB_MIRROR=${GITHUB_MIRROR}" \
    "node:${BASE_REF}" \
    sh -c "printf '%s' '${resolve_b64}' | base64 -d | sh"
}

# ---------- 0. 环境检查 ----------
: "${CNB_DOCKER_REGISTRY:?缺少环境变量 CNB_DOCKER_REGISTRY}"
: "${CNB_REPO_SLUG_LOWERCASE:?缺少环境变量 CNB_REPO_SLUG_LOWERCASE}"
: "${CNB_TOKEN_USER_NAME:?缺少环境变量 CNB_TOKEN_USER_NAME}"
: "${CNB_TOKEN:?缺少环境变量 CNB_TOKEN}"
: "${CNB_REPO_URL_HTTPS:?缺少环境变量 CNB_REPO_URL_HTTPS}"

# 凭证只在本次构建内有效
HOMEDIR="${HOME:-/root}"
MERGE_TMP=""
cleanup() {
  rm -f "$HOMEDIR/.docker/config.json"
  [ -z "${MERGE_TMP}" ] || rm -rf "${MERGE_TMP}"
}
trap cleanup EXIT

IMAGE="${CNB_DOCKER_REGISTRY}/${CNB_REPO_SLUG_LOWERCASE}"
IMAGE_SOURCE="${CNB_REPO_URL_HTTPS}"

# cron 不传 version
version="${version:-}"
# CACHE=off：关闭层缓存并强制全量重建
CACHE="${CACHE:-on}"
case "${CACHE}" in
  on | off) : ;;
  *) die "CACHE 只接受 on / off，收到：${CACHE}" ;;
esac

if [ "${STAGE}" = "build" ]; then
  echo "=============================="
  echo "🔧 原生构建 Node.js 镜像（CNB / linux-${ARCH}）"
  echo "=============================="
else
  echo "=============================="
  echo "🔗 合并多架构清单并发布 Node.js 镜像（CNB）"
  echo "=============================="
fi

# ---------- 1. version 校验 ----------
# 留空 = 跟随 Dockerfile 的 NODE_VERSION（lts）；也接受 lts / 24 / 24.11 / 24.11.0
case "$version" in
  '' | latest) : ;;
  lts | *[0-9]*) printf '%s' "${version}" | grep -Eq '^(lts|[0-9]+(\.[0-9]+){0,2})$' \
    || die "version 只接受 lts / 24 / 24.11 / 24.11.0，收到：${version}" ;;
  *) die "version 只接受 lts / 24 / 24.11 / 24.11.0，收到：${version}" ;;
esac

# ---------- 2. 基座引用 ----------
[ -f "$DOCKERFILE" ] \
  || die "找不到 ${DOCKERFILE}（当前目录 $(pwd)）：请在仓库根目录执行本脚本"
NODE_VERSION="$(read_arg NODE_VERSION "$DOCKERFILE")"
DEBIAN_VERSION="$(read_arg DEBIAN_VERSION "$DOCKERFILE")"
[ -n "${NODE_VERSION}" ] || die "无法从 ${DOCKERFILE} 解析 ARG NODE_VERSION"
[ -n "${DEBIAN_VERSION}" ] || die "无法从 ${DOCKERFILE} 解析 ARG DEBIAN_VERSION"
if [ -n "$version" ] && [ "$version" != "latest" ]; then
  NODE_VERSION="$version"
  info "version 入参 ${version}"
fi
BASE_REF="${NODE_VERSION}-${DEBIAN_VERSION}"

# ---------- 3. 解析基座的实际 Node 版本与 digest ----------
info "解析基座 node:${BASE_REF} 的实际版本"
NODE_REAL="$(docker run --rm --platform "${PLATFORM}" "node:${BASE_REF}" node -v 2>/dev/null \
  | sed 's/^v//' || true)"
printf '%s' "${NODE_REAL}" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' \
  || die "无法解析 node:${BASE_REF} 的 Node 版本（得到：${NODE_REAL:-空}），检查 Docker 服务与网络"
# 构建与 digest 都钉到解析出的确切版本：浮动标签可能在解析之后被上游改写，
# 否则会出现「标签写 24.11.0、镜像里其实是 24.11.1」这种自相矛盾的产物。
BASE_PIN="${NODE_REAL}-${DEBIAN_VERSION}"
BASE_DIGEST="$(docker buildx imagetools inspect "node:${BASE_PIN}" \
  --format '{{.Manifest.Digest}}' 2>/dev/null || true)"
[ -n "${BASE_DIGEST}" ] || BASE_DIGEST="unknown"
# 滚动 minor 固定取 major.minor（24.11.0 → 24.11）
MINOR="$(printf '%s' "${NODE_REAL}" | cut -d. -f1,2)"

# ---------- 3.1 解析工具版本（层缓存的前提） ----------
DOCKERFILE_NPM_REGISTRY="$(read_npm_registry "$DOCKERFILE")"
[ -n "${DOCKERFILE_NPM_REGISTRY}" ] || die "无法从 ${DOCKERFILE} 解析 npm registry"
TOOL_VARS="PNPM_VERSION YARN_VERSION DENO_VERSION BUN_VERSION GH_VERSION CNB_CLI_VERSION EDGEONE_VERSION WRANGLER_VERSION ESA_CLI_VERSION"
NPM_REGISTRY="${DOCKERFILE_NPM_REGISTRY}"
GITHUB_MIRROR="$(read_arg GITHUB_MIRROR "$DOCKERFILE")"

resolved_versions=""
if resolved_versions="$(with_heartbeat '解析工具版本' resolve_versions)"; then
  info "工具版本解析结果："
  printf '%s\n' "${resolved_versions}" | sed 's/^/    /'
else
  resolved_versions=""
  warn "工具版本解析失败，回退 latest：本次由 Dockerfile 在构建时解析，层缓存不生效"
fi
[ -n "${resolved_versions}" ] \
  || warn "工具版本解析没有任何结果：本次全部走 Dockerfile 里的 @latest，元数据里的版本以镜像内实际安装为准"

# ---------- 4. 时间戳与标签 ----------
BUILD_DATE="$(git log -1 --format=%cI 2>/dev/null || true)"
[ -n "${BUILD_DATE}" ] || BUILD_DATE="${EPOCH_DATE}"
# 标签就是 Node 版本号，不加日期：同名标签每天重建会覆盖
STAMP="${NODE_REAL}"
VCS_REF="${CNB_COMMIT:-unknown}"
BUILT_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

info "IMAGE        ${IMAGE}"
info "BASE_REF     node:${BASE_REF}"
info "NODE_REAL    ${NODE_REAL}"
info "BASE_DIGEST  ${BASE_DIGEST}"
info "MINOR        ${MINOR}"
info "STAMP        ${STAMP}"
info "SOURCE       ${IMAGE_SOURCE}"
info "BUILD_DATE   ${BUILD_DATE}"
info "VCS_REF      ${VCS_REF}"
info "MIRROR       ${GITHUB_MIRROR:-<直连 github.com>}"
if [ -n "${ARCH}" ]; then info "ARCH         ${ARCH}"; fi

# ---------- 5. 登录 ----------
info "登录 ${CNB_DOCKER_REGISTRY}"
printf '%s' "${CNB_TOKEN}" \
  | docker login -u "${CNB_TOKEN_USER_NAME}" --password-stdin "${CNB_DOCKER_REGISTRY}" \
  || die "docker login 失败"

# ---------- 6. buildx 自检 ----------
docker buildx version || die "docker buildx 不可用"
docker buildx inspect >/dev/null || die "buildx builder 不可用"

# ---------- 7. 原生单架构构建（STAGE=build） ----------
if [ "${STAGE}" = "build" ]; then
  CACHE_REF="${IMAGE}:${CACHE_REF_SUFFIX}-${ARCH}"
  CACHE_FROM_READY=""
  if [ "${CACHE}" = "on" ]; then
    if docker buildx imagetools inspect "${CACHE_REF}" >/dev/null 2>&1; then
      CACHE_FROM_READY=yes
      info "缓存源 ${CACHE_REF} 可读，本次尝试命中"
    else
      info "缓存源 ${CACHE_REF} 还不存在，本次只写不读"
    fi
  fi

  build_image() (
    mode=$1
    # NODE_VERSION 传解析出的确切版本（不是 lts）：FROM 必须与标签、冒烟断言一致。
    set -- \
      -t "${IMAGE}:${STAMP}-linux-${ARCH}" \
      --platform "${PLATFORM}" \
      --build-arg "NODE_VERSION=${NODE_REAL}" \
      --build-arg "DEBIAN_VERSION=${DEBIAN_VERSION}" \
      --build-arg "IMAGE_VERSION=${STAMP}" \
      --build-arg "IMAGE_SOURCE=${IMAGE_SOURCE}" \
      --build-arg "VCS_REF=${VCS_REF}" \
      --build-arg "BUILD_DATE=${BUILD_DATE}" \
      --build-arg "BASE_DIGEST=${BASE_DIGEST}" \
      --build-arg "GITHUB_MIRROR=${GITHUB_MIRROR}"
    for var in ${TOOL_VARS}; do
      val="$(version_value "${var}")"
      [ -n "${val}" ] || val="latest"
      set -- "$@" --build-arg "${var}=${val}"
    done
    case "${mode}" in
      on)
        if [ -n "${CACHE_FROM_READY}" ]; then
          set -- "$@" --cache-from "type=registry,ref=${CACHE_REF}"
        fi
        set -- "$@" --cache-to "type=registry,ref=${CACHE_REF},mode=${CACHE_MODE}"
        ;;
      off) set -- "$@" --no-cache ;;
      *) : ;;
    esac
    set -- "$@" --provenance=mode=min --sbom=false -f "${DOCKERFILE}" --push .
    with_heartbeat '构建镜像' docker buildx build "$@"
  )

  info "构建 ${IMAGE}:${STAMP}-linux-${ARCH}（${PLATFORM}）"
  if [ "${CACHE}" = "off" ]; then
    build_image off || die "node 镜像 docker buildx build 失败（CACHE=off）"
  elif ! build_image on; then
    warn "带缓存的构建失败：可能是 registry 不支持 buildx 缓存清单，去掉缓存重试一次"
    build_image plain || die "node 镜像 docker buildx build 失败"
  fi

  ARCH_DIGEST="$(docker buildx imagetools inspect "${IMAGE}:${STAMP}-linux-${ARCH}" \
    --format '{{.Manifest.Digest}}' 2>/dev/null || true)"
  [ -n "${ARCH_DIGEST}" ] || die "无法读取 ${IMAGE}:${STAMP}-linux-${ARCH} 的 manifest digest"
  info "linux/${ARCH} digest ${ARCH_DIGEST}"

  echo "=============================="
  echo "✅ 单架构构建完成 ${IMAGE}:${STAMP}-linux-${ARCH}"
  echo "=============================="
  exit 0
fi

# ---------- 直接挂 manifest（绕开 imagetools create 的 blob 复制） ----------
# CNB 制品库不支持把镜像清单当 blob 读，copy ... unexpected EOF 稳定复现、重试无效。
# 源与目标同仓库时把清单原文 PUT 到新 tag：层 blob 已在制品库里，不触发复制。
REG_HOST="${IMAGE%%/*}"
REPO_PATH="${IMAGE#*/}"
OCI_ACCEPT="application/vnd.oci.image.index.v1+json, application/vnd.oci.image.manifest.v1+json, application/vnd.docker.distribution.manifest.list.v2+json, application/vnd.docker.distribution.manifest.v2+json"

registry_auth() (
  basic="$(printf '%s:%s' "${CNB_TOKEN_USER_NAME}" "${CNB_TOKEN}" | base64 | tr -d '\n')"
  challenge="$(curl -sS -D - -o /dev/null "https://${REG_HOST}/v2/" 2>/dev/null \
    | tr -d '\r' | grep -i '^www-authenticate:' | tail -n 1 || true)"
  realm="$(printf '%s' "${challenge}" | sed -n 's/.*realm="\([^"]*\)".*/\1/p')"
  service="$(printf '%s' "${challenge}" | sed -n 's/.*service="\([^"]*\)".*/\1/p')"
  if [ -z "${realm}" ]; then
    printf 'Authorization: Basic %s\n' "${basic}"
    return 0
  fi
  # realm 自带 query 时要用 & 追加，否则会拼出两个 ?，换不到 token。
  case "${realm}" in
    *"?"*) sep='&' ;;
    *) sep='?' ;;
  esac
  token="$(curl -sS -H "Authorization: Basic ${basic}" \
    "${realm}${sep}service=${service}&scope=repository:${REPO_PATH}:pull,push" \
    | sed -n 's/.*"token":"\([^"]*\)".*/\1/p' | tr -d '\n' || true)"
  [ -n "${token}" ] || return 1
  printf 'Authorization: Bearer %s\n' "${token}"
)

# $1=目标 tag，$2=源清单引用（tag 或 sha256:digest）；成功时打印写入的 digest。
put_manifest() (
  tag=$1
  src=$2
  body="$(mktemp)"
  hdr="$(mktemp)"
  put_hdr="$(mktemp)"
  auth="$(registry_auth)" || {
    rm -f "${body}" "${hdr}" "${put_hdr}"
    return 1
  }
  if ! curl -fsS -D "${hdr}" -o "${body}" -H "${auth}" -H "Accept: ${OCI_ACCEPT}" \
    "https://${REG_HOST}/v2/${REPO_PATH}/manifests/${src}"; then
    warn "读取源清单 ${src} 失败"
    rm -f "${body}" "${hdr}" "${put_hdr}"
    return 1
  fi
  media="$(tr -d '\r' <"${hdr}" \
    | sed -n 's/^[Cc]ontent-[Tt]ype:[[:space:]]*\([^;[:space:]]*\).*/\1/p' | tail -n 1)"
  want="$(tr -d '\r' <"${hdr}" \
    | sed -n 's/^[Dd]ocker-[Cc]ontent-[Dd]igest:[[:space:]]*\([^[:space:]]*\).*/\1/p' | tail -n 1)"
  [ -n "${media}" ] || media="application/vnd.oci.image.manifest.v1+json"
  if ! curl -fsS -X PUT -D "${put_hdr}" -o /dev/null \
    -H "${auth}" -H "Content-Type: ${media}" --data-binary "@${body}" \
    "https://${REG_HOST}/v2/${REPO_PATH}/manifests/${tag}"; then
    warn "PUT ${tag} 失败（源 ${src}，Content-Type ${media}）"
    rm -f "${body}" "${hdr}" "${put_hdr}"
    return 1
  fi
  got="$(tr -d '\r' <"${put_hdr}" \
    | sed -n 's/^[Dd]ocker-[Cc]ontent-[Dd]igest:[[:space:]]*\([^[:space:]]*\).*/\1/p' | tail -n 1)"
  if [ -n "${want}" ] && [ -n "${got}" ] && [ "${want}" != "${got}" ]; then
    warn "PUT ${tag} 后 digest 不一致：${want} → ${got}"
    rm -f "${body}" "${hdr}" "${put_hdr}"
    return 1
  fi
  printf '%s\n' "${want:-unknown}"
  rm -f "${body}" "${hdr}" "${put_hdr}"
)

# 把本地文件当清单原文 PUT 到 $1，成功时打印写入的 digest。
put_manifest_body() (
  tag=$1
  body=$2
  media=$3
  hdr="$(mktemp)"
  auth="$(registry_auth)" || {
    rm -f "${hdr}"
    return 1
  }
  if ! curl -fsS -X PUT -D "${hdr}" -o /dev/null \
    -H "${auth}" -H "Content-Type: ${media}" --data-binary "@${body}" \
    "https://${REG_HOST}/v2/${REPO_PATH}/manifests/${tag}"; then
    warn "PUT ${tag} 失败（Content-Type ${media}）"
    rm -f "${hdr}"
    return 1
  fi
  got="$(tr -d '\r' <"${hdr}" \
    | sed -n 's/^[Dd]ocker-[Cc]ontent-[Dd]igest:[[:space:]]*\([^[:space:]]*\).*/\1/p' | tail -n 1)"
  rm -f "${hdr}"
  printf '%s\n' "${got:-unknown}"
)

# 读取单架构 index，输出其中 manifests 数组的原文（不含方括号）。
# 单架构构建带 provenance，推上去的是 index：一个镜像清单 + 一个证明清单，
# 合并时把两个 index 的条目原样拼起来，保留平台信息与证明清单。
fetch_index_entries() (
  ref=$1
  body=$2
  hdr=$3
  auth="$(registry_auth)" || return 1
  if ! curl -fsS -D "${hdr}" -o "${body}" -H "${auth}" -H "Accept: ${OCI_ACCEPT}" \
    "https://${REG_HOST}/v2/${REPO_PATH}/manifests/${ref}"; then
    warn "读取 ${ref} 失败"
    return 1
  fi
  if ! grep -q '"manifests"' "${body}"; then
    warn "${ref} 不是 index（缺少 manifests 字段），无法合并"
    return 1
  fi
  tr -d '\n' <"${body}" \
    | sed 's/.*"manifests"[[:space:]]*:[[:space:]]*\[//; s/\].*$//'
)

# ---------- 8. 合并多架构清单（STAGE=merge） ----------
DIGEST_AMD64="$(docker buildx imagetools inspect "${IMAGE}:${STAMP}-linux-amd64" \
  --format '{{.Manifest.Digest}}' 2>/dev/null || true)"
DIGEST_ARM64="$(docker buildx imagetools inspect "${IMAGE}:${STAMP}-linux-arm64" \
  --format '{{.Manifest.Digest}}' 2>/dev/null || true)"
[ -n "${DIGEST_AMD64}" ] || die "找不到 ${IMAGE}:${STAMP}-linux-amd64（amd64 构建可能未完成）"
[ -n "${DIGEST_ARM64}" ] || die "找不到 ${IMAGE}:${STAMP}-linux-arm64（arm64 构建可能未完成）"

info "合并 ${IMAGE}:${STAMP}"
info "  amd64 ${DIGEST_AMD64}"
info "  arm64 ${DIGEST_ARM64}"

MERGE_TMP="$(mktemp -d)"
ENTRIES_AMD64="$(fetch_index_entries "${STAMP}-linux-amd64" \
  "${MERGE_TMP}/amd64.json" "${MERGE_TMP}/amd64.hdr")" \
  || die "读取 ${IMAGE}:${STAMP}-linux-amd64 清单失败"
ENTRIES_ARM64="$(fetch_index_entries "${STAMP}-linux-arm64" \
  "${MERGE_TMP}/arm64.json" "${MERGE_TMP}/arm64.hdr")" \
  || die "读取 ${IMAGE}:${STAMP}-linux-arm64 清单失败"
[ -n "${ENTRIES_AMD64}" ] || die "${IMAGE}:${STAMP}-linux-amd64 的 manifests 为空"
[ -n "${ENTRIES_ARM64}" ] || die "${IMAGE}:${STAMP}-linux-arm64 的 manifests 为空"

INDEX_MEDIA="$(tr -d '\r' <"${MERGE_TMP}/amd64.hdr" \
  | sed -n 's/^[Cc]ontent-[Tt]ype:[[:space:]]*\([^;[:space:]]*\).*/\1/p' | tail -n 1)"
[ -n "${INDEX_MEDIA}" ] || INDEX_MEDIA="application/vnd.oci.image.index.v1+json"

{
  printf '{"schemaVersion":2,"mediaType":"%s","manifests":[' "${INDEX_MEDIA}"
  printf '%s,' "${ENTRIES_AMD64}"
  printf '%s' "${ENTRIES_ARM64}"
  printf ']}\n'
} >"${MERGE_TMP}/index.json"

INDEX_DIGEST="$(put_manifest_body "${STAMP}" "${MERGE_TMP}/index.json" "${INDEX_MEDIA}")" \
  || die "合并 ${IMAGE}:${STAMP} 失败（Registry API PUT）"
# 制品库没回 Docker-Content-Digest 时直接读一次清单 digest：
# 别把 put_manifest_body 的 unknown 写进元数据与 README 徽章。
case "${INDEX_DIGEST}" in
  sha256:*) : ;;
  *)
    INDEX_DIGEST="$(docker buildx imagetools inspect "${IMAGE}:${STAMP}" \
      --format '{{.Manifest.Digest}}' 2>/dev/null || true)"
    ;;
esac
case "${INDEX_DIGEST}" in
  sha256:*) : ;;
  *) die "合并 ${IMAGE}:${STAMP} 后取不到 digest（得到：${INDEX_DIGEST:-空}）" ;;
esac
for arch in amd64 arm64; do
  [ -n "$(manifest_digest_for "${IMAGE}:${STAMP}" "${arch}")" ] \
    || die "合并后的 ${IMAGE}:${STAMP} 缺少 linux/${arch} 条目"
done
info "合并完成 ${IMAGE}:${STAMP} ← ${INDEX_DIGEST}"

# ---------- 9. 冒烟测试（amd64） ----------
docker pull --platform linux/amd64 "${IMAGE}:${STAMP}" \
  || die "拉取 ${IMAGE}:${STAMP} 失败，latest 未提升"
info "冒烟测试 ${IMAGE}:${STAMP}（linux/amd64）"
if ! smoke_output="$(docker run --rm --platform linux/amd64 \
  -e EXPECT_NODE="${NODE_REAL}" "${IMAGE}:${STAMP}" sh -eu -c '
    fail=""
    got="$(node -v | sed "s/^v//")"
    [ "$got" = "$EXPECT_NODE" ] || fail="$fail node-version($got)"
    for b in node npm pnpm yarn deno bun git curl gh cnb edgeone wrangler esa-cli; do
      command -v "$b" >/dev/null 2>&1 || fail="$fail bin:$b"
    done
    [ "$(date +%z)" = "+0800" ] || fail="$fail tz($(date +%z))"
    # git 必须是镜像里的包装脚本（运行时按 CI 环境放开 safe.directory）
    git_path="$(command -v git 2>/dev/null || true)"
    [ "$git_path" = "/usr/local/bin/git" ] || fail="$fail git-shim($git_path)"
    # 版本命令实际跑一遍：工具默认 @latest 自动追新后，只查 presence
    # 挡不住装坏的二进制。--version / version / -v 逐个兜底。
    for b in node npm pnpm yarn deno bun gh cnb edgeone wrangler esa-cli; do
      command -v "$b" >/dev/null 2>&1 || continue
      "$b" --version >/dev/null 2>&1 \
        || "$b" version >/dev/null 2>&1 \
        || "$b" -v >/dev/null 2>&1 \
        || fail="$fail run:$b"
    done
    if [ -n "$fail" ]; then printf "FAIL%s" "$fail"; exit 1; fi
    printf "TOOLVER node=%s\n" "$(node -v 2>/dev/null | sed "s/^v//" || true)"
    printf "TOOLVER npm=%s\n" "$(npm -v 2>/dev/null || true)"
    printf "TOOLVER pnpm=%s\n" "$(pnpm -v 2>/dev/null || true)"
    printf "TOOLVER yarn=%s\n" "$(yarn --version 2>/dev/null || true)"
    printf "TOOLVER deno=%s\n" "$(deno --version 2>/dev/null | head -n 1 | sed "s/^deno //; s/ .*//" || true)"
    printf "TOOLVER bun=%s\n" "$(bun --version 2>/dev/null || true)"
    printf "TOOLVER gh=%s\n" \
      "$(gh --version 2>/dev/null | head -n 1 | sed "s/^gh version //; s/ .*//" || true)"
    # 部署 / 平台 CLI 统一从全局 node_modules 的 package.json 取版本
    npm_root="$(npm root -g 2>/dev/null || true)"
    printf "TOOLVER cnb=%s\n" \
      "$(node -p "require(process.argv[1]).version" "$npm_root/@cnbcool/cnb-cli/package.json" 2>/dev/null || true)"
    for p in edgeone wrangler esa-cli; do
      printf "TOOLVER %s=%s\n" "$p" \
        "$(node -p "require(process.argv[1]).version" "$npm_root/$p/package.json" 2>/dev/null || true)"
    done
    printf "SMOKE_OK"
  ' 2>&1)"; then
  die "node 镜像冒烟测试失败，latest 未提升：${smoke_output:-docker run 无输出}"
fi
case "${smoke_output}" in
  *SMOKE_OK*) : ;;
  *) die "node 镜像冒烟测试输出异常，latest 未提升：${smoke_output}" ;;
esac

# git 包装脚本的运行时判断：调用一次 git，看系统级 safe.directory 有没有被写上。
# 开关默认关：只有 CI=true + CNB=true + GIT_SHIM_SAFE_DIRECTORY=true 才写。
git_safe_probe() (
  docker run --rm --platform linux/amd64 "$@" "${IMAGE}:${STAMP}" \
    sh -eu -c 'git --version >/dev/null; git config --system --get-all safe.directory 2>/dev/null || true'
)

git_safe_cnb="$(git_safe_probe -e CI=true -e CNB=true -e GIT_SHIM_SAFE_DIRECTORY=true)"
case "${git_safe_cnb}" in
  *'*'*) : ;;
  *) die "CNB 流水线容器 + 显式开关下 git 未自动放开 safe.directory（得到：${git_safe_cnb:-空}），latest 未提升" ;;
esac

git_safe_plain="$(git_safe_probe)"
[ -z "${git_safe_plain}" ] \
  || die "非 CI 环境不应写 safe.directory（得到：${git_safe_plain}），latest 未提升"

git_safe_ci_only="$(git_safe_probe -e CI=true -e CNB=true)"
[ -z "${git_safe_ci_only}" ] \
  || die "没给 GIT_SHIM_SAFE_DIRECTORY=true 时不应写 safe.directory（得到：${git_safe_ci_only}），latest 未提升"

# 冒烟容器里顺手打印了每个工具的真实版本，这里解析成 KEY=VALUE
TOOL_VERSIONS_ACTUAL="$(printf '%s\n' "${smoke_output}" \
  | sed -n 's/^TOOLVER \([^=]*\)=\(..*\)$/\1=\2/p')"
actual_bin_version() (printf '%s\n' "${TOOL_VERSIONS_ACTUAL}" | sed -n "s/^$1=//p" | head -n 1)

# 系统包版本：包清单从本镜像对应的 Dockerfile 自动提取，版本取自镜像内的 dpkg 数据库。
apt_pkgs_from_dockerfile() (
  pkgs="$(sed -n '/apt_packages="/,/";/p' "$1" \
    | sed 's/apt_packages="//; s/[";]//g; s/\\//g' \
    | tr '[:space:]' '\n' \
    | grep -E '^[a-z][a-z0-9+.-]*$' \
    | grep -vxE 'export|apt-get|install|update|rm|rf|yes|no|sh|set' | sort -u)"
  if [ -n "${pkgs}" ]; then printf '%s\n' "${pkgs}"; fi
)
apt_versions_from_image() (
  img=$1
  pkgs=$2
  [ -n "${pkgs}" ] || {
    printf 'none'
    return 0
  }
  # shellcheck disable=SC2086  # 包名按空白拆成多个位置参数
  docker run --rm --platform linux/amd64 "${img}" \
    sh -c 'for p in "$@"; do v="$(dpkg-query -W -f="\${Version}" "$p" 2>/dev/null || true)"; printf "%s=%s " "$p" "${v:-absent}"; done' \
    sh ${pkgs} 2>/dev/null | sed 's/[[:space:]]*$//' || true
)
APT_VERSIONS="$(apt_versions_from_image "${IMAGE}:${STAMP}" \
  "$(apt_pkgs_from_dockerfile "${DOCKERFILE}")")"
[ -n "${APT_VERSIONS}" ] || APT_VERSIONS="unknown"

label_version="$(docker image inspect \
  --format '{{index .Config.Labels "org.opencontainers.image.version"}}' \
  "${IMAGE}:${STAMP}" 2>/dev/null || true)"
[ "${label_version}" = "${STAMP}" ] \
  || die "${VARIANT} OCI label 校验失败：org.opencontainers.image.version=${label_version:-<空>}，期望 ${STAMP}"

# ---------- 10. 提升可变标签（冒烟通过后才动） ----------
for tag in "${MINOR}" latest; do
  put_manifest "${tag}" "${STAMP}" \
    || die "提升 ${IMAGE}:${tag} 失败（Registry API PUT）"
  info "提升 ${IMAGE}:${tag} → ${STAMP}"
done

# ---------- 11. 汇总元数据 ----------
DIGEST_SHORT="$(printf '%s' "${INDEX_DIGEST#sha256:}" | cut -c1-12)"
SIZE_AMD64="$(image_size_mb "${IMAGE}:${STAMP}" amd64)"
SIZE_ARM64="$(image_size_mb "${IMAGE}:${STAMP}" arm64)"

TOOL_BINS="
PNPM_VERSION=pnpm
YARN_VERSION=yarn
DENO_VERSION=deno
BUN_VERSION=bun
GH_VERSION=gh
CNB_CLI_VERSION=cnb
EDGEONE_VERSION=edgeone
WRANGLER_VERSION=wrangler
ESA_CLI_VERSION=esa-cli
"
TOOLS_SUMMARY=""
TOOLS_JSON=""
for var in ${TOOL_VARS}; do
  val="$(version_value "${var}")"
  bin="$(printf '%s\n' "${TOOL_BINS}" | sed -n "s/^${var}=//p" | head -n 1)"
  if [ -n "${bin}" ]; then
    actual="$(actual_bin_version "${bin}")"
    actual="${actual%+dirty}"
    case "${actual}" in
      '' | unknown | '(devel)' | devel) : ;;
      *) val="${actual}" ;;
    esac
  fi
  [ -n "${val}" ] || val="latest"
  TOOLS_SUMMARY="${TOOLS_SUMMARY}$(printf '%s' "${var%%_VERSION}" | tr '[:upper:]' '[:lower:]')=${val} "
  TOOLS_JSON="${TOOLS_JSON}  \"$(printf '%s' "${var}" | tr '[:upper:]' '[:lower:]')\": \"${val}\",
"
done

# 向 CNB Stage Result 输出变量（必须 source 才生效）
printf '##[set-output image_version=%s]\n' "${STAMP}"
printf '##[set-output node_version=%s]\n' "${NODE_REAL}"
export IMAGE_VERSION="${STAMP}"

mkdir -p "$(dirname "${ANNOTATION_FILE}")"
cat >"${ANNOTATION_FILE}" <<EOF
{
  "image_ref": "${IMAGE}",
  "node_image": "${IMAGE}",
  "node_digest": "${INDEX_DIGEST}",
  "node_digest_short": "${DIGEST_SHORT}",
  "node_size": "${SIZE_AMD64}",
  "node_size_arm64": "${SIZE_ARM64}",
  "image_version": "${STAMP}",
  "node_version": "${NODE_REAL}",
  "base_image": "node:${BASE_REF}",
  "base_digest": "${BASE_DIGEST}",
  "apt_versions": "${APT_VERSIONS}",
  "tools": "${TOOLS_SUMMARY% }",
${TOOLS_JSON}  "built_at": "${BUILT_AT}",
  "source_date": "${BUILD_DATE}",
  "revision": "${VCS_REF}"
}
EOF

info "node     digest ${INDEX_DIGEST}"
info "node     size   amd64 ${SIZE_AMD64} / arm64 ${SIZE_ARM64}"
info "工具版本        ${TOOLS_SUMMARY% }"
info "元数据          ${ANNOTATION_FILE}"

echo "=============================="
echo "🎉 构建完成 ${IMAGE}:${STAMP}"
echo "=============================="
