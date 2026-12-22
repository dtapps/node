#!/bin/sh
# ===================================================================
# GitHub Actions 专用（build-skill 工作流）：两阶段构建 node/skill 派生镜像
#
#   产物：ghcr.io/<owner>/<repo>/skill  → node/skill
#
#   派生方式：直接 FROM 本仓库发布的 node 镜像（ghcr.io/<owner>/<repo>:<node 版本>），
#   只追加技能商店 CLI（skillhub、clawhub、secure-skills），不重复装 Node；gh / cnb 已在基础镜像。
#   因此必须先有 node 镜像的对应版本标签。
#
#   实现：GitHub 侧独立维护一份（与 CNB 各自维护，不共用）
#         · Dockerfile  .github/docker/Dockerfile.skill
#         · 构建脚本    .github/scripts/build-skill.sh
#         · 对照实现    .cnb/docker/Dockerfile.skill + .cnb/scripts/build-skill.sh
#
#   构建：两个原生 Runner 并行，各构建一个架构（不用 QEMU 跨架构）：
#         · ubuntu-26.04     → linux/amd64
#         · ubuntu-26.04-arm → linux/arm64
#         两者推 <版本>-linux-<arch> 后，merge job 合并成多架构清单。
#
#   触发：schedule（每天，晚于 build-node）/ workflow_dispatch
#
#   镜像源：npm 走官方默认；CNB 侧才用国内镜像。
#
#   标签契约与 CNB 完全一致（<node 版本> / <major.minor> / latest /
#   <版本>-linux-{amd64,arm64}），详见 docs/github.md 与
#   docs/common/images-and-tags.md。
# ===================================================================
set -eu

# ---------- 常量 ----------
DOCKERFILE=".github/docker/Dockerfile.skill"
VARIANT="skill"
STAGE="${STAGE:-}"
ARCH="${ARCH:-}"
EPOCH_DATE="1970-01-01T00:00:00Z"
MIN_IMAGE_BYTES=1048576
ANNOTATION_FILE=".github/annotation-skill.json"
CACHE_REF_SUFFIX="buildcache"
CACHE_MODE="min"
DEFAULT_NPM_REGISTRY="https://registry.npmjs.org"

info() { printf '  %s\n' "$*"; }
warn() { printf '警告: %s\n' "$*" >&2; }
die() {
  printf '错误: %s\n' "$*" >&2
  exit 1
}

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

version_value() (
  printf '%s\n' "${resolved_versions}" | sed -n "s/^${1}=//p" | head -n 1
)

# 在基础镜像里解析技能商店 CLI 的 latest 版本，输出 KEY=VALUE。
# gh / cnb 已随基础镜像安装，这里不解析、不传 build-arg；元数据从冒烟结果读取实际版本。
resolve_versions() {
  resolve_tmp="$(mktemp)"
  cat >"${resolve_tmp}" <<'RESOLVE_EOF'
set -u
for pair in \
  CLAWHUB_VERSION=clawhub \
  SECURE_SKILLS_VERSION=secure-skills-cli; do
  var="${pair%%=*}"
  pkg="${pair#*=}"
  pkg_ver="$(npm view "${pkg}" version --registry="${NPM_REGISTRY}" 2>/dev/null \
    | tail -n 1 | tr -d '[:space:]' || true)"
  case "${pkg_ver}" in
  [0-9]*) printf '%s=%s\n' "${var}" "${pkg_ver}" ;;
  *) echo "无法解析 ${pkg} 版本（得到：${pkg_ver:-空}），本次用 latest" >&2 ;;
  esac
done
# skillhub 不是 npm 包：版本取自官方 version.json。
# 用 Node 自带的 fetch（基座一定带 node），不依赖 runner 上额外装 curl / jq。
sk_ver="$(node -e '
  fetch("https://skillhub-1388575217.cos.ap-guangzhou.myqcloud.com/version.json")
    .then((r) => r.json())
    .then((j) => { if (j && j.version) console.log(String(j.version).trim()); })
    .catch(() => {});
