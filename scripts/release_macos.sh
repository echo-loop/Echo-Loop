#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# 加载公共构建号函数
source scripts/lib/build_number.sh

log() {
  echo "[macos-release] $*"
}

fail() {
  echo "[macos-release] ERROR: $*" >&2
  exit 1
}

# 提交公证并等待结果；失败时打印 Apple 的详细日志，便于定位被拒原因
notarize_file() {
  local target="$1"
  local log_file="$2"
  local exit_code=0
  set +e
  xcrun notarytool submit "$target" "${NOTARY_AUTH[@]}" --wait >"$log_file" 2>&1
  exit_code=$?
  set -e
  cat "$log_file"
  local submission_id
  submission_id="$(awk '/^  id: /{print $2; exit}' "$log_file")"
  if [[ $exit_code -ne 0 ]] || ! grep -q 'status: Accepted' "$log_file"; then
    if [[ -n "$submission_id" ]]; then
      xcrun notarytool log "$submission_id" "${NOTARY_AUTH[@]}" || true
    fi
    fail "Notarization failed for $(basename "$target") (submission: ${submission_id:-unknown})"
  fi
}

usage() {
  cat <<'EOF'
Usage: scripts/release_macos.sh [--build-name NAME] [--build-number NUMBER] [-h|--help]

Build a macOS DMG for distribution.

Options:
  --build-name      Override version name (default: from pubspec.yaml).
  --build-number    Override build number (default: from git tag or 0).
  -h, --help        Show this help.

Required environment variables:
  MACOS_SIGNING_IDENTITY  Developer ID Application identity, e.g. "Developer ID Application: <Name> (<TeamID>)" or its SHA-1
  MACOS_NOTARY_PROFILE    Keychain profile created by "xcrun notarytool store-credentials"
  MACOS_PROVISION_PROFILE Developer ID provisioning profile (.provisionprofile) for top.echo-loop
  MACOS_NOTARY_API_KEY_PATH  App Store Connect API key (.p8), used instead of MACOS_NOTARY_PROFILE in CI; needs MACOS_NOTARY_KEY_ID and MACOS_NOTARY_ISSUER_ID

Optional environment variables (for CI/release scripts):
  MACOS_BUILD_NAME    Version name override
  MACOS_BUILD_NUMBER  Build number override
EOF
}

# 参数解析
BUILD_NAME=""
BUILD_NUMBER=""
while [[ $# -gt 0 ]]; do
  case "$1" in
    --build-name)   BUILD_NAME="${2:-}"; shift 2 ;;
    --build-number) BUILD_NUMBER="${2:-}"; shift 2 ;;
    -h|--help)      usage; exit 0 ;;
    *)              fail "Unknown option: $1. Use -h for help." ;;
  esac
done

# 版本名来源优先级：命令行参数 > 环境变量 > pubspec.yaml
if [[ -z "$BUILD_NAME" ]]; then
  BUILD_NAME="${MACOS_BUILD_NAME:-}"
fi
if [[ -z "$BUILD_NAME" ]]; then
  BUILD_NAME="$(get_build_name)" || fail "Failed to read version from pubspec.yaml"
  log "BUILD_NAME from pubspec.yaml: $BUILD_NAME"
fi

# 构建号来源优先级：命令行参数 > 环境变量 > commit count（与 GitHub Actions 一致）
if [[ -z "$BUILD_NUMBER" ]]; then
  BUILD_NUMBER="${MACOS_BUILD_NUMBER:-}"
fi
if [[ -z "$BUILD_NUMBER" ]]; then
  BUILD_NUMBER="$(git rev-list --count HEAD)"
  log "BUILD_NUMBER from commit count: $BUILD_NUMBER"
fi

# 安装包名字只用 versionName。versionCode 已经隐藏在 .app 元数据里，
# 对外分发不需要暴露。同 versionName 重发会覆盖。
VERSION="${BUILD_NAME}"
APP_NAME="Echo-Loop-${VERSION}-macos-universal"

