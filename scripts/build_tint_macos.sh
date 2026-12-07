#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DAWN_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"

ARCH="$(uname -m)"
DEPLOYMENT_TARGET="13.0"
BUILD_TYPE="Release"
BUILD_DIR=""
INSTALL_DIR=""
JOBS=""
FETCH_DEPS="OFF"
CMD_TOOLS="ON"
MINIMAL="OFF"
CLEAN=0

usage() {
  cat <<'EOF'
Usage: scripts/build_tint_macos.sh [options]

Options:
  --arch <arch>                     Architecture, e.g. arm64 or x86_64 (default: uname -m)
  --deployment-target <version>     Minimum macOS version (default: 13.0)
  --build-type <Debug|Release|...>  CMake build type (default: Release)
  --build-dir <path>                CMake build directory
  --install-dir <path>              Install prefix for Tint libraries, headers and tools
  --jobs <N>                        Parallel build jobs
  --minimal                         Only build WGSL reader/writer and MSL writer
  --library-only                    Do not build tint / tint_info command line tools
  --fetch-deps                      Fetch Dawn dependencies via tools/fetch_dawn_dependencies.py
  --clean                           Remove build and install directories before configuring
  -h, --help                        Show this help

Output:
  <install-dir>/lib/libtint_api.a
  <install-dir>/include/tint/
  <install-dir>/bin/tint
EOF
}

die() {
  echo "error: $*" >&2
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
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
    --jobs)
      [[ $# -ge 2 ]] || die "--jobs requires a value"
      JOBS="$2"
      shift 2
      ;;
    --minimal)
      MINIMAL="ON"
      shift
      ;;
    --library-only)
      CMD_TOOLS="OFF"
      shift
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

[[ "$(uname -s)" == "Darwin" ]] || die "macOS builds require macOS"
command -v cmake >/dev/null 2>&1 || die "cmake not found"
command -v python3 >/dev/null 2>&1 || die "python3 not found"
command -v ninja >/dev/null 2>&1 || die "ninja not found"
xcrun --sdk macosx --show-sdk-path >/dev/null 2>&1 || die "macOS SDK not found: install Xcode and run xcode-select -p"

BUILD_TYPE_LOWER="$(printf '%s' "$BUILD_TYPE" | tr '[:upper:]' '[:lower:]')"
if [[ -z "$BUILD_DIR" ]]; then
  BUILD_DIR="${DAWN_ROOT}/out/tint-macos-${ARCH}-${BUILD_TYPE_LOWER}"
fi
if [[ -z "$INSTALL_DIR" ]]; then
  INSTALL_DIR="${DAWN_ROOT}/out/tint-macos-${ARCH}-${BUILD_TYPE_LOWER}-install"
fi

if [[ "$CLEAN" -eq 1 ]]; then
  rm -rf "$BUILD_DIR" "$INSTALL_DIR"
fi
mkdir -p "$BUILD_DIR"

if [[ "$MINIMAL" == "ON" ]]; then
  EXTRA_FORMATS=(-DTINT_BUILD_SPV_READER=OFF -DTINT_BUILD_SPV_WRITER=OFF -DTINT_BUILD_GLSL_WRITER=OFF -DTINT_BUILD_GLSL_VALIDATOR=OFF -DTINT_BUILD_HLSL_WRITER=OFF)
else
  EXTRA_FORMATS=(-DTINT_BUILD_SPV_READER=ON -DTINT_BUILD_SPV_WRITER=ON -DTINT_BUILD_GLSL_WRITER=ON -DTINT_BUILD_GLSL_VALIDATOR=ON -DTINT_BUILD_HLSL_WRITER=ON)
fi

cmake -S "$DAWN_ROOT" -B "$BUILD_DIR" -G Ninja \
  -DCMAKE_OSX_ARCHITECTURES="$ARCH" \
  -DCMAKE_OSX_DEPLOYMENT_TARGET="$DEPLOYMENT_TARGET" \
  -DCMAKE_BUILD_TYPE="$BUILD_TYPE" \
  -DCMAKE_INSTALL_PREFIX="$INSTALL_DIR" \
  -DBUILD_SHARED_LIBS=OFF \
  -DDAWN_FETCH_DEPENDENCIES="$FETCH_DEPS" \
  -DDAWN_ENABLE_INSTALL=OFF \
  -DDAWN_BUILD_MONOLITHIC_LIBRARY=OFF \
  -DDAWN_BUILD_SAMPLES=OFF \
  -DDAWN_BUILD_TESTS=OFF \
  -DDAWN_BUILD_BENCHMARKS=OFF \
  -DDAWN_BUILD_PROTOBUF=OFF \
  -DDAWN_ENABLE_METAL=OFF \
  -DDAWN_ENABLE_NULL=OFF \
  -DDAWN_USE_GLFW=OFF \
  -DTINT_ENABLE_INSTALL=ON \
  -DTINT_BUILD_CMD_TOOLS="$CMD_TOOLS" \
  -DTINT_BUILD_TESTS=OFF \
  -DTINT_BUILD_BENCHMARKS=OFF \
  -DTINT_BUILD_FUZZERS=OFF \
  -DTINT_BUILD_IR_BINARY=OFF \
  -DTINT_BUILD_WGSL_READER=ON \
  -DTINT_BUILD_WGSL_WRITER=ON \
  -DTINT_BUILD_MSL_WRITER=ON \
  -DTINT_BUILD_NULL_WRITER=OFF \
  "${EXTRA_FORMATS[@]}"

BUILD_ARGS=(--build "$BUILD_DIR" --config "$BUILD_TYPE")
if [[ -n "$JOBS" ]]; then
  BUILD_ARGS+=(--parallel "$JOBS")
fi

TINT_LIB_TARGETS=()
while IFS= read -r target; do
  TINT_LIB_TARGETS+=("$target")
done < <(cmake --build "$BUILD_DIR" --target help | sed -n 's/^\(libtint_[A-Za-z0-9_]*\.a\):.*/\1/p' | sort -u)
[[ ${#TINT_LIB_TARGETS[@]} -gt 0 ]] || die "no Tint library targets found"

cmake "${BUILD_ARGS[@]}" --target "${TINT_LIB_TARGETS[@]}"
if [[ "$CMD_TOOLS" == "ON" ]]; then
  cmake "${BUILD_ARGS[@]}" --target tint_cmd_tint_cmd tint_cmd_info_cmd
fi
cmake --install "$BUILD_DIR" --config "$BUILD_TYPE"

echo "Static library: ${INSTALL_DIR}/lib/libtint_api.a"
echo "Headers: ${INSTALL_DIR}/include/tint"
if [[ "$CMD_TOOLS" == "ON" ]]; then
  echo "Command line tool: ${INSTALL_DIR}/bin/tint"
fi
