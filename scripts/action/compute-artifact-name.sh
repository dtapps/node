#!/usr/bin/env bash
# Compute artifact name：算出 artifact 名称与路径写入 GITHUB_OUTPUT。
# 传入：ARTIFACT_NAME / BIN_DIR / WORKING_DIRECTORY（composite action 的 env）。
set -euo pipefail

if [ -n "${ARTIFACT_NAME}" ]; then
  name="${ARTIFACT_NAME}"
else
  name="node-${RUNNER_OS}"
fi

wd="${WORKING_DIRECTORY%/}"
if [ -z "${wd}" ] || [ "${wd}" = "." ]; then
  path="${BIN_DIR}"
else
  path="${wd}/${BIN_DIR}"
fi

{
  printf 'name=%s\n' "${name}"
  printf 'path=%s\n' "${path}"
} >>"${GITHUB_OUTPUT}"

echo "artifact ${name} ← ${path}"