log "Version: $VERSION"
log "Build number: ${BUILD_NUMBER:-1}"
log "Output: build/release/$APP_NAME.dmg"

# 分发版必须用 Developer ID 签名并公证，缺少配置时在构建前失败
SIGNING_IDENTITY="${MACOS_SIGNING_IDENTITY:-}"
[[ -n "$SIGNING_IDENTITY" ]] || fail "MACOS_SIGNING_IDENTITY is not set (see -h)"
KEYCHAIN_IDENTITIES="$(security find-identity -v -p codesigning)"
grep -qF "$SIGNING_IDENTITY" <<<"$KEYCHAIN_IDENTITIES" || fail "Signing identity not found in keychain: $SIGNING_IDENTITY"
# 公证认证二选一：本机用钥匙串中的 profile；CI 用 App Store Connect API Key 文件
if [[ -n "${MACOS_NOTARY_API_KEY_PATH:-}" ]]; then
  [[ -f "$MACOS_NOTARY_API_KEY_PATH" ]] || fail "MACOS_NOTARY_API_KEY_PATH is not a file: $MACOS_NOTARY_API_KEY_PATH"
  [[ -n "${MACOS_NOTARY_KEY_ID:-}" && -n "${MACOS_NOTARY_ISSUER_ID:-}" ]] || fail "MACOS_NOTARY_KEY_ID and MACOS_NOTARY_ISSUER_ID are required with MACOS_NOTARY_API_KEY_PATH"
  NOTARY_AUTH=(--key "$MACOS_NOTARY_API_KEY_PATH" --key-id "$MACOS_NOTARY_KEY_ID" --issuer "$MACOS_NOTARY_ISSUER_ID")
else
  NOTARY_PROFILE="${MACOS_NOTARY_PROFILE:-}"
  [[ -n "$NOTARY_PROFILE" ]] || fail "MACOS_NOTARY_PROFILE is not set (see -h)"
  NOTARY_AUTH=(--keychain-profile "$NOTARY_PROFILE")
fi
PROVISION_PROFILE="${MACOS_PROVISION_PROFILE:-}"
[[ -n "$PROVISION_PROFILE" ]] || fail "MACOS_PROVISION_PROFILE is not set (see -h)"
[[ -f "$PROVISION_PROFILE" ]] || fail "MACOS_PROVISION_PROFILE is not a file: $PROVISION_PROFILE"

# 清理并构建
log "Cleaning..."
flutter clean

log "Building release app..."
# Supabase、Google 等编译期变量从 .prod.env 读取；Supabase 使用 SUPABASE_URL（全球）
# 和 CHINA_SUPABASE_URL（中国）。
# 全球/中国 API 可用 API_BASE_URL 和 API_CHINA_BASE_URL 覆盖。
ENV_FILE=".prod.env"
[[ -f "$ENV_FILE" ]] || fail "$ENV_FILE not found. Copy .dev.env.template to $ENV_FILE and fill in values."
FLUTTER_ARGS=(
  build
  macos
  --release
  "--flavor=prod"
  "--dart-define-from-file=$ENV_FILE"
  "--dart-define=DISTRIBUTION_CHANNEL=direct"
  # --build-name 只传版本号，不含构建号
  "--build-name=$BUILD_NAME"
)
if [[ -n "${BUILD_NUMBER:-}" ]]; then
  FLUTTER_ARGS+=("--build-number=$BUILD_NUMBER")
fi
flutter "${FLUTTER_ARGS[@]}"

# 找到 .app 产物
APP_PATH="build/macos/Build/Products/Release-prod/Echo Loop.app"
[[ -d "$APP_PATH" ]] || APP_PATH="$(find build/macos -name '*.app' -path '*/Release*/*' | head -1)"
[[ -d "$APP_PATH" ]] || fail ".app not found in build/macos"

