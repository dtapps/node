#!/usr/bin/env bash
# Install tools：按 TOOLS 原生安装 CLI，全平台共用。
#
# 来源与镜像保持一致（见 .github/docker/Dockerfile.node / Dockerfile.skill）：
#   · npm 全局：pnpm / yarn / deno / bun / cnb / edgeone / wrangler / esa-cli /
#     clawhub / secure-skills（cnb 与 secure-skills 的 npm 包名不同）
#   · GitHub CLI：官方 release 二进制（GITHUB_MIRROR 可覆盖）
#   · skillhub：官方安装脚本（Python CLI，装到 ~/.local/bin）
#
# 版本默认 latest，可在 workflow 用同名 env 覆盖以钉版本。
# 传入：TOOLS（composite action 的 env）。
set -euo pipefail

echo "action: ${GITHUB_ACTION_REPOSITORY:-（本地路径）}@${GITHUB_ACTION_REF:-（本地路径）}"

# ---- 版本 pin 点：升级改这里（也可在 workflow 用同名 env 覆盖）----
PNPM_VERSION="${PNPM_VERSION:-latest}"
YARN_VERSION="${YARN_VERSION:-latest}"
DENO_VERSION="${DENO_VERSION:-latest}"
BUN_VERSION="${BUN_VERSION:-latest}"
GH_VERSION="${GH_VERSION:-latest}"
CNB_CLI_VERSION="${CNB_CLI_VERSION:-latest}"
EDGEONE_VERSION="${EDGEONE_VERSION:-latest}"
WRANGLER_VERSION="${WRANGLER_VERSION:-latest}"
ESA_CLI_VERSION="${ESA_CLI_VERSION:-latest}"
SKILLHUB_VERSION="${SKILLHUB_VERSION:-latest}"
CLAWHUB_VERSION="${CLAWHUB_VERSION:-latest}"
SECURE_SKILLS_VERSION="${SECURE_SKILLS_VERSION:-latest}"

BASE_TOOLS="pnpm yarn deno bun gh cnb edgeone wrangler esa-cli"
SKILL_TOOLS="skillhub clawhub secure-skills"
ALL_TOOLS="${BASE_TOOLS} ${SKILL_TOOLS}"

tool_pin() {
  case "$1" in
    pnpm) printf '%s' "${PNPM_VERSION}" ;;
    yarn) printf '%s' "${YARN_VERSION}" ;;
    deno) printf '%s' "${DENO_VERSION}" ;;
    bun) printf '%s' "${BUN_VERSION}" ;;
    gh) printf '%s' "${GH_VERSION}" ;;
    cnb) printf '%s' "${CNB_CLI_VERSION}" ;;
    edgeone) printf '%s' "${EDGEONE_VERSION}" ;;
    wrangler) printf '%s' "${WRANGLER_VERSION}" ;;
    esa-cli) printf '%s' "${ESA_CLI_VERSION}" ;;
    skillhub) printf '%s' "${SKILLHUB_VERSION}" ;;
    clawhub) printf '%s' "${CLAWHUB_VERSION}" ;;
    secure-skills) printf '%s' "${SECURE_SKILLS_VERSION}" ;;
    *) printf 'latest' ;;
  esac
}

npm_pkg() {
  case "$1" in
    cnb) printf '%s' '@cnbcool/cnb-cli' ;;
    secure-skills) printf '%s' 'secure-skills-cli' ;;
    *) printf '%s' "$1" ;;
  esac
}

# ---- 展开 tools：逗号分隔，支持 all / skill 两组别名，去重 ----
tools=()
seen=','
raw_tools="${TOOLS:-}"
raw_tools="${raw_tools//,/ }"
for t in ${raw_tools}; do
  # 去掉首尾空白（bash 3.2 兼容写法，macOS runner 自带老 bash）
  t="${t#"${t%%[![:space:]]*}"}"
  t="${t%"${t##*[![:space:]]}"}"
  [ -n "${t}" ] || continue
  # shellcheck disable=SC2086  # set -- 有意按空白拆成 argv
  case "${t}" in
    all) set -- ${ALL_TOOLS} ;;
    skill) set -- ${ALL_TOOLS} ;;
    *) set -- "${t}" ;;
  esac
  for item in "$@"; do
    case ",${seen}," in
      *",${item},"*) continue ;;
    esac
    seen="${seen}${item},"
    tools+=("${item}")
  done
done
[ "${#tools[@]}" -gt 0 ] || {
  echo "::error::tools 解析后为空"
  exit 1
}

for t in "${tools[@]}"; do
  case "${t}" in
    pnpm | yarn | deno | bun | gh | cnb | edgeone | wrangler | esa-cli | skillhub | clawhub | secure-skills) : ;;
    *)
      echo "::error::未知工具：${t}；可选：${ALL_TOOLS// /, }（另可用 all / skill）"
      exit 1
      ;;
  esac
done
echo "安装工具：${tools[*]}"

