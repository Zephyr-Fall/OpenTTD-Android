#!/usr/bin/env bash
# 本机（x86_64）编译 OpenTTD 的代码生成工具：settingsgen / strgen
# 交叉编译时它们必须在构建机上运行
source "$(dirname "$0")/env.sh"

if [ -f "$EXT/build/host/settingsgen.cmake" ]; then
  log "宿主工具已存在，跳过"
  exit 0
fi

log "编译宿主工具"
cmake -S "$SRC/openttd" -B "$EXT/build/host" -G Ninja \
  -DCMAKE_BUILD_TYPE=Release -DOPTION_TOOLS_ONLY=ON >/dev/null
cmake --build "$EXT/build/host" -j"$JOBS" >/dev/null
ls "$EXT/build/host"/*.cmake
