#!/bin/bash
# Builds YouTubePlayer.{release,debug}.xcframework for Godot 4.3 and installs it in <project>/ios/plugins/.
# Requirements: macOS + Xcode command line tools + python3 (for scons). Takes about 2-4 minutes.
#   bash native/ios/YouTubePlayer/build_plugin.sh
set -euo pipefail

GODOT_TAG="${GODOT_TAG:-4.3-stable}"      # must match the Godot version that exports the project
HERE="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$HERE/../../.." && pwd)"
WORK="${WORK_DIR:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/ytplayer_build}"
OUT="$PROJECT_DIR/ios/plugins"

echo "== Godot $GODOT_TAG headers"
mkdir -p "$WORK"
if [ ! -d "$WORK/godot/.git" ]; then
  git clone --depth 1 --branch "$GODOT_TAG" https://github.com/godotengine/godot.git "$WORK/godot"
fi
cd "$WORK/godot"
python3 -m pip install --quiet scons 2>/dev/null || python3 -m pip install --quiet --break-system-packages scons
# Only generate the few headers the plugin needs (takes seconds, not a full engine build).
HEADERS="core/disabled_classes.gen.h core/version_generated.gen.h modules/modules_enabled.gen.h core/object/gdvirtual.gen.inc"
python3 -m SCons platform=ios target=template_release arch=arm64 $HEADERS \
  || python3 -m SCons platform=macos target=template_release arch=arm64 $HEADERS \
  || scons platform=ios target=template_release arch=arm64 $HEADERS

SDK="$(xcrun --sdk iphoneos --show-sdk-path)"
CLANGXX="$(xcrun --sdk iphoneos --find clang++)"
INCLUDES="-I$WORK/godot -I$WORK/godot/platform/ios -I$HERE"
BASE_DEFS="-DIOS_ENABLED -DUNIX_ENABLED -DNDEBUG -DTHREADS_ENABLED"   # same ABI-relevant defines Godot uses for iOS templates

build_variant() {
  local variant="$1" extra_defs="$2"
  local obj="$WORK/obj_$variant"
  rm -rf "$obj"; mkdir -p "$obj"
  local flags="-arch arm64 -isysroot $SDK -miphoneos-version-min=15.0 -O2 -fno-exceptions -fvisibility=hidden $BASE_DEFS $extra_defs $INCLUDES"
  echo "== compile ($variant)"
  "$CLANGXX" -c -std=c++17 $flags "$HERE/youtube_player.cpp" -o "$obj/youtube_player.o"
  "$CLANGXX" -c -std=c++17 -x objective-c++ -fobjc-arc $flags "$HERE/youtube_player_ios.mm" -o "$obj/youtube_player_ios.o"
  libtool -static -o "$obj/libYouTubePlayer.a" "$obj/youtube_player.o" "$obj/youtube_player_ios.o"
  rm -rf "$OUT/YouTubePlayer.$variant.xcframework"
  mkdir -p "$OUT"
  xcodebuild -create-xcframework -library "$obj/libYouTubePlayer.a" -output "$OUT/YouTubePlayer.$variant.xcframework"
}

build_variant release ""
build_variant debug "-DDEBUG_ENABLED"

echo "== done"
ls -la "$OUT"
