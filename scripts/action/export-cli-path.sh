#!/usr/bin/env bash
# Export CLI path：把工具安装目录写进 GITHUB_PATH，后续步骤可直接用
# （setup-node 式体验）。npm 全局 bin 来自 Check Node 步骤，skillhub 落在
# ~/.local/bin。Windows 上用 USERPROFILE 拼 Windows 风格路径。
# 传入：NPM_BIN_DIR（composite action 的 env）。
set -euo pipefail

case "${RUNNER_OS}" in
  Windows) local_bin="$(cygpath -w "${HOME}/.local/bin" 2>/dev/null || printf '%s' "${USERPROFILE:-${HOME}}/.local/bin")" ;;
  *) local_bin="${HOME}/.local/bin" ;;
esac

{
  printf '%s\n' "${NPM_BIN_DIR}"
  printf '%s\n' "${local_bin}"
} >>"${GITHUB_PATH}"

echo "已把 ${NPM_BIN_DIR} 与 ${local_bin} 加入 PATH（后续步骤可用 CLI）"
