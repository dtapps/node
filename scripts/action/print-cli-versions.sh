#!/usr/bin/env bash
# Print CLI versions：把已装工具的版本打进日志，方便核对版本 pin 与缓存内容。
# 仅日志用途：缺工具 / 版本命令失败都不阻断（action.yml 里也设了 continue-on-error）。
# 传入：TOOLS（composite action 的 env）。
set -uo pipefail

printf 'node=%s  npm=%s\n' "$(node -v 2>/dev/null || echo '-')" "$(npm -v 2>/dev/null || echo '-')"

check() {
  bin="$1"
  if command -v "${bin}" >/dev/null 2>&1; then
    printf '%-16s %s\n' "${bin}" "$("${bin}" --version 2>&1 | head -n 1)"
  fi
}

check pnpm
check yarn
check deno
check bun
check gh
check cnb
check edgeone
check wrangler
check esa-cli
check skillhub
check clawhub
check secure-skills
