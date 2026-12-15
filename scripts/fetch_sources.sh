#!/usr/bin/env bash
# 下载 NDK / Android SDK / 依赖源码 / OpenTTD 源码
source "$(dirname "$0")/env.sh"

OTTD_REF="${OTTD_REF:-16.0-RC3}"
SDK="${SDK:-$EXT/sdk}"
SDLCMD="$SDK/cmdline-tools/latest/bin/sdkmanager"

mkdir -p "$EXT/sdk" "$SRC"

######################## Android NDK ########################
if [ ! -d "$NDK" ]; then
  log "下载 NDK r28c（约 700MB）"
  mkdir -p "$SDK"
  ( cd "$SDK" && curl -# -L -o ndk.zip "https://dl.google.com/android/repository/android-ndk-r28c-linux.zip" \
    && unzip -q ndk.zip && rm ndk.zip )
fi

######################## Android SDK ########################
if [ ! -x "$SDLCMD" ]; then
  log "下载 Android commandline-tools"
  mkdir -p "$SDK"
  ( cd "$SDK" && curl -# -L -o cmdline-tools.zip \
      "https://dl.google.com/android/repository/commandlinetools-linux-13114758_latest.zip" \
    && unzip -q cmdline-tools.zip && mkdir -p cmdline-tools/latest \
    && mv cmdline-tools/bin cmdline-tools/lib cmdline-tools/NOTICE.txt cmdline-tools/source.properties cmdline-tools/latest/ \
    && rm cmdline-tools.zip )
fi

if [ ! -f "$SDK/platforms/android-35/android.jar" ]; then
  log "安装 platform 35 / build-tools 35"
  yes | "$SDLCMD" --sdk_root="$SDK" --licenses >/dev/null 2>&1 || true
  "$SDLCMD" --sdk_root="$SDK" "platform-tools" "platforms;android-35" "build-tools;35.0.0" >/dev/null
fi

######################## 依赖源码 ########################
fetch "https://github.com/libsdl-org/SDL/archive/refs/tags/release-2.32.10.tar.gz" SDL2-2.32.10.tar.gz
unpack SDL2-2.32.10.tar.gz sdl2
fetch "https://github.com/madler/zlib/releases/download/v1.3.1/zlib-1.3.1.tar.gz" zlib-1.3.1.tar.gz
unpack zlib-1.3.1.tar.gz zlib
fetch "https://github.com/pnggroup/libpng/archive/refs/tags/v1.6.47.tar.gz" libpng-1.6.47.tar.gz
unpack libpng-1.6.47.tar.gz libpng
fetch "https://github.com/freetype/freetype/archive/refs/tags/VER-2-13-3.tar.gz" freetype-2.13.3.tar.gz
unpack freetype-2.13.3.tar.gz freetype
fetch "https://github.com/harfbuzz/harfbuzz/archive/refs/tags/10.1.0.tar.gz" harfbuzz-10.1.0.tar.gz
unpack harfbuzz-10.1.0.tar.gz harfbuzz
fetch "https://github.com/tukaani-project/xz/releases/download/v5.8.1/xz-5.8.1.tar.gz" xz-5.8.1.tar.gz
unpack xz-5.8.1.tar.gz xz

######################## OpenTTD ########################
if [ ! -d "$SRC/openttd" ]; then
  log "克隆 OpenTTD $OTTD_REF"
  git clone --depth 1 --branch "$OTTD_REF" https://github.com/OpenTTD/OpenTTD "$SRC/openttd"
fi

log "源码就绪"
