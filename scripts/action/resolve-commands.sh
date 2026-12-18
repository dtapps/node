#!/usr/bin/env bash
# Resolve commands：校验输入并生成 install 命令写入 GITHUB_OUTPUT。
# 全平台（Linux / macOS / Windows Git Bash）共用这一份。
#
# 传入方式：composite action 的 env（见根 action.yml 的 Resolve commands 步骤）。
set -euo pipefail

# 便于排查「跑的是哪份代码」：composite action 自己的仓库与 ref
echo "action: ${GITHUB_ACTION_REPOSITORY:-（本地路径）}@${GITHUB_ACTION_REF:-（本地路径）}"

case "${WORKING_DIRECTORY}" in
  /* | [[:alpha:]]:*)
    echo "::error::working-directory 必须是相对仓库根的路径（如 . 或 app），收到：${WORKING_DIRECTORY}"
    exit 1
    ;;
esac

case "${SETUP_ONLY}" in
  true | false) : ;;
  *)
    echo "::error::setup-only 只接受 true / false，收到：${SETUP_ONLY}"
    exit 1
    ;;
esac

case "${BIN_DIR}" in
  '') : ;;
  /* | [[:alpha:]]:*)
    echo "::error::bin-dir 必须是相对 working-directory 的路径，收到：${BIN_DIR}"
    exit 1
    ;;
esac

if [ "${SETUP_ONLY}" != 'true' ] && [ -z "${COMMAND}" ]; then
  echo "::error::command 不能为空（setup-only=true 时可留空）"
  exit 1
fi

# tools 非空才安装。命令里的 ${GITHUB_ACTION_PATH} 是字面量，由 Run 步骤的 bash 展开。
install=''
if [ -n "${TOOLS}" ]; then
  # shellcheck disable=SC2016  # 故意保留字面量，由 Run 步骤的 bash 展开
  install='bash "${GITHUB_ACTION_PATH}/scripts/action/install-tools.sh"'
fi

{
  printf 'install=%s\n' "${install}"
} >>"${GITHUB_OUTPUT}"

echo "tools: ${TOOLS:-（无）}"
echo "setup-only: ${SETUP_ONLY}"
