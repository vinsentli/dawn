#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DAWN_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

SDK="iphoneos"
ARCH="arm64"
DEPLOYMENT_TARGET="14.0"
BUILD_TYPE="Release"
BUILD_DIR=""
INSTALL_DIR=""
JOBS=""
GENERATOR="Ninja"
FETCH_DEPS="OFF"
CLEAN=0

usage() {
  cat <<'EOF'
Usage: scripts/build_dawn_ios.sh [options]

Options:
  --sdk <iphoneos|iphonesimulator>  iOS SDK to build against (default: iphoneos)
  --arch <arch>                     Architecture, e.g. arm64 or x86_64 (default: arm64)
  --deployment-target <version>     Minimum iOS version (default: 14.0)
  --build-type <Debug|Release|...>  CMake build type (default: Release)
  --build-dir <path>                CMake build directory
  --install-dir <path>              Install prefix for the static library and headers
  --generator <generator>           CMake generator (default: Ninja)
  --jobs <N>                        Parallel build jobs
  --fetch-deps                      Fetch Dawn dependencies via tools/fetch_dawn_dependencies.py
  --clean                           Remove build and install directories before configuring
  -h, --help                        Show this help

Output:
  <install-dir>/lib/libwebgpu_dawn.a
  <install-dir>/include/
EOF
}

die() {
  echo "error: $*" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --sdk)
      [[ $# -ge 2 ]] || die "--sdk requires a value"
      SDK="$2"
      shift 2
      ;;
    --arch)
      [[ $# -ge 2 ]] || die "--arch requires a value"
      ARCH="$2"
      shift 2
      ;;
    --deployment-target)
      [[ $# -ge 2 ]] || die "--deployment-target requires a value"
      DEPLOYMENT_TARGET="$2"
      shift 2
      ;;
    --build-type)
      [[ $# -ge 2 ]] || die "--build-type requires a value"
      BUILD_TYPE="$2"
      shift 2
      ;;
    --build-dir)
      [[ $# -ge 2 ]] || die "--build-dir requires a value"
      BUILD_DIR="$2"
      shift 2
      ;;
    --install-dir)
      [[ $# -ge 2 ]] || die "--install-dir requires a value"
      INSTALL_DIR="$2"
      shift 2
      ;;
    --generator)
      [[ $# -ge 2 ]] || die "--generator requires a value"
      GENERATOR="$2"
      shift 2
      ;;
    --jobs)
      [[ $# -ge 2 ]] || die "--jobs requires a value"
      JOBS="$2"
      shift 2
      ;;
    --fetch-deps)
      FETCH_DEPS="ON"
      shift
      ;;
    --clean)
      CLEAN=1
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      die "unknown argument: $1"
      ;;
  esac
done

case "$SDK" in
  iphoneos|iphonesimulator) ;;
  *) die "--sdk must be iphoneos or iphonesimulator" ;;
esac

[[ "$(uname -s)" == "Darwin" ]] || die "iOS builds require macOS"
command -v cmake >/dev/null 2>&1 || die "cmake not found"
command -v python3 >/dev/null 2>&1 || die "python3 not found"
if [[ "$GENERATOR" == "Ninja" ]]; then
  command -v ninja >/dev/null 2>&1 || die "ninja not found"
fi
xcrun --sdk "$SDK" --show-sdk-path >/dev/null 2>&1 || die "Xcode SDK '$SDK' not found: install Xcode and run xcode-select -p"

BUILD_TYPE_LOWER="$(printf '%s' "$BUILD_TYPE" | tr '[:upper:]' '[:lower:]')"
if [[ -z "$BUILD_DIR" ]]; then
  BUILD_DIR="${DAWN_ROOT}/out/ios-${SDK}-${ARCH}-${BUILD_TYPE_LOWER}"
fi
if [[ -z "$INSTALL_DIR" ]]; then
  INSTALL_DIR="${DAWN_ROOT}/out/ios-${SDK}-${ARCH}-${BUILD_TYPE_LOWER}-install"
fi

if [[ "$CLEAN" -eq 1 ]]; then
  rm -rf "$BUILD_DIR" "$INSTALL_DIR"
fi
mkdir -p "$BUILD_DIR"

cmake -S "$DAWN_ROOT" -B "$BUILD_DIR" -G "$GENERATOR" \
  -DCMAKE_SYSTEM_NAME=iOS \
  -DCMAKE_OSX_SYSROOT="$SDK" \
  -DCMAKE_OSX_ARCHITECTURES="$ARCH" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
  -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
  -DCMAKE_INSTALL_PREFIX="$INSTALL_DIR" \
  -DBUILD_SHARED_LIBS=OFF \
  -DDAWN_TARGET_MACOS=OFF \
  -DDAWN_ENABLE_INSTALL=ON \
  -DDAWN_BUILD_MONOLITHIC_LIBRARY=STATIC \
  -DDAWN_FETCH_DEPENDENCIES="$FETCH_DEPS" \
  -DDAWN_BUILD_SAMPLES=OFF \
  -DDAWN_BUILD_TESTS=OFF \
  -DDAWN_BUILD_BENCHMARKS=OFF \
  -DDAWN_BUILD_PROTOBUF=OFF \
  -DDAWN_ENABLE_METAL=ON \
  -DDAWN_ENABLE_NULL=OFF \
  -DDAWN_ENABLE_VULKAN=OFF \
  -DDAWN_ENABLE_OPENGLES=OFF \
  -DDAWN_ENABLE_DESKTOP_GL=OFF \
  -DDAWN_ENABLE_D3D11=OFF \
  -DDAWN_ENABLE_D3D12=OFF \
  -DDAWN_ENABLE_SPIRV_VALIDATION=OFF \
  -DDAWN_USE_GLFW=OFF \
  -DTINT_BUILD_TESTS=OFF \
  -DTINT_BUILD_CMD_TOOLS=OFF \
  -DTINT_BUILD_GLSL_VALIDATOR=OFF \
  -DTINT_BUILD_GLSL_WRITER=OFF \
  -DTINT_BUILD_SPV_READER=OFF \
  -DTINT_BUILD_SPV_WRITER=OFF 

BUILD_ARGS=(--build "$BUILD_DIR" --config "$BUILD_TYPE" --target install)
if [[ -n "$JOBS" ]]; then
  BUILD_ARGS+=(--parallel "$JOBS")
fi
cmake "${BUILD_ARGS[@]}"

echo "Static library: ${INSTALL_DIR}/lib/libwebgpu_dawn.a"
echo "Headers: ${INSTALL_DIR}/include"
