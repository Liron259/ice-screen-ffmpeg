#!/usr/bin/env bash
# Builds libffmpegJNI.so (FFmpeg's audio decoders and Media3's bridge to them) for every processor type, from the original sources.
# FFmpeg is built without its GPL and nonfree parts, so it is under the LGPL 2.1 or later: the build stops if FFmpeg says otherwise.
#
#   bash modules/android-ffmpeg-audio/native/build.sh <work folder> [<ffmpeg source folder>]
#
# Runs on Windows (Git Bash) and Linux/macOS; needs git and the Android NDK (its own make and compilers are used). The work folder is for
# the source and the objects, about 500 MB: any folder outside the project whose path has no spaces.
# To use a changed FFmpeg: give its source folder, then build the app again.
set -euo pipefail

FFMPEG_COMMIT=573f2b81ebd97da81def2ba762e81b0328547004   # release/6.0 (6.0.2 and later fixes), the line Media3 1.8.0 asks for
NDK_VERSION=27.1.12297006
API=24
DECODERS=(flac alac pcm_mulaw pcm_alaw mp3 aac ac3 eac3 dca mlp truehd)

HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="$HERE/../android/src/main/jniLibs"
WORK="${1:?give a work folder}"; mkdir -p "$WORK"; WORK="$(cd "$WORK" && pwd)"
SDK="${ANDROID_HOME:?ANDROID_HOME is not set}"
EXE=""
case "$(uname -s)" in
  MINGW*|MSYS*) HOST=windows-x86_64; EXE=.exe; SDK="$(cygpath -m "$SDK")"; WORK="$(cygpath -m "$WORK")" ;;
  Darwin) HOST=darwin-x86_64 ;;
  *) HOST=linux-x86_64 ;;
esac
NDK="$SDK/ndk/$NDK_VERSION"
BIN="$NDK/toolchains/llvm/prebuilt/$HOST/bin"
MAKE="$NDK/prebuilt/$HOST/bin/make$EXE"
[ -e "$BIN/clang$EXE" ] || { echo "NDK $NDK_VERSION not found in $SDK/ndk"; exit 1; }

SRC="${2:-$WORK/ffmpeg}"
if [ -z "${2:-}" ] && [ "$(git -C "$SRC" rev-parse HEAD 2>/dev/null || true)" != "$FFMPEG_COMMIT" ]; then
  git -c core.autocrlf=false init -q "$SRC"
  git -C "$SRC" config core.autocrlf false
  git -C "$SRC" fetch -q --depth 1 https://github.com/FFmpeg/FFmpeg.git "$FFMPEG_COMMIT"
  git -C "$SRC" checkout -q FETCH_HEAD
fi
[ -n "$EXE" ] && SRC="$(cygpath -m "$SRC")"

# (the compiler options are split at spaces, and the project folder may have one: the bridge is compiled from the work folder)
case "$WORK$SRC$BIN" in *" "*) echo "The work, source and NDK folders must have no space in their path"; exit 1 ;; esac
mkdir -p "$WORK/bridge"; cp "$HERE/ffmpeg_jni.cc" "$WORK/bridge/"

build() { # <android name> <clang target> <ffmpeg arch> <cpu> [more configure options]
  local abi=$1 target=$2 arch=$3 cpu=$4; shift 4
  local dir="$WORK/build-$abi" cc="$BIN/clang$EXE --target=$target$API"
  # (no folder of this computer in the library)
  local maps="-ffile-prefix-map=$SRC=ffmpeg -ffile-prefix-map=$dir=build"
  rm -rf "$dir"; mkdir -p "$dir/tmp" "$OUT/$abi"; cd "$dir"
  export TMPDIR="$dir/tmp"
  local options=()
  for d in "${DECODERS[@]}"; do options+=("--enable-decoder=$d"); done
  # Media3's own options (its build_ffmpeg.sh), without --enable-gpl, --enable-version3 or --enable-nonfree
  "$SRC/configure" --target-os=android --enable-cross-compile --arch="$arch" --cpu="$cpu" \
    --cc="$cc" --cxx="$BIN/clang++$EXE --target=$target$API" --ld="$cc" --as="$cc" --host-cc="$BIN/clang$EXE" \
    --nm="$BIN/llvm-nm$EXE" --ar="$BIN/llvm-ar$EXE" --ranlib="$BIN/llvm-ranlib$EXE" --strip="$BIN/llvm-strip$EXE" --pkg-config=false \
    --enable-static --disable-shared --enable-pic --disable-doc --disable-programs --disable-everything --disable-autodetect \
    --disable-avdevice --disable-avformat --disable-swscale --disable-postproc --disable-avfilter --disable-symver --enable-swresample \
    --disable-v4l2-m2m --disable-vulkan --extra-cflags="$maps -ffunction-sections -fdata-sections" "${options[@]}" "$@" > configure.txt 2>&1 || { echo "$abi: configure failed"; tail -12 ffbuild/config.log; exit 1; }
  grep -q '^License: LGPL version 2.1 or later' configure.txt || { echo "$abi: not an LGPL 2.1 build:"; grep '^License' configure.txt; exit 1; }
  # (on Windows configure writes the source folder the Unix way, which the NDK's make cannot read)
  sed -i.bak "s#^include .*#include $SRC/Makefile#" Makefile; sed -i.bak "s#^SRC_PATH=.*#SRC_PATH=$SRC#" ffbuild/config.mak
  for d in "${DECODERS[@]}"; do
    grep -q "^#define CONFIG_$(echo "$d" | tr a-z A-Z)_DECODER 1" config_components.h || { echo "$abi: decoder $d is missing"; exit 1; }
  done
  "$MAKE" -j4 libavutil/libavutil.a libswresample/libswresample.a libavcodec/libavcodec.a > make.txt 2>&1 || { tail -30 make.txt; exit 1; }
  # 16 KB pages: Google Play asks for them. FFmpeg's own names stay inside the library.
  "$BIN/clang++$EXE" --target=$target$API -std=c++11 -O2 -fPIC $maps -shared -static-libstdc++ -I"$SRC" -I"$dir" "$WORK/bridge/ffmpeg_jni.cc" \
    -Llibswresample -Llibavcodec -Llibavutil -lswresample -lavcodec -lavutil -landroid -llog -lm \
    -Wl,-Bsymbolic -Wl,--exclude-libs,ALL -Wl,--gc-sections -Wl,--no-undefined -Wl,-z,max-page-size=16384 -Wl,-soname,libffmpegJNI.so \
    -o libffmpegJNI.so
  "$BIN/llvm-strip$EXE" --strip-unneeded libffmpegJNI.so
  cp libffmpegJNI.so "$OUT/$abi/"
  echo "$abi: $(wc -c < libffmpegJNI.so) bytes, $(grep '^License' configure.txt)"
}

# All four at once, each with its own folder.
pids=()
build armeabi-v7a armv7a-linux-androideabi arm armv7-a --extra-ldflags=-Wl,--fix-cortex-a8 & pids+=($!)
build arm64-v8a aarch64-linux-android aarch64 armv8-a & pids+=($!)
build x86 i686-linux-android x86 i686 --disable-asm & pids+=($!)
build x86_64 x86_64-linux-android x86_64 x86-64 --disable-asm & pids+=($!)
failed=0; for p in "${pids[@]}"; do wait "$p" || failed=1; done
[ $failed = 0 ] || echo "The build failed"
exit $failed