# ---- 1. npm 全局工具（一次装完，少一层下载）----
npm_specs=()
for t in "${tools[@]}"; do
  case "${t}" in
    gh | skillhub) continue ;;
  esac
  ver="$(tool_pin "${t}")"
  pkg="$(npm_pkg "${t}")"
  if [ "${ver}" = "latest" ]; then
    npm_specs+=("${pkg}")
  else
    npm_specs+=("${pkg}@${ver}")
  fi
done

if [ "${#npm_specs[@]}" -gt 0 ]; then
  # ignore-scripts=false 不能省：deno / bun / pnpm 的 npm 包靠 postinstall 落地二进制
  echo "--- npm 全局安装 ---"
  npm install -g --no-fund --no-audit --ignore-scripts=false \
    ${npm_specs[@]+"${npm_specs[@]}"}
fi

# ---- 2. GitHub CLI：官方 release 二进制（发行版仓库里的 gh 太旧，故意不用）----
install_gh() {
  os=''
  case "$(uname -s)" in
    Linux*) os='linux' ;;
    Darwin*) os='darwin' ;;
    MINGW* | MSYS* | CYGWIN*) os='windows' ;;
    *)
      echo "::error::gh 不支持的系统：$(uname -s)"
      exit 1
      ;;
  esac
  arch=''
  case "$(uname -m)" in
    x86_64 | amd64) arch='amd64' ;;
    arm64 | aarch64) arch='arm64' ;;
    *)
      echo "::error::gh 不支持的架构：$(uname -m)"
      exit 1
      ;;
  esac

  ver="${GH_VERSION#v}"
  bases=''
  if [ -n "${GITHUB_MIRROR:-}" ]; then bases="${GITHUB_MIRROR%/}/github.com"; fi
  bases="${bases} https://github.com"
  tmp="$(mktemp -d)"
  trap 'rm -rf "${tmp}"' RETURN

  if [ "${ver}" = "latest" ]; then
    ver=''
    for base in ${bases}; do
      if curl -fsSL --retry 2 --connect-timeout 20 -o "${tmp}/gh.atom" \
        "${base}/cli/cli/releases.atom"; then
        ver="$(grep -oE 'releases/tag/v[0-9]+\.[0-9]+\.[0-9]+' "${tmp}/gh.atom" \
          | head -n 1 | sed 's|.*/tag/v||')"
        [ -n "${ver}" ] && break
      fi
    done
  fi
  [ -n "${ver}" ] || {
    echo "::error::无法解析 GitHub CLI 版本"
    exit 1
  }

  got=''
  if [ "${os}" = 'windows' ]; then
    ext='zip'
  else
    ext='tar.gz'
  fi
  for base in ${bases}; do
    url="${base}/cli/cli/releases/download/v${ver}/gh_${ver}_${os}_${arch}.${ext}"
    if curl -fsSL --retry 2 --connect-timeout 20 -o "${tmp}/gh.${ext}" "${url}"; then
      got=1
      break
    fi
  done
  [ -n "${got}" ] || {
    echo "::error::下载 GitHub CLI ${ver}（${os}_${arch}）失败"
    exit 1
  }

  # 装到 npm 全局 bin（由 Export CLI path 步骤加入 PATH）
  dest="$(npm prefix -g 2>/dev/null || true)"
  [ -n "${dest}" ] || {
    echo "::error::无法解析 npm 全局目录"
    exit 1
  }
  case "${RUNNER_OS}" in
    Windows) : ;;
    *) dest="${dest}/bin" ;;
  esac
  mkdir -p "${dest}"
  if [ "${os}" = 'windows' ]; then
    unzip -q -o "${tmp}/gh.zip" -d "${tmp}"
    cp "${tmp}/gh_${ver}_windows_${arch}/bin/gh.exe" "${dest}/gh.exe"
  else
    tar -xzf "${tmp}/gh.tar.gz" -C "${tmp}"
    cp "${tmp}/gh_${ver}_${os}_${arch}/bin/gh" "${dest}/gh"
  fi
  chmod 0755 "${dest}/gh" 2>/dev/null || true
  echo "gh ${ver} → ${dest}"
}

for t in "${tools[@]}"; do
  [ "${t}" = 'gh' ] && install_gh
done

# ---- 3. skillhub：官方脚本（Python CLI，装到 ~/.local/bin）----
for t in "${tools[@]}"; do
  [ "${t}" = 'skillhub' ] || continue
  if ! command -v python3 >/dev/null 2>&1; then
    echo "::error::skillhub 是 Python CLI，需要 python3；请先自行安装（本 action 不改系统包）"
    exit 1
  fi
  if [ "${SKILLHUB_VERSION}" = "latest" ]; then
    curl -fsSL https://skillhub.cn/install/install.sh \
      | bash -s -- --cli-only --no-self-upgrade
  else
    curl -fsSL https://skillhub.cn/install/install.sh \
      | bash -s -- --cli-only --no-self-upgrade --kit-version "${SKILLHUB_VERSION}"
  fi
  echo "skillhub → ${HOME}/.local/bin"
done

echo "--- 已安装 ---"
npm ls -g --depth=0 || true
