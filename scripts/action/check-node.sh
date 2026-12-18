#!/usr/bin/env bash
# Check Node：有 node / npm 就继续，没有直接报错。本 action 不安装 Node.js。
# 输出 npmbin = npm 全局 bin 目录，供缓存 / PATH 步骤使用。
set -euo pipefail

if ! command -v node >/dev/null 2>&1 || ! command -v npm >/dev/null 2>&1; then
  echo "::error::没有找到 node / npm。本 action 不安装 Node.js：请先自行准备（如 actions/setup-node），或换用自带 Node 的 runner"
  exit 1
fi

# npm 全局 bin 目录：npm 从 v9 起移除了 `npm bin -g`，用 prefix 推导。
# Windows 上全局 bin 就是 prefix 本身，Unix 上是 prefix/bin。
npm_prefix="$(npm prefix -g 2>/dev/null || true)"
if [ -z "${npm_prefix}" ]; then
  echo "::error::无法解析 npm 全局目录（npm prefix -g 失败）"
  exit 1
fi
case "${RUNNER_OS}" in
  Windows) npmbin="${npm_prefix}" ;;
  *) npmbin="${npm_prefix}/bin" ;;
esac

{
  printf 'npmbin=%s\n' "${npmbin}"
} >>"${GITHUB_OUTPUT}"
echo "node=$(node -v)  npm=$(npm -v)  bin=${npmbin}"
