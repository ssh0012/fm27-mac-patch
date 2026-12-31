#!/bin/bash
# fm27patch.sh: build, install, switch and remove the FM27 Mac patch. Never touches the game's own files or Steam's settings.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DEST="$HOME/Library/fm27_fsfix"          # fixed: the render module reads its settings from here
BUILD="$ROOT/build"
OPTION="$DEST/FM27Fix.app %command%"
APP="$HOME/Applications/FM27 Optimizer.app"   # the settings app; Finder shows it as "FM27 최적화" on a Korean Mac
OLD_APPS=("$HOME/Applications/FM27 Settings.app" "$HOME/Applications/FM27 설정.app")   # its earlier names
TESTED_GAME="27.2.1.2536568"; TESTED_OS="27.3.1"
MIN_OS="13.0"                             # same as the game's LSMinimumSystemVersion

say()  { printf '%s\n' "$*"; }
die()  { printf '오류: %s\n' "$*" >&2; exit 1; }
running()   { pgrep -f '/fm\.app/Contents/MacOS/Football Manager 27' >/dev/null 2>&1; }
next_start() { if running; then say "게임이 켜져 있습니다. 다음에 실행할 때부터 적용됩니다."; fi; }
installed() { [[ -f "$DEST/FM27Fix.app/Contents/MacOS/FM27Fix" ]]; }
knows_off() { grep -q 'HERE/OFF"' "$DEST/FM27Fix.app/Contents/MacOS/FM27Fix" 2>/dev/null; }
option_set() { grep -qs 'fm27_fsfix/FM27Fix\.app' "$HOME/Library/Application Support/Steam/userdata/"*/config/localconfig.vdf; }
GAME="$HOME/Library/Application Support/Steam/steamapps/common/Football Manager 27/fm.app"
game_version() {
    local p="$GAME/Contents/Info.plist"
    [[ -f "$p" ]] && /usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$p" 2>/dev/null || echo "찾지 못함 (기본 Steam 폴더가 아님)"
}

cmd_build() {
    [[ "$(uname -m)" == "arm64" ]] || die "Apple Silicon 맥 전용입니다."
    xcrun --find clang >/dev/null 2>&1 || die "clang이 없습니다. 'xcode-select --install'로 Command Line Tools를 설치하세요."
    mkdir -p "$BUILD"
    local common=(-arch arm64 "-mmacosx-version-min=$MIN_OS" -dynamiclib -fobjc-arc)
    xcrun clang "${common[@]}" -framework Cocoa -framework QuartzCore \
        -install_name @rpath/fm27_fsfix.dylib "$ROOT/src/fsfix/fm27_fsfix.m" -o "$BUILD/fm27_fsfix.dylib"
    xcrun clang "${common[@]}" -O2 -Wno-everything -framework Cocoa -framework Metal -framework MetalFX -framework QuartzCore \
        -install_name @rpath/fm27_render.dylib "$ROOT/src/render/fm27_render.m" -o "$BUILD/fm27_render.dylib"
    rm -rf "$BUILD/FM27Fix.app"; mkdir -p "$BUILD/FM27Fix.app/Contents/MacOS" "$BUILD/FM27Fix.app/Contents/Resources"
    cp "$ROOT/src/launcher/Info.plist" "$BUILD/FM27Fix.app/Contents/Info.plist"
    cp "$ROOT/src/launcher/FM27Fix" "$BUILD/FM27Fix.app/Contents/MacOS/FM27Fix"
    cp -R "$ROOT/src/launcher/en.lproj" "$BUILD/FM27Fix.app/Contents/Resources/"
    chmod 755 "$BUILD/FM27Fix.app/Contents/MacOS/FM27Fix"
    codesign -f -s - "$BUILD/FM27Fix.app" 2>/dev/null || die "FM27Fix.app 서명에 실패했습니다."
    build_app
    say "빌드 완료: $BUILD"
}

build_app() {
    local a="$BUILD/FM27 Optimizer.app"
    rm -rf "$a" "$BUILD/FM27 Settings.app" "$BUILD/FM27 설정.app"; mkdir -p "$a/Contents/MacOS" "$a/Contents/Resources"
    xcrun swiftc -parse-as-library -O -target "arm64-apple-macos$MIN_OS" \
        "$ROOT/src/app/App.swift" "$ROOT/src/app/Pages.swift" "$ROOT/src/app/Patch.swift" "$ROOT/src/app/Install.swift" "$ROOT/src/app/Language.swift" -o "$a/Contents/MacOS/FM27Optimizer"
    cp "$ROOT/src/app/Info.plist" "$a/Contents/Info.plist"
    cp "$ROOT/src/app/AppIcon.icns" "$a/Contents/Resources/AppIcon.icns"
    cp -R "$ROOT/src/app/en.lproj" "$ROOT/src/app/ko.lproj" "$a/Contents/Resources/"
    # the finished parts, so that the app can install them by itself
    mkdir -p "$a/Contents/Resources/patch"
    cp "$BUILD/fm27_fsfix.dylib" "$BUILD/fm27_render.dylib" "$ROOT/config/render.cfg" "$a/Contents/Resources/patch/"
    cp -R "$BUILD/FM27Fix.app" "$a/Contents/Resources/patch/FM27Fix.app"
    plutil -insert FM27TestedGame -string "$TESTED_GAME" "$a/Contents/Info.plist"
    codesign -f -s - "$a" 2>/dev/null || die "설정 앱 서명에 실패했습니다."
}

