#!/usr/bin/env bash
# 交叉编译 OpenTTD 为 Android 共享库 libmain.so
source "$(dirname "$0")/env.sh"

PATCH_DIR="$ROOT/patches"

# 1) 按顺序打补丁（幂等）：每个补丁独立，方便后续版本升级时分块迁移
PATCHES=("$PATCH_DIR"/*.patch)
LAST_PATCH="${PATCHES[${#PATCHES[@]}-1]}"
if git -C "$SRC/openttd" apply --reverse --check "$LAST_PATCH" >/dev/null 2>&1; then
  log "补丁已应用"
else
  for patch in "${PATCHES[@]}"; do
    if git -C "$SRC/openttd" apply --check "$patch" >/dev/null 2>&1; then
      log "应用补丁 $(basename "$patch")"
      git -C "$SRC/openttd" apply "$patch"
    else
      echo "补丁无法应用，可能源码版本不匹配：$patch"
      exit 1
    fi
  done
fi

# 2) 配置
export PKG_CONFIG_LIBDIR="$PREFIX/lib/pkgconfig"
export PKG_CONFIG_PATH="$PREFIX/lib/pkgconfig"

log "配置 OpenTTD"
cmake -S "$SRC/openttd" -B "$BUILD/openttd" "${CMAKE_ARGS[@]}" \
  -DOPTION_USE_ASSERTS=OFF \
  -DBUILD_TESTING=OFF \
  -DSDL2_DIR="$PREFIX/lib/cmake/SDL2" \
  -DBINARY_NAME=main \
  -DHOST_BINARY_DIR="$EXT/build/host" >/dev/null

# 3) 只构建主库，跳过交叉编译无法运行的测试程序
log "编译 OpenTTD"
cmake --build "$BUILD/openttd" --target openttd -j"$JOBS" 2>&1 | tail -5

ls -lh "$BUILD/openttd/libmain.so"
