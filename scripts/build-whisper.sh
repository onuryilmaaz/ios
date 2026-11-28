#!/bin/bash
# whisper.cpp'yi sabit commit'ten iOS (cihaz + simülatör) için statik XCFramework olarak derler (Metal açık, CoreML kapalı).
# Çıktı: ios/Vendor/whisper/whisper.xcframework (project.yml buna bağlanır).
#   sh scripts/build-whisper.sh                      # GitHub'dan sabit commit'i çeker
#   WHISPER_SRC=/yol/whisper.cpp sh scripts/build-whisper.sh   # yerel kopya (commit denetlenir)
# Kaynağın derleme betiği (build-xcframework.sh) yalnız iOS dilimlerine indirgenmiştir; ayarlar onunla aynıdır.
set -euo pipefail

COMMIT=79b11911d9d38c4be2fc7dc8b4efeff3324c090f
IOS_MIN=16.4
HERE="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$HERE/Vendor/whisper"
WORK="${WHISPER_WORK:-$(mktemp -d)}"
mkdir -p "$WORK"

if [ -n "${WHISPER_SRC:-}" ]; then
  SRC="$WORK/src"
  rm -rf "$SRC"
  mkdir -p "$SRC"
  # Yerel kopyayı değiştirmemek için derleme çıktıları olmadan kopyala.
  rsync -a --exclude '/build*' --exclude '.git' "$WHISPER_SRC/" "$SRC/"
  if [ -d "$WHISPER_SRC/.git" ] && [ "$(git -C "$WHISPER_SRC" rev-parse HEAD)" != "$COMMIT" ]; then
    echo "WHISPER_SRC commit'i $COMMIT degil"; exit 1
  fi
else
  SRC="$WORK/src"
  if [ ! -d "$SRC/.git" ]; then git clone https://github.com/ggml-org/whisper.cpp "$SRC"; fi
  git -C "$SRC" checkout "$COMMIT"
fi
cd "$SRC"

COMMON_FLAGS="-Wno-macro-redefined -Wno-shorten-64-to-32 -Wno-unused-command-line-argument -g"
COMMON_ARGS=(
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_REQUIRED=NO -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGN_IDENTITY=""
  -DCMAKE_XCODE_ATTRIBUTE_CODE_SIGNING_ALLOWED=NO -DCMAKE_XCODE_ATTRIBUTE_DEVELOPMENT_TEAM=ggml
  -DBUILD_SHARED_LIBS=OFF -DWHISPER_BUILD_EXAMPLES=OFF -DWHISPER_BUILD_TESTS=OFF -DWHISPER_BUILD_SERVER=OFF
  -DGGML_METAL=ON -DGGML_METAL_EMBED_LIBRARY=ON -DGGML_METAL_USE_BF16=ON -DGGML_BLAS_DEFAULT=ON
  -DGGML_NATIVE=OFF -DGGML_OPENMP=OFF -DWHISPER_COREML=OFF
  -DCMAKE_OSX_DEPLOYMENT_TARGET=$IOS_MIN -DCMAKE_SYSTEM_NAME=iOS
  -DCMAKE_C_FLAGS="$COMMON_FLAGS" -DCMAKE_CXX_FLAGS="$COMMON_FLAGS"
)

build_slice() { # ad sysroot arşivler release-dizini
  local name=$1 sysroot=$2 archs=$3 rel=$4
  cmake -B "build-$name" -G Xcode "${COMMON_ARGS[@]}" -DCMAKE_OSX_SYSROOT=$sysroot -DCMAKE_OSX_ARCHITECTURES="$archs" \
    -DCMAKE_XCODE_ATTRIBUTE_SUPPORTED_PLATFORMS=$sysroot -S .
  cmake --build "build-$name" --config Release -- -quiet
  local fw="build-$name/framework/whisper.framework"
  mkdir -p "$fw/Headers" "$fw/Modules"
  cp include/whisper.h ggml/include/ggml.h ggml/include/ggml-alloc.h ggml/include/ggml-backend.h ggml/include/ggml-metal.h \
     ggml/include/ggml-cpu.h ggml/include/ggml-blas.h ggml/include/gguf.h "$fw/Headers/"
  [ -f include/parakeet.h ] && cp include/parakeet.h "$fw/Headers/"
  cat > "$fw/Modules/module.modulemap" <<MAP
framework module whisper {
    header "whisper.h"
    header "ggml.h"
    header "ggml-alloc.h"
    header "ggml-backend.h"
    header "ggml-metal.h"
    header "ggml-cpu.h"
    header "ggml-blas.h"
    header "gguf.h"

    link "c++"
    link framework "Accelerate"
    link framework "Metal"
    link framework "Foundation"

    export *
}
MAP
  local plat=iPhoneOS; [ "$sysroot" = iphonesimulator ] && plat=iPhoneSimulator
  cat > "$fw/Info.plist" <<PL
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PLIST-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleDevelopmentRegion</key><string>en</string><key>CFBundleExecutable</key><string>whisper</string>
<key>CFBundleIdentifier</key><string>org.ggml.whisper</string><key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleName</key><string>whisper</string><key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>1.0</string><key>CFBundleVersion</key><string>1</string>
<key>MinimumOSVersion</key><string>$IOS_MIN</string>
<key>CFBundleSupportedPlatforms</key><array><string>$plat</string></array>
</dict></plist>
PL
  # Statik çerçeve: tüm arşivleri tek arşivde birleştir (uygulama ikilisine bağlanır, gömme/imza gerekmez).
  local lib=whisper
  libtool -static -o "$fw/$lib" \
    "build-$name/src/$rel/libwhisper.a" \
    "build-$name/ggml/src/$rel/libggml.a" "build-$name/ggml/src/$rel/libggml-base.a" "build-$name/ggml/src/$rel/libggml-cpu.a" \
    "build-$name/ggml/src/ggml-metal/$rel/libggml-metal.a" "build-$name/ggml/src/ggml-blas/$rel/libggml-blas.a" 2>/dev/null
}

rm -rf build-ios-sim build-ios-device build-apple
build_slice ios-sim iphonesimulator "arm64;x86_64" Release-iphonesimulator
build_slice ios-device iphoneos "arm64" Release-iphoneos

xcodebuild -create-xcframework \
  -framework "$PWD/build-ios-sim/framework/whisper.framework" \
  -framework "$PWD/build-ios-device/framework/whisper.framework" \
  -output "$PWD/build-apple/whisper.xcframework"

rm -rf "$OUT"
mkdir -p "$OUT"
cp -R build-apple/whisper.xcframework "$OUT/"
echo "$COMMIT" > "$OUT/COMMIT"
echo "Tamam: $OUT/whisper.xcframework"