' 2>/dev/null | tail -n 1 | tr -d '[:space:]' || true)"
case "${sk_ver}" in
[0-9]*) printf '%s=%s\n' SKILLHUB_VERSION "${sk_ver}" ;;
*) echo "无法解析 skillhub 版本（得到：${sk_ver:-空}），本次用 latest" >&2 ;;
esac
RESOLVE_EOF
  resolve_b64="$(base64 <"${resolve_tmp}" | tr -d '\n')"
  rm -f "${resolve_tmp}"
  docker run --rm \
    -e "NPM_REGISTRY=${NPM_REGISTRY}" \
    "${BASE_IMAGE}:${BASE_REF}" \
    sh -c "printf '%s' '${resolve_b64}' | base64 -d | sh"
}

# 写入标签：GHCR 支持 imagetools create 直接复制清单（可传多个源合并成 index），失败重试 3 次。
create_tag_with_retry() {
  target=$1
  shift
  attempt=1
  while [ "${attempt}" -le 3 ]; do
    if docker buildx imagetools create -t "${target}" "$@" >/dev/null 2>&1; then
      info "写入 ${target}"
      return 0
    fi
    warn "写入 ${target} 第 ${attempt} 次失败"
    attempt=$((attempt + 1))
    [ "${attempt}" -le 3 ] && sleep 5
  done
  return 1
}

# 同一个标签写两处：GHCR 必写，Docker Hub 配置了才写。
# "$@" 是 GHCR 引用；两处推的是同一次构建，digest 相同，换前缀即可复用。
create_tag_both() {
  tag=$1
  shift
  create_tag_with_retry "${IMAGE}:${tag}" "$@" || return 1
  if [ "${DOCKERHUB_ENABLED}" = "yes" ]; then
    dh_sources=""
    for src in "$@"; do
      case "${src}" in
        "${IMAGE}"@*) dh_sources="${dh_sources} ${DOCKERHUB_IMAGE}@${src#*@}" ;;
        "${IMAGE}":*) dh_sources="${dh_sources} ${DOCKERHUB_IMAGE}:${src#*:}" ;;
        *) die "不支持的标签源：${src}" ;;
      esac
    done
    # shellcheck disable=SC2086  # 源按空白拆成多个位置参数
    create_tag_with_retry "${DOCKERHUB_IMAGE}:${tag}" ${dh_sources} || return 1
  fi
}

# ---------- 0. 环境检查 ----------
: "${GITHUB_REPOSITORY:?缺少环境变量 GITHUB_REPOSITORY}"
: "${GITHUB_ACTOR:?缺少环境变量 GITHUB_ACTOR}"
: "${REGISTRY_TOKEN:?缺少环境变量 REGISTRY_TOKEN（通常是 secrets.GITHUB_TOKEN）}"

BASE_IMAGE="ghcr.io/$(printf '%s' "${GITHUB_REPOSITORY}" | tr '[:upper:]' '[:lower:]')"
IMAGE="${BASE_IMAGE}/skill"

# Docker Hub 同步是可选的：DOCKERHUB_USERNAME / DOCKERHUB_TOKEN 必须同时存在才启用。
# 目标仓库由工作流的 DOCKERHUB_IMAGE 指定（Docker Hub 仓库名不允许斜杠，node/skill 叫 node-skill）。
DOCKERHUB_IMAGE="${DOCKERHUB_IMAGE:-}"
DOCKERHUB_USERNAME="${DOCKERHUB_USERNAME:-}"
DOCKERHUB_TOKEN="${DOCKERHUB_TOKEN:-}"
DOCKERHUB_ENABLED=no
if [ -n "${DOCKERHUB_USERNAME}" ] && [ -n "${DOCKERHUB_TOKEN}" ]; then
  [ -n "${DOCKERHUB_IMAGE}" ] || die "已配置 Docker Hub 令牌但缺少 DOCKERHUB_IMAGE"
  DOCKERHUB_ENABLED=yes
fi

case "${STAGE}" in
  build | merge) : ;;
  *) die "STAGE 只接受 build / merge，收到：${STAGE:-空}" ;;
esac
if [ "${STAGE}" = "build" ]; then
  case "${ARCH}" in
    amd64 | arm64) : ;;
    *) die "STAGE=build 需要 ARCH=amd64 或 arm64，收到：${ARCH:-空}" ;;
  esac
