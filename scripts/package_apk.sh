#!/usr/bin/env bash
# 把编译产物打包成可安装的 APK（不依赖 Gradle）
source "$(dirname "$0")/env.sh"

SDK="$EXT/sdk"
BT="$SDK/build-tools/35.0.0"
ANDROID_JAR="$SDK/platforms/android-35/android.jar"
APP="$ROOT/app"
OUT="$ROOT/build/apk"
LIBDIR="$BUILD/openttd"
STRIP="$NDK/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip"
CXX_SHARED="$NDK/toolchains/llvm/prebuilt/linux-x86_64/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so"

[ -f "$LIBDIR/libmain.so" ] || { echo "缺少 libmain.so，请先运行 build_openttd.sh"; exit 1; }
[ -d "$APP/assets/baseset" ] || { echo "缺少 app/assets/baseset 资源"; exit 1; }

rm -rf "$OUT"; mkdir -p "$OUT/compiled" "$OUT/gen" "$OUT/classes" "$OUT/dex" "$OUT/lib/arm64-v8a"

log "strip 原生库"
"$STRIP" --strip-unneeded "$LIBDIR/libmain.so" -o "$OUT/lib/arm64-v8a/libmain.so"
"$STRIP" --strip-unneeded "$PREFIX/lib/libSDL2.so" -o "$OUT/lib/arm64-v8a/libSDL2.so"
cp "$CXX_SHARED" "$OUT/lib/arm64-v8a/libc++_shared.so"

log "编译资源"
"$BT/aapt2" compile --dir "$APP/res" -o "$OUT/compiled/res.zip"
"$BT/aapt2" link -o "$OUT/base.apk" \
    -I "$ANDROID_JAR" \
    --manifest "$APP/AndroidManifest.xml" \
    --java "$OUT/gen" \
    --min-sdk-version 24 --target-sdk-version 35 \
    --version-code 1600 --version-name 16.0 \
    "$OUT/compiled/res.zip"

log "编译 Java"
find "$APP/java" "$OUT/gen" -name '*.java' > "$OUT/sources.txt"
javac -nowarn -source 8 -target 8 -classpath "$ANDROID_JAR" \
    -d "$OUT/classes" @"$OUT/sources.txt" 2>&1 | grep -v "^注:" || true

log "生成 dex"
find "$OUT/classes" -name '*.class' > "$OUT/classes.txt"
"$BT/d8" --lib "$ANDROID_JAR" --min-api 24 --output "$OUT/dex" @"$OUT/classes.txt"

log "组装 APK"
cp -r "$APP/assets" "$OUT/assets"
cd "$OUT"
cp base.apk unsigned.apk
zip -q -j unsigned.apk dex/classes.dex
zip -q -r unsigned.apk assets
zip -q -0 -r unsigned.apk lib

log "对齐与签名"
"$BT/zipalign" -f -p 4 unsigned.apk aligned.apk

KS="$ROOT/build/debug.keystore"
if [ ! -f "$KS" ]; then
    keytool -genkeypair -keystore "$KS" -storepass android -keypass android \
        -alias androiddebugkey -dname "CN=Android Debug,O=Android,C=US" \
        -keyalg RSA -keysize 2048 -validity 10000 >/dev/null 2>&1
fi

mkdir -p "$ROOT/dist"
"$BT/apksigner" sign --ks "$KS" --ks-pass pass:android --key-pass pass:android \
    --out "$ROOT/dist/OpenTTD-16.0-arm64-v8a.apk" aligned.apk

"$BT/apksigner" verify --print-certs "$ROOT/dist/OpenTTD-16.0-arm64-v8a.apk" | head -5
ls -lh "$ROOT/dist/OpenTTD-16.0-arm64-v8a.apk"
