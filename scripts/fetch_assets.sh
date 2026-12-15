#!/usr/bin/env bash
# 准备 baseset：OpenGFX / OpenSFX + OpenTTD 自带字体和 openttd.grf
source "$(dirname "$0")/env.sh"

A="$ROOT/app/assets/baseset"
TMP="$EXT/build/assets-tmp"
mkdir -p "$A" "$TMP"

dl_and_unpack() { # dl_and_unpack <url> <name> <tar-name>
  local url="$1" name="$2" tarball="$3"
  [ -d "$A/$name" ] && return
  log "下载 $name"
  curl -sSL -o "$TMP/$name.zip" "$url"
  unzip -q -o "$TMP/$name.zip" -d "$TMP"
  tar xf "$TMP/$tarball" -C "$A"
}

dl_and_unpack "https://cdn.openttd.org/opengfx-releases/7.1/opengfx-7.1-all.zip" opengfx-7.1 opengfx-7.1.tar
dl_and_unpack "https://cdn.openttd.org/opensfx-releases/1.0.3/opensfx-1.0.3-all.zip" opensfx-1.0.3 opensfx-1.0.3.tar

log "复制 OpenTTD 自带 baseset 文件"
B="$SRC/openttd/media/baseset"
cp -u "$B/openttd.grf" "$A/"
cp -u "$B"/OpenTTD-*.ttf "$A/"
# no_music.obm / no_sound.obs 在源码里是带 @description_...@ 占位符的模板，
# 必须用构建期由 settingsgen 替换过的版本，否则元数据缺少 description 会被判为无效。
GEN="$BUILD/openttd/baseset"
cp -u "$GEN"/no_music.obm "$GEN"/no_sound.obs "$GEN"/opntitle.dat "$A/"

# TimGM6mb SoundFont（GPL v2），供 Android 内置的 TinySoundFont MIDI 合成器播放 OpenMSX 音乐
S="$ROOT/app/assets/soundfont"
mkdir -p "$S"
if [ ! -f "$S/TimGM6mb.sf2" ]; then
  log "下载 TimGM6mb SoundFont"
  DEB="$TMP/timgm6mb-soundfont_1.3-5_all.deb"
  curl -sSL -o "$DEB" "https://deb.debian.org/debian/pool/main/t/timgm6mb-soundfont/timgm6mb-soundfont_1.3-5_all.deb"
  echo "034abdfb296d9353433513dad5dbdcab46425ee6008fc02fe7039b46e75edc54  $DEB" | sha256sum -c -
  (cd "$TMP" && ar x timgm6mb-soundfont_1.3-5_all.deb data.tar.xz && tar xf data.tar.xz ./usr/share/sounds/sf2/TimGM6mb.sf2)
  cp "$TMP/usr/share/sounds/sf2/TimGM6mb.sf2" "$S/TimGM6mb.sf2"
fi

# 16.0 的界面文本是运行时加载的 .lng，必须一起打包
L="$ROOT/app/assets/lang"
mkdir -p "$L"
if ls "$BUILD/openttd/lang"/*.lng >/dev/null 2>&1; then
  cp -u "$BUILD/openttd/lang"/*.lng "$L/"
else
  echo "警告：$BUILD/openttd/lang 下没有 .lng，请先运行 build_openttd.sh"
fi

du -sh "$A" "$L"
ls "$A" | head