# 安装包名标注 universal，签名前确认主程序与 Dart 代码同时包含两种架构，
# 避免 Flutter/Xcode 默认改为仅 arm64 后包名与内容不符
for binary in "$APP_PATH/Contents/MacOS/Echo Loop" "$APP_PATH/Contents/Frameworks/App.framework/App"; do
  BINARY_ARCHS=" $(lipo -archs "$binary") "
  [[ "$BINARY_ARCHS" == *" arm64 "* && "$BINARY_ARCHS" == *" x86_64 "* ]] || fail "Not a universal binary (arm64 + x86_64): $binary (archs:$BINARY_ARCHS)"
done

# 本机构建产物使用开发证书签名（CI 已改为 Developer ID），分发前统一用 Developer ID 重签。
# 子项先于父级签名（-depth），最后签外层 .app；--options runtime 是公证的要求。
# 描述文件需要包含 keychain-access-groups，否则系统会终止启动；Sign in with Apple 不在 macOS 版中使用
log "Embedding provisioning profile..."
cp "$PROVISION_PROFILE" "$APP_PATH/Contents/embedded.provisionprofile"
log "Re-signing app with Developer ID..."
while IFS= read -r -d '' nested_code; do
  codesign --force --options runtime --timestamp --sign "$SIGNING_IDENTITY" "$nested_code"
done < <(find "$APP_PATH/Contents" -depth \( -name '*.framework' -o -name '*.dylib' -o -name '*.xpc' \) -print0)
# 不能直接用源码里的 Release.entitlements：其中 $(AppIdentifierPrefix) 等变量未展开，签名后 keychain 权限值不匹配描述文件，系统会终止启动。
# 所以从 Xcode 构建产物提取已展开的权限，并去掉 get-task-allow（公证会拒绝）。
ENTITLEMENTS_PLIST="build/app-entitlements.plist"
codesign -d --entitlements :- "$APP_PATH" > "$ENTITLEMENTS_PLIST" 2>/dev/null
/usr/libexec/PlistBuddy -c "Delete :com.apple.security.get-task-allow" "$ENTITLEMENTS_PLIST" 2>/dev/null || true
codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS_PLIST" --sign "$SIGNING_IDENTITY" "$APP_PATH"
codesign --verify --deep --strict --verbose=2 "$APP_PATH"

# 先公证并装订 .app，使 app 被拷出 DMG 后也能通过 Gatekeeper
log "Notarizing app..."
mkdir -p build/release
APP_ZIP="build/release/$APP_NAME-notarize.zip"
rm -f "$APP_ZIP"
ditto -c -k --keepParent "$APP_PATH" "$APP_ZIP"
notarize_file "$APP_ZIP" "build/release/notary-app-$APP_NAME.log"
rm -f "$APP_ZIP"
xcrun stapler staple "$APP_PATH"
xcrun stapler validate "$APP_PATH"

# 打包为 DMG（经典拖拽安装界面）
command -v create-dmg >/dev/null 2>&1 || fail "Missing create-dmg. Install with: brew install create-dmg"

mkdir -p build/release
DMG_PATH="build/release/$APP_NAME.dmg"
ICON_PATH="macos/Runner/Assets.xcassets/AppIcon.appiconset/app_icon_512.png"

log "Creating DMG..."
rm -f "$DMG_PATH"

create-dmg \
  --volname "Echo Loop" \
  --volicon "$ICON_PATH" \
  --window-pos 200 120 \
  --window-size 520 280 \
  --icon-size 80 \
  --icon "Echo Loop.app" 130 140 \
  --app-drop-link 390 140 \
  "$DMG_PATH" \
  "$APP_PATH"

log "Signing and notarizing DMG..."
codesign --force --timestamp --sign "$SIGNING_IDENTITY" "$DMG_PATH"
notarize_file "$DMG_PATH" "build/release/notary-dmg-$APP_NAME.log"
xcrun stapler staple "$DMG_PATH"
xcrun stapler validate "$DMG_PATH"
spctl --assess --type open --context context:primary-signature --verbose=2 "$DMG_PATH"

SIZE="$(du -h "$DMG_PATH" | cut -f1 | xargs)"
log "Done: $DMG_PATH ($SIZE)"
