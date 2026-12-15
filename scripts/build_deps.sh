#!/usr/bin/env bash
# 交叉编译依赖库（zlib / libpng / freetype / harfbuzz / SDL2）
source "$(dirname "$0")/env.sh"

mkdir -p "$BUILD" "$PREFIX"

build() { # build <name> <src> <extra args...>
  local name="$1"; shift
  local src="$1"; shift
  if [ -f "$PREFIX/lib/lib$name.a" ] || [ -f "$PREFIX/lib/lib$name.so" ]; then
    log "$name 已存在，跳过"
    return
  fi
  log "编译 $name"
  cmake -S "$src" -B "$BUILD/$name" "${CMAKE_ARGS[@]}" "$@" >/dev/null
  cmake --build "$BUILD/$name" -j"$JOBS" >/dev/null
  cmake --install "$BUILD/$name" >/dev/null
}

build zlib "$SRC/zlib" -DZLIB_BUILD_EXAMPLES=OFF
build libpng16 "$SRC/libpng" -DPNG_SHARED=OFF -DPNG_STATIC=ON -DPNG_TESTS=OFF -DPNG_TOOLS=OFF -DPNG_EXECUTABLES=OFF
build freetype "$SRC/freetype" \
  -DFT_DISABLE_BZIP2=ON -DFT_DISABLE_BROTLI=ON -DFT_DISABLE_HARFBUZZ=ON \
  -DFT_DISABLE_PNG=ON -DFT_DISABLE_ZLIB=OFF
build harfbuzz "$SRC/harfbuzz" \
  -DHB_BUILD_UTILS=OFF -DHB_BUILD_TESTS=OFF -DHB_BUILD_SUBSET=OFF \
  -DHB_HAVE_FREETYPE=ON -DHB_HAVE_GLIB=OFF -DHB_HAVE_GOBJECT=OFF \
  -DHB_HAVE_ICU=OFF -DHB_HAVE_CAIRO=OFF -DHB_HAVE_CORETEXT=OFF \
  -DHB_HAVE_UNISCRIBE=OFF -DHB_HAVE_DIRECTWRITE=OFF
# liblzma：OpenTTD 读取 LZMA 压缩的 opntitle.dat / 存档需要
build lzma "$SRC/xz" \
  -DBUILD_SHARED_LIBS=OFF \
  -DXZ_TOOL_XZ=OFF -DXZ_TOOL_XZDEC=OFF -DXZ_TOOL_LZMADEC=OFF -DXZ_TOOL_LZMAINFO=OFF \
  -DXZ_DOC=OFF -DXZ_NLS=OFF -DBUILD_TESTING=OFF

# SDL2 是共享库，单独处理
if [ ! -f "$PREFIX/lib/libSDL2.so" ]; then
  log "编译 SDL2"
  cmake -S "$SRC/sdl2" -B "$BUILD/sdl2" "${CMAKE_ARGS[@]}" \
    -DSDL_SHARED=ON -DSDL_STATIC=OFF -DSDL_TEST=OFF >/dev/null
  cmake --build "$BUILD/sdl2" -j"$JOBS" >/dev/null
  cmake --install "$BUILD/sdl2" >/dev/null
fi

log "依赖完成："
find "$PREFIX/lib" -maxdepth 1 \( -name "*.a" -o -name "*.so" \) | sort
