#!/usr/bin/env bash
# 构建 Windows x64 安装包（未签名）。在 Windows 的 Git Bash 中运行，CI 与本机共用。
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# 加载公共构建号函数
source scripts/lib/build_number.sh

log() {
  echo "[windows-release] $*"
}

fail() {
  echo "[windows-release] ERROR: $*" >&2
  exit 1
}

usage() {
  cat <<'EOF'
Usage: scripts/release_windows.sh [--build-name NAME] [--build-number NUMBER] [-h|--help]

Build an unsigned Windows x64 installer. Run in Git Bash on Windows.

Options:
  --build-name      Override version name (default: from pubspec.yaml).
  --build-number    Override build number (default: commit count).
  -h, --help        Show this help.

Requirements: Flutter, Visual Studio 2022 or later with the C++ desktop workload, Inno Setup 6, .prod.env

Optional environment variables (for CI/release scripts):
  WINDOWS_BUILD_NAME    Version name override
  WINDOWS_BUILD_NUMBER  Build number override
EOF
}

# 版本名与构建号来源优先级：命令行参数 > 环境变量 > pubspec.yaml / commit count
BUILD_NAME="${WINDOWS_BUILD_NAME:-}"
BUILD_NUMBER="${WINDOWS_BUILD_NUMBER:-}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --build-name)   BUILD_NAME="${2:-}"; shift 2 ;;
    --build-number) BUILD_NUMBER="${2:-}"; shift 2 ;;
    -h|--help)      usage; exit 0 ;;
    *)              fail "Unknown option: $1. Use -h for help." ;;
  esac
done
if [[ -z "$BUILD_NAME" ]]; then
  BUILD_NAME="$(get_build_name)" || fail "Failed to read version from pubspec.yaml"
fi
if [[ -z "$BUILD_NUMBER" ]]; then
  BUILD_NUMBER="$(git rev-list --count HEAD)"
fi

APP_NAME="Echo-Loop-${BUILD_NAME}-windows-x64-setup"
RELEASE_DIR="build/windows/x64/runner/Release"
INSTALLER_PATH="build/release/$APP_NAME.exe"

log "Version: $BUILD_NAME"
log "Build number: $BUILD_NUMBER"
log "Output: $INSTALLER_PATH"

# 缺少工具或配置时在构建前失败
[[ "$(uname -s)" == MINGW* || "$(uname -s)" == MSYS* ]] || fail "Windows installers can only be built on Windows (Git Bash)"
ENV_FILE=".prod.env"
[[ -f "$ENV_FILE" ]] || fail "$ENV_FILE not found. Copy .dev.env.template to $ENV_FILE and fill in values."
ISCC="$(command -v iscc || true)"
[[ -n "$ISCC" ]] || ISCC="/c/Program Files (x86)/Inno Setup 6/ISCC.exe"
[[ -f "$ISCC" ]] || fail "Inno Setup 6 not found. Install with: winget install JRSoftware.InnoSetup"
VSWHERE="/c/Program Files (x86)/Microsoft Visual Studio/Installer/vswhere.exe"
[[ -f "$VSWHERE" ]] || fail "Visual Studio not found (missing vswhere.exe)"

# 安装包会收入整个 Release 目录，先清理以免带入旧产物
log "Cleaning..."
flutter clean

log "Building release app..."
# Windows 工程没有 flavor，正式环境只由 .prod.env 决定
bash scripts/retry_transient_build.sh flutter build windows --release \
  "--dart-define-from-file=$ENV_FILE" \
  "--dart-define=DISTRIBUTION_CHANNEL=direct" \
  "--build-name=$BUILD_NAME" \
  "--build-number=$BUILD_NUMBER"
[[ -f "$RELEASE_DIR/echo_loop.exe" ]] || fail "echo_loop.exe not found in $RELEASE_DIR"

# Flutter 产物不含 VC++ 运行库，未装过运行库的电脑会无法启动，因此随应用一起分发
log "Bundling VC++ runtime..."
CRT_DLL="$("$VSWHERE" -latest -products '*' -find 'VC\Redist\MSVC\*\x64\Microsoft.VC*.CRT\vcruntime140.dll' | tr -d '\r' | sort -V | tail -1)"
[[ -n "$CRT_DLL" ]] || fail "VC++ x64 runtime not found in Visual Studio"
cp "$(dirname "$(cygpath -u "$CRT_DLL")")"/*.dll "$RELEASE_DIR/"

log "Creating installer..."
mkdir -p build/release
rm -f "$INSTALLER_PATH"
# 禁用 Git Bash 的路径转换，否则 /D、/F 参数会被当成文件路径改写
MSYS2_ARG_CONV_EXCL='*' "$ISCC" "/DAppVersion=$BUILD_NAME" "/F$APP_NAME" 'windows\installer\echo_loop.iss'
[[ -f "$INSTALLER_PATH" ]] || fail "Installer not found: $INSTALLER_PATH"

log "Done: $INSTALLER_PATH ($(du -h "$INSTALLER_PATH" | cut -f1))"
