#!/usr/bin/env bash
# 一键构建：源码 -> 依赖 -> 宿主工具 -> libmain.so -> APK
set -euo pipefail
cd "$(dirname "$0")"

bash scripts/fetch_sources.sh
bash scripts/build_deps.sh
bash scripts/build_host_tools.sh
bash scripts/build_openttd.sh
bash scripts/fetch_assets.sh
bash scripts/package_apk.sh

echo
echo "完成：$(ls -1 dist/*.apk)"
