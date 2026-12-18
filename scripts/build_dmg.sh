#!/bin/bash
set -euo pipefail

# SeqBench 拖拽安装 DMG 打包脚本（含 SeqBench.app 与 Applications 快捷方式；禁 rm / 禁 /tmp）
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
BUILD_DIR="${PROJECT_DIR}/build"
APP_BUNDLE="${BUILD_DIR}/SeqBench.app"
VERSION="${VERSION:-0.5.6}"
DMG_PATH="${BUILD_DIR}/SeqBench-${VERSION}.dmg"

VERSION="${VERSION}" bash "${PROJECT_DIR}/scripts/build_app.sh"

TS="$(date '+%Y%m%d_%H%M%S')"
STAGE_DIR="${HOME}/tmp/seqbench/dmg_stage_${TS}"
mkdir -p "${STAGE_DIR}"

echo "== Staging DMG contents in ${STAGE_DIR} =="
cp -R "${APP_BUNDLE}" "${STAGE_DIR}/SeqBench.app"
ln -s /Applications "${STAGE_DIR}/Applications"

echo "== Creating compressed DMG: ${DMG_PATH} =="
DMG_OK=0
for attempt in 1 2 3; do
    if /usr/bin/hdiutil create \
        -volname "SeqBench ${VERSION}" \
        -srcfolder "${STAGE_DIR}" \
        -ov \
        -format UDZO \
        "${DMG_PATH}"; then
        DMG_OK=1
        break
    fi
    echo "WARN: hdiutil create attempt ${attempt} failed, retrying..." >&2
    sleep 3
done
if [ "${DMG_OK}" -ne 1 ]; then
    echo "ERROR: hdiutil create failed after 3 attempts" >&2
    exit 1
fi

echo "== Verifying DMG integrity =="
/usr/bin/hdiutil verify "${DMG_PATH}"

echo "== DMG ready: ${DMG_PATH} =="
