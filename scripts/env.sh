#!/usr/bin/env bash
# 公共环境变量：所有构建脚本 source 这个文件
set -euo pipefail

# 兼容 bash / zsh：确定脚本所在目录
if [ -n "${BASH_VERSION:-}" ]; then
  _self="${BASH_SOURCE[0]}"
elif [ -n "${ZSH_VERSION:-}" ]; then
  eval '_self="${(%):-%x}"'
else
  _self="$0"
fi
export ROOT="$(cd "$(dirname "$_self")/.." && pwd)"
export EXT="$ROOT/external"
export SRC="$EXT/src"
export ABI="${ABI:-arm64-v8a}"
export API="${API:-24}"
export PREFIX="$EXT/prefix/$ABI"
export BUILD="$EXT/build/$ABI"
export NDK="${NDK:-$EXT/sdk/android-ndk-r28c}"
export TOOLCHAIN="$NDK/build/cmake/android.toolchain.cmake"
export JOBS="${JOBS:-$(nproc)}"

export CMAKE_ARGS=(
  -G Ninja
  -DCMAKE_TOOLCHAIN_FILE="$TOOLCHAIN"
  -DANDROID_ABI="$ABI"
  -DANDROID_PLATFORM="android-$API"
  -DANDROID_STL=c++_shared
  -DCMAKE_BUILD_TYPE=Release
  -DCMAKE_INSTALL_PREFIX="$PREFIX"
  -DCMAKE_PREFIX_PATH="$PREFIX"
  -DCMAKE_FIND_USE_CMAKE_SYSTEM_PATH=OFF
  -DCMAKE_FIND_ROOT_PATH="$NDK/toolchains/llvm/prebuilt/linux-x86_64/sysroot;$PREFIX"
  -DBUILD_SHARED_LIBS=OFF
)

log() { printf "\n\033[1;36m>>> %s\033[0m\n" "$*"; }

fetch() { # fetch <url> <file>
  mkdir -p "$SRC"; cd "$SRC"
  [ -f "$2" ] || curl -sSL -o "$2" "$1"
}

unpack() { # unpack <archive> <dirname>
  cd "$SRC"
  [ -d "$2" ] || { mkdir -p "$2"; tar xf "$1" -C "$2" --strip-components=1; }
}