# The app ready to use, for people without the developer tools: this zip is what a GitHub release offers.
cmd_package() {
    cmd_build
    local z="$BUILD/FM27-Optimizer.zip"
    codesign --verify --deep --strict "$BUILD/FM27 Optimizer.app" || die "앱의 서명이 올바르지 않습니다."
    rm -f "$z"; ditto -c -k --norsrc --noextattr --keepParent "$BUILD/FM27 Optimizer.app" "$z"
    rm -rf "$BUILD/FM27 Optimizer.app"   # or Spotlight would find the app twice
    say "배포용 파일: $z"
}

# An older render.cfg keeps its values and only gets the settings it does not know yet.
add_new_settings() {
    local cfg="$DEST/render/render.cfg" line key
    [[ -z "$(tail -c1 "$cfg")" ]] || echo >> "$cfg"
    while IFS= read -r line; do
        [[ "$line" =~ ^([a-z]+)= ]] || continue; key="${BASH_REMATCH[1]}"
        if ! grep -qE "^[[:space:]]*$key[[:space:]]*=" "$cfg"; then printf '%s\n' "$line" >> "$cfg"; say "render.cfg에 새 설정 추가: $key"; fi
    done < "$ROOT/config/render.cfg"
}

# The game's icon is not ours to give away, so it comes from the game on this Mac. Without it the launcher works all the same.
add_icon() {
    local a="$DEST/FM27Fix.app" i="$GAME/Contents/Resources/PlayerIcon.icns"
    if [[ -f "$i" ]]; then mkdir -p "$a/Contents/Resources"; cat "$i" > "$a/Contents/Resources/PlayerIcon.icns"; codesign -f -s - "$a" 2>/dev/null || true; fi
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$a" || true   # or macOS keeps showing the old name and icon
}

cmd_install() {
    cmd_build
    local b="$DEST/backup_patch_$(date +%Y%m%d-%H%M%S)" f
    mkdir -p "$DEST/render"
    for f in fm27_fsfix.dylib FM27Fix.app render/fm27_render.dylib; do
        if [[ -e "$DEST/$f" ]]; then mkdir -p "$b/$(dirname "$f")"; mv "$DEST/$f" "$b/$f"; fi
    done
    # mv keeps the old files intact for a game that is still running.
    cp "$BUILD/fm27_fsfix.dylib" "$DEST/fm27_fsfix.dylib"
    cp "$BUILD/fm27_render.dylib" "$DEST/render/fm27_render.dylib"; rm -f "$DEST/render/unclean_exits"   # crashes of the old module do not count against the new one
    cp -R "$BUILD/FM27Fix.app" "$DEST/FM27Fix.app"; add_icon
    if [[ ! -e "$DEST/render/render.cfg" ]]; then cp "$ROOT/config/render.cfg" "$DEST/render/render.cfg"; else say "기존 render.cfg의 값은 그대로 둡니다."; add_new_settings; fi
    mkdir -p "$HOME/Applications"; rm -rf "$APP" "${OLD_APPS[@]}"; mv "$BUILD/FM27 Optimizer.app" "$APP" # moved, or Spotlight would find the app twice
    if [[ -d "$b" ]]; then say "이전 파일 백업: $b"; fi
    say "설치 완료: $DEST"; say "설정 앱:   $APP"; next_start; say ""
    cmd_status
    if ! option_set; then
        say ""; say "Steam > Football Manager 27 > 속성 > 일반 > 시작 옵션에 아래 한 줄을 넣으세요:"; say ""; say "$OPTION"
    fi
}

cmd_on() {
    installed || die "설치되어 있지 않습니다. 먼저 ./fm27patch.sh install 을 실행하세요."
    rm -f "$DEST/OFF" "$DEST/OFF.fullscreen" "$DEST/render/OFF"
    say "켰습니다: 전체 화면 보정 + 3D 경기 최적화"; next_start
}