else
  [ -z "${ARCH}" ] || die "STAGE=merge 不接受 ARCH（收到：${ARCH}）"
fi

version="${version:-}"
CACHE="${CACHE:-on}"
case "${CACHE}" in
  on | off) : ;;
  *) die "CACHE 只接受 on / off，收到：${CACHE}" ;;
esac

if [ "${STAGE}" = "build" ]; then
  echo "=============================="
  echo "🔧 构建单架构 skill 镜像（GitHub / linux-${ARCH}）"
  echo "=============================="
else
  echo "=============================="
  echo "🔗 合并多架构清单并发布 skill 镜像（GitHub）"
  echo "=============================="
fi

# ---------- 1. version 校验 ----------
case "$version" in
  '' | latest) : ;;
  lts | *[0-9]*) printf '%s' "${version}" | grep -Eq '^(lts|[0-9]+(\.[0-9]+){0,2})$' \
    || die "version 只接受基座镜像已发布的标签（latest / 24.11 / 24.11.0），收到：${version}" ;;
  *) die "version 只接受基座镜像已发布的标签（latest / 24.11 / 24.11.0），收到：${version}" ;;
esac

# ---------- 1.1 登录（派生镜像要先拉本仓库的基座镜像） ----------
info "登录 ghcr.io"
printf '%s' "${REGISTRY_TOKEN}" \
  | docker login "ghcr.io" -u "${GITHUB_ACTOR}" --password-stdin \
  || die "docker login ghcr.io 失败"

if [ "${DOCKERHUB_ENABLED}" = "yes" ]; then
  info "登录 docker.io（${DOCKERHUB_USERNAME} → ${DOCKERHUB_IMAGE}）"
  printf '%s' "${DOCKERHUB_TOKEN}" \
    | docker login docker.io -u "${DOCKERHUB_USERNAME}" --password-stdin \
    || die "docker login docker.io 失败：检查 DOCKERHUB_TOKEN 是否有 ${DOCKERHUB_IMAGE} 的推送权限"
else
  info "未提供 DOCKERHUB_USERNAME / DOCKERHUB_TOKEN，跳过 Docker Hub 同步"
fi

# ---------- 2. 基座引用 ----------
# 派生镜像：基座是本仓库发布的 node 镜像，标签就是它实际发布的版本。
# 不读 Dockerfile 的 NODE_VERSION（那里的默认值只用于本地手动构建）。
[ -f "$DOCKERFILE" ] \
  || die "找不到 ${DOCKERFILE}（当前目录 $(pwd)）：请在仓库根目录执行本脚本"
BASE_REF="${version:-latest}"
[ -n "${BASE_REF}" ] || BASE_REF="latest"

# ---------- 3. 解析基座的实际 Node 版本与 digest ----------
info "解析基座 ${BASE_IMAGE}:${BASE_REF} 的实际版本"
NODE_REAL="$(docker run --rm "${BASE_IMAGE}:${BASE_REF}" node -v 2>/dev/null \
  | sed 's/^v//' || true)"
printf '%s' "${NODE_REAL}" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' \
  || die "无法解析 ${BASE_IMAGE}:${BASE_REF} 的 Node 版本（得到：${NODE_REAL:-空}）：先确认基座镜像已发布该标签"
# digest 钉到基座具体版本：latest / minor 标签会漂移，只认实际版本标签。
BASE_PIN="${NODE_REAL}"
BASE_DIGEST="$(docker buildx imagetools inspect "${BASE_IMAGE}:${BASE_PIN}" \
  --format '{{.Manifest.Digest}}' 2>/dev/null || true)"
[ -n "${BASE_DIGEST}" ] || BASE_DIGEST="unknown"
MINOR="$(printf '%s' "${NODE_REAL}" | cut -d. -f1,2)"

# ---------- 3.1 解析工具版本（层缓存的前提） ----------
TOOL_VARS="CLAWHUB_VERSION SECURE_SKILLS_VERSION SKILLHUB_VERSION"
# 技能镜像继承基础镜像的 gh / cnb：不传 build-arg，但元数据仍记录实际版本（冒烟时读取）
META_TOOL_VARS="${TOOL_VARS} GH_VERSION CNB_CLI_VERSION"
NPM_REGISTRY="${NPM_REGISTRY:-${DEFAULT_NPM_REGISTRY}}"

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
STAMP="${NODE_REAL}"
VCS_REF="${GITHUB_SHA:-unknown}"
BUILT_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

