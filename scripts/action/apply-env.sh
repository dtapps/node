#!/usr/bin/env bash
# Apply env：把多行 KEY=VALUE 逐行校验后写进 GITHUB_ENV，
# 供后续步骤（Run / 上传）作为环境变量使用。
# 传入：EXTRA_ENV（composite action 的 env，见根 action.yml）。
set -euo pipefail

[ -n "${EXTRA_ENV:-}" ] || exit 0

count=0
while IFS= read -r line || [ -n "${line}" ]; do
  [ -z "${line}" ] && continue
  case "${line}" in
    *=*) printf '%s\n' "${line}" >>"${GITHUB_ENV}" ;;
    *)
      echo "::error::env 每行必须是 KEY=VALUE，收到：${line}"
      exit 1
      ;;
  esac
  count=$((count + 1))
done <<<"${EXTRA_ENV}"

echo "已写入 ${count} 条环境变量到 GITHUB_ENV"