cmd_off() {
    installed || die "설치되어 있지 않습니다."
    case "${1:-all}" in
        all) knows_off || die "설치된 실행기가 예전 버전이라 전체 끄기를 모릅니다. ./fm27patch.sh install 을 먼저 실행하세요."
             touch "$DEST/OFF"; say "껐습니다: 다음 실행부터 원본 게임 그대로 시작합니다." ;;
        3d)  mkdir -p "$DEST/render"; touch "$DEST/render/OFF"; say "3D 경기 최적화만 껐습니다. 전체 화면 보정은 그대로입니다." ;;
        fullscreen) grep -q 'OFF.fullscreen' "$DEST/FM27Fix.app/Contents/MacOS/FM27Fix" || die "설치된 실행기가 예전 버전입니다. ./fm27patch.sh install 을 먼저 실행하세요."
             touch "$DEST/OFF.fullscreen"; say "전체 화면 보정만 껐습니다. 3D 경기 최적화는 그대로입니다." ;;
        *)   die "off 뒤에는 아무것도 쓰지 않거나 3d 또는 fullscreen을 쓰세요." ;;
    esac
    next_start
}

cmd_status() {
    local g; g="$(game_version)"
    if ! installed; then say "패치:           설치 안 됨"
    elif [[ -e "$DEST/OFF" ]]; then say "패치:           꺼짐 (원본 게임으로 시작)"
    else
        say "전체 화면 보정: $(if [[ ! -f "$DEST/fm27_fsfix.dylib" ]]; then echo '파일 없음'; elif [[ -e "$DEST/OFF.fullscreen" ]]; then echo 꺼짐; else echo 켜짐; fi)"
        say "3D 경기 최적화: $(if [[ ! -f "$DEST/render/fm27_render.dylib" ]]; then echo '파일 없음'; elif [[ -e "$DEST/render/OFF" ]]; then echo 꺼짐; else echo 켜짐; fi)"
    fi
    say "Steam 시작 옵션: $(option_set && echo '설정됨' || echo '설정 안 됨')"
    say "게임 버전:      $g$([[ "$g" == "$TESTED_GAME" ]] || echo "  (시험한 버전: $TESTED_GAME)")"
    say "macOS:          $(sw_vers -productVersion)$([[ "$(sw_vers -productVersion)" == "$TESTED_OS" ]] || echo "  (시험한 버전: $TESTED_OS)")"
    if [[ -s "$DEST/render/render.log" ]]; then
        say "마지막 실행 기록 (render.log):"
        grep -aE 'loaded \(|managed side|match camera found|did not answer|GPU error|REFUSED|giving up|abnormally|missing' "$DEST/render/render.log" | tail -4 | cut -c1-150 | sed 's/^/  /' || true
    fi
}

cmd_uninstall() {
    if [[ "${1:-}" != "--yes" ]]; then
        say "Steam 시작 옵션에 FM27Fix.app이 남아 있으면 게임이 시작되지 않습니다. 옵션 칸을 먼저 비우세요."
        if option_set; then say "(Steam 설정 파일에는 아직 남아 있는 것으로 보입니다.)"; fi
        read -r -p "비웠나요? 패치를 제거합니다 [y/N] " a; [[ "$a" == [yY] ]] || { say "취소했습니다."; exit 1; }
    fi
    # Only files this patch creates. Backups and anything else in the folder stay.
    rm -rf "$DEST/FM27Fix.app"
    rm -rf "$APP" "${OLD_APPS[@]}"
    rm -f "$DEST/fm27_fsfix.dylib" "$DEST/fm27_fsfix.log" "$DEST/steam_wrapper.log" "$DEST/OFF" "$DEST/OFF.fullscreen"
    rm -f "$DEST/render/fm27_render.dylib" "$DEST/render/render.cfg" "$DEST/render/render.log" "$DEST/render/unclean_exits" "$DEST/render/OFF"
    rmdir "$DEST/render" "$DEST" 2>/dev/null || true
    say "제거했습니다."; if [[ -d "$DEST" ]]; then say "백업 등 남은 파일: $DEST"; fi
}

usage() { cat <<'U'
사용법: ./fm27patch.sh <명령>
  build            build/ 에 빌드만 한다
  package          내려받아 바로 쓰는 앱을 build/FM27-Optimizer.zip 으로 묶는다
  install          빌드해서 ~/Library/fm27_fsfix 에 설치하고, 설정 앱을 ~/Applications 에 넣는다 (기존 파일은 백업)
  on               모두 켠다
  off              모두 끈다 (원본 게임으로 시작)
  off 3d           3D 경기 최적화만 끈다
  off fullscreen   전체 화면 보정만 끈다
  status           현재 상태와 마지막 실행 기록을 보여 준다
  uninstall        제거한다
U
}

case "${1:-}" in
    build) cmd_build ;; install) cmd_install ;; package) cmd_package ;; on) cmd_on ;; off) cmd_off "${2:-}" ;;
    status) cmd_status ;; uninstall) cmd_uninstall "${2:-}" ;; *) usage; [[ -z "${1:-}" ]] || exit 1 ;;
esac