info "IMAGE        ${IMAGE}"
info "BASE_REF     node:${BASE_REF}"
info "NODE_REAL    ${NODE_REAL}"
info "BASE_DIGEST  ${BASE_DIGEST}"
info "MINOR        ${MINOR}"
info "STAMP        ${STAMP}"
info "BUILD_DATE   ${BUILD_DATE}"
info "VCS_REF      ${VCS_REF}"
if [ -n "${ARCH}" ]; then info "ARCH         ${ARCH}"; fi

# ---------- 5. 登录：已提前到「基座引用」之前（派生镜像要先拉基座） ----------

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
      --platform "linux/${ARCH}" \
      --build-arg "BASE_IMAGE=${BASE_IMAGE}" \
      --build-arg "NODE_VERSION=${NODE_REAL}" \
      --build-arg "IMAGE_VERSION=${STAMP}" \
      --build-arg "IMAGE_SOURCE=https://github.com/${GITHUB_REPOSITORY}" \
      --build-arg "VCS_REF=${VCS_REF}" \
      --build-arg "BUILD_DATE=${BUILD_DATE}" \
      --build-arg "BASE_DIGEST=${BASE_DIGEST}"
    if [ "${DOCKERHUB_ENABLED}" = "yes" ]; then
      # 一次构建推两处，保证两个 registry 上的 digest 完全一致。
      set -- "$@" -t "${DOCKERHUB_IMAGE}:${STAMP}-linux-${ARCH}"
    fi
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

  info "构建 ${IMAGE}:${STAMP}-linux-${ARCH}（linux/${ARCH}）"
  if [ "${CACHE}" = "off" ]; then
    build_image off || die "skill 镜像 docker buildx build 失败（CACHE=off）"
  elif ! build_image on; then
    warn "带缓存的构建失败：可能是缓存清单不可用，去掉缓存重试一次"
    build_image plain || die "skill 镜像 docker buildx build 失败"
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
create_tag_both "${STAMP}" \
  "${IMAGE}@${DIGEST_AMD64}" "${IMAGE}@${DIGEST_ARM64}" \
  || die "合并 ${STAMP} 失败（GHCR / Docker Hub）"

INDEX_DIGEST="$(docker buildx imagetools inspect "${IMAGE}:${STAMP}" \
  --format '{{.Manifest.Digest}}' 2>/dev/null || true)"
[ -n "${INDEX_DIGEST}" ] || die "无法读取 ${IMAGE}:${STAMP} 的 index digest"

# ---------- 9. 从同一 manifest 派生单平台标签 ----------
for arch in amd64 arm64; do
  digest="$(manifest_digest_for "${IMAGE}:${STAMP}" "${arch}")"
  [ -n "${digest}" ] || die "未在 ${IMAGE}:${STAMP} 中找到 linux/${arch} 条目"
  create_tag_both "${STAMP}-linux-${arch}" "${IMAGE}@${digest}" \
    || die "派生 ${STAMP}-linux-${arch} 失败（GHCR / Docker Hub）"
done

# ---------- 10. 冒烟测试（amd64） ----------
docker pull --platform linux/amd64 "${IMAGE}:${STAMP}" \
  || die "拉取 ${IMAGE}:${STAMP} 失败，latest 未提升"
info "冒烟测试 ${IMAGE}:${STAMP}（linux/amd64）"
if ! smoke_output="$(docker run --rm --platform linux/amd64 \
  -e EXPECT_NODE="${NODE_REAL}" "${IMAGE}:${STAMP}" sh -eu -c '
    fail=""
    got="$(node -v | sed "s/^v//")"
    [ "$got" = "$EXPECT_NODE" ] || fail="$fail node-version($got)"
    for b in node npm pnpm git curl gh cnb skillhub clawhub secure-skills edgeone wrangler esa-cli; do
      command -v "$b" >/dev/null 2>&1 || fail="$fail bin:$b"
    done
    [ "$(date +%z)" = "+0800" ] || fail="$fail tz($(date +%z))"
    git_path="$(command -v git 2>/dev/null || true)"
    [ "$git_path" = "/usr/local/bin/git" ] || fail="$fail git-shim($git_path)"
    for b in node npm pnpm gh cnb clawhub secure-skills skillhub edgeone wrangler esa-cli; do
      command -v "$b" >/dev/null 2>&1 || continue
      "$b" --version >/dev/null 2>&1 \
        || "$b" version >/dev/null 2>&1 \
        || "$b" -v >/dev/null 2>&1 \
        || "$b" --help >/dev/null 2>&1 \
        || fail="$fail run:$b"
    done
    if [ -n "$fail" ]; then printf "FAIL%s" "$fail"; exit 1; fi
    printf "TOOLVER node=%s\n" "$(node -v 2>/dev/null | sed "s/^v//" || true)"
    printf "TOOLVER npm=%s\n" "$(npm -v 2>/dev/null || true)"
    printf "TOOLVER pnpm=%s\n" "$(pnpm -v 2>/dev/null || true)"
    printf "TOOLVER gh=%s\n" \
      "$(gh --version 2>/dev/null | head -n 1 | sed "s/^gh version //; s/ .*//" || true)"
    npm_root="$(npm root -g 2>/dev/null || true)"
    for p in edgeone wrangler esa-cli clawhub secure-skills-cli; do
      printf "TOOLVER %s=%s\n" "$p" \
        "$(node -p "require(process.argv[1]).version" "$npm_root/$p/package.json" 2>/dev/null || true)"
    done
    printf "TOOLVER cnb=%s\n" \
      "$(node -p "require(process.argv[1]).version" "$npm_root/@cnbcool/cnb-cli/package.json" 2>/dev/null || true)"
    # skillhub 是 Python CLI：版本写在 ~/.skillhub/version.json
    printf "TOOLVER skillhub=%s\n" \
      "$(node -p "require(process.argv[1]).version" "${HOME}/.skillhub/version.json" 2>/dev/null || true)"
    printf "SMOKE_OK"
  ' 2>&1)"; then
  die "skill 镜像冒烟测试失败，latest 未提升：${smoke_output:-docker run 无输出}"
fi
case "${smoke_output}" in
  *SMOKE_OK*) : ;;
  *) die "skill 镜像冒烟测试输出异常，latest 未提升：${smoke_output}" ;;
esac

git_safe_probe() (
  docker run --rm --platform linux/amd64 "$@" "${IMAGE}:${STAMP}" \
    sh -eu -c 'git --version >/dev/null; git config --system --get-all safe.directory 2>/dev/null || true'
)

git_safe_github="$(git_safe_probe -e CI=true -e GITHUB_ACTIONS=true -e GIT_SHIM_SAFE_DIRECTORY=true)"
case "${git_safe_github}" in
  *'*'*) : ;;
  *) die "GitHub 流水线容器 + 显式开关下 git 未自动放开 safe.directory（得到：${git_safe_github:-空}），latest 未提升" ;;
esac

git_safe_plain="$(git_safe_probe)"
[ -z "${git_safe_plain}" ] \
  || die "非 CI 环境不应写 safe.directory（得到：${git_safe_plain}），latest 未提升"

git_safe_ci_only="$(git_safe_probe -e CI=true -e GITHUB_ACTIONS=true)"
[ -z "${git_safe_ci_only}" ] \
  || die "没给 GIT_SHIM_SAFE_DIRECTORY=true 时不应写 safe.directory（得到：${git_safe_ci_only}），latest 未提升"

TOOL_VERSIONS_ACTUAL="$(printf '%s\n' "${smoke_output}" \
  | sed -n 's/^TOOLVER \([^=]*\)=\(..*\)$/\1=\2/p')"
actual_bin_version() (printf '%s\n' "${TOOL_VERSIONS_ACTUAL}" | sed -n "s/^$1=//p" | head -n 1)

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

# ---------- 11. 提升可变标签（冒烟通过后才动） ----------
for tag in "${MINOR}" latest; do
  create_tag_both "${tag}" "${IMAGE}:${STAMP}" \
    || die "提升 ${tag} 失败（GHCR / Docker Hub）"
done

if [ "${DOCKERHUB_ENABLED}" = "yes" ]; then
  for tag in "${STAMP}" "${STAMP}-linux-amd64" "${STAMP}-linux-arm64" "${MINOR}" latest; do
    docker buildx imagetools inspect "${DOCKERHUB_IMAGE}:${tag}" >/dev/null 2>&1 \
      || die "Docker Hub ${DOCKERHUB_IMAGE}:${tag} 不可读，镜像同步失败"
  done
  info "Docker Hub 同步完成 ${DOCKERHUB_IMAGE}:${STAMP}（含 ${MINOR} / latest / 单架构标签）"
fi

# ---------- 12. 汇总元数据 ----------
DIGEST_SHORT="$(printf '%s' "${INDEX_DIGEST#sha256:}" | cut -c1-12)"
SIZE_AMD64="$(image_size_mb "${IMAGE}:${STAMP}" amd64)"
SIZE_ARM64="$(image_size_mb "${IMAGE}:${STAMP}" arm64)"

TOOL_BINS="
GH_VERSION=gh
CNB_CLI_VERSION=cnb
CLAWHUB_VERSION=clawhub
SECURE_SKILLS_VERSION=secure-skills-cli
SKILLHUB_VERSION=skillhub
"
TOOLS_SUMMARY=""
TOOLS_JSON=""
for var in ${META_TOOL_VARS}; do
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

# 输出到 workflow（step output / summary），都是可选的，本地直接跑不会报错。
[ -n "${GITHUB_OUTPUT:-}" ] && {
  printf 'image_version=%s\n' "${STAMP}" >>"${GITHUB_OUTPUT}"
  printf 'node_version=%s\n' "${NODE_REAL}" >>"${GITHUB_OUTPUT}"
}
export IMAGE_VERSION="${STAMP}"

mkdir -p "$(dirname "${ANNOTATION_FILE}")"
cat >"${ANNOTATION_FILE}" <<EOF
{
  "image_ref": "${IMAGE}",
  "skill_image": "${IMAGE}",
  "skill_digest": "${INDEX_DIGEST}",
  "skill_digest_short": "${DIGEST_SHORT}",
  "skill_size": "${SIZE_AMD64}",
  "skill_size_arm64": "${SIZE_ARM64}",
  "image_version": "${STAMP}",
  "node_version": "${NODE_REAL}",
  "base_image": "${BASE_IMAGE}:${BASE_PIN}",
  "base_digest": "${BASE_DIGEST}",
  "apt_versions": "${APT_VERSIONS}",
  "tools": "${TOOLS_SUMMARY% }",
${TOOLS_JSON}  "built_at": "${BUILT_AT}",
  "source_date": "${BUILD_DATE}",
  "revision": "${VCS_REF}"
}
EOF

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then
  {
    printf '### skill 镜像\n\n'
    printf '| 项目 | 值 |\n| --- | --- |\n'
    printf '| 镜像 | `%s:%s` |\n' "${IMAGE}" "${STAMP}"
    printf '| Node | `%s` |\n' "${NODE_REAL}"
    printf '| 摘要 | `%s` |\n' "${DIGEST_SHORT}"
    printf '| 体积 | amd64 %s / arm64 %s |\n' "${SIZE_AMD64}" "${SIZE_ARM64}"
    printf '| 工具 | `%s` |\n' "${TOOLS_SUMMARY% }"
    printf '| 基座 | `node:%s` `%s` |\n' "${BASE_REF}" "${BASE_DIGEST}"
    if [ "${DOCKERHUB_ENABLED}" = "yes" ]; then
      printf '| Docker Hub | `%s:%s` |\n' "${DOCKERHUB_IMAGE}" "${STAMP}"
    fi
  } >>"${GITHUB_STEP_SUMMARY}"
fi

info "node     digest ${INDEX_DIGEST}"
info "node     size   amd64 ${SIZE_AMD64} / arm64 ${SIZE_ARM64}"
info "工具版本        ${TOOLS_SUMMARY% }"
info "元数据          ${ANNOTATION_FILE}"

echo "=============================="
echo "🎉 构建完成 ${IMAGE}:${STAMP}"
echo "=============================="
