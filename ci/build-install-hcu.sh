#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

fail() {
  printf '%s\n' "$*" >&2
  exit 1
}

if [[ ${1:-} == --help || ${1:-} == -h ]]; then
  cat <<'EOF'
Usage: TARGET_ARCH=gfx938 bash ci/build-install-hcu.sh [source-directory]
       TARGET_ARCH='gfx938;gfx936' bash ci/build-install-hcu.sh [source-directory]

Build the hipCollections benchmarks and a sample, then install the library with AICC.
The source directory defaults to the current checkout. The script downloads
and caches the upstream dependencies. If needed, it also downloads CMake 3.30.9.

Environment variables:
  DTK          DTK directory, defaults to /opt/dtk
  TARGET_ARCH  One architecture or a quoted semicolon-separated list.
               Auto-detected when one unique architecture is visible.
  BUILD_DIR    Build and dependency cache, defaults to build/aicc-<architectures>
               with hyphens between architectures
  PREFIX       Installation directory, defaults to BUILD_DIR/install
  JOBS         Parallel build jobs, defaults to 6
  USE_LEGACY_HIPBENCH  Set to 1 to use the upstream revision validated with CMake 3.29
EOF
  exit 0
fi
[[ $# -le 1 ]] || fail "Provide at most one hipCollections source directory. See --help."

src=$(realpath -m -- "${1:-$PWD}")
[[ -f $src/CMakeLists.txt && -f $src/include/cuco/dynamic_map.cuh ]] ||
  fail "hipCollections source not found at $src. Run from the checkout or pass its path."
dtk=$(realpath -m "${DTK:-/opt/dtk}")
compiler="$dtk/aillvm/bin/clang++"
[[ -x $compiler ]] || fail "AICC Clang is unavailable at $compiler."

export ROCM_PATH="$dtk" HIP_PATH="$dtk/hip"
export PATH="$dtk/aillvm/bin:$dtk/bin:$PATH"
export LD_LIBRARY_PATH="$dtk/lib:$dtk/hip/lib:$dtk/aillvm/lib:$dtk/dcc/lib:/opt/hyhal/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
for tool in ninja git curl tar sha256sum; do
  command -v "$tool" >/dev/null || fail "$tool is required."
done

arch=${TARGET_ARCH:-}
if [[ -z $arch && -x $dtk/bin/rocm_agent_enumerator ]]; then
  arch=$("$dtk/bin/rocm_agent_enumerator" 2>/dev/null |
    awk '/^gfx[0-9a-z]+$/ && $0 != "gfx000"' | sort -u) || true
fi
arch_pattern='^gfx[0-9a-z]+(;gfx[0-9a-z]+)*$'
[[ $arch =~ $arch_pattern ]] ||
  fail "Set TARGET_ARCH to an architecture or a semicolon-separated list, such as 'gfx938;gfx936'."
export AMDGPU_TARGETS="$arch" GPU_TARGETS="$arch"

jobs=${JOBS:-6}
[[ $jobs =~ ^[1-9][0-9]*$ ]] || fail "JOBS must be a positive integer."
legacy_hipbench=${USE_LEGACY_HIPBENCH:-0}
[[ $legacy_hipbench == 0 || $legacy_hipbench == 1 ]] || fail "USE_LEGACY_HIPBENCH must be 0 or 1."
default_build="$src/build/aicc-${arch//;/-}"
if [[ $legacy_hipbench == 1 ]]; then
  default_build+="-legacy-hipbench"
fi
build=$(realpath -m "${BUILD_DIR:-$default_build}")
prefix=$(realpath -m "${PREFIX:-$build/install}")
deps="$build/upstream-deps"
mkdir -p "$deps"
download_dir=$(mktemp -d "$deps/.download.XXXXXX")
trap 'rm -rf -- "$download_dir"' EXIT

download() {
  printf 'Downloading %s\n' "$1"
  curl --fail --location --silent --show-error --retry 3 --connect-timeout 15 --max-time 300 \
    --output "$2" "$1"
}

fetch_archive() {
  local url=$1 destination=$2 required_file=$3 checksum=${4:-}
  [[ -s $destination/$required_file ]] && return 0
  local unpack="$download_dir/$(basename "$destination")"
  mkdir -p "$unpack"
  download "$url" "$unpack.tar.gz"
  if [[ -n $checksum ]]; then
    printf '%s  %s\n' "$checksum" "$unpack.tar.gz" | sha256sum --check
  fi
  tar -xzf "$unpack.tar.gz" --strip-components=1 -C "$unpack"
  [[ -s $unpack/$required_file ]] || fail "Unexpected source archive from $url."
  mv -T -n "$unpack" "$destination"
  [[ -s $destination/$required_file ]] || fail "Incomplete dependency at $destination."
}

rocmds_revision=6e6fd2bc3137862ec0e2aa3e65cbb51e4a425ef8
hipcxx_revision=90b6a2b5768fecb243d30fb3c0f34223031bd355
rocmds="$deps/ROCmDS-CMake-$rocmds_revision"
hipcxx="$deps/libhipcxx-$hipcxx_revision"
cpm="$deps/CPM_0.40.2.cmake"
cpm_sha256=c8cdc32c03816538ce22781ed72964dc864b2a34a310d3b7104812a5ca2d835d
fetch_archive "https://codeload.github.com/ROCm-DS/ROCmDS-CMake/tar.gz/$rocmds_revision" \
  "$rocmds" rapids-cmake/rapids-cmake.cmake
fetch_archive "https://codeload.github.com/ROCm/libhipcxx/tar.gz/$hipcxx_revision" \
  "$hipcxx" CMakeLists.txt
if [[ ! -s $cpm ]]; then
  download "https://github.com/cpm-cmake/CPM.cmake/releases/download/v0.40.2/CPM.cmake" \
    "$download_dir/CPM.cmake"
  printf '%s  %s\n' "$cpm_sha256" "$download_dir/CPM.cmake" | sha256sum --check
  mv -T -n "$download_dir/CPM.cmake" "$cpm"
fi
printf '%s  %s\n' "$cpm_sha256" "$cpm" | sha256sum --check

cmake_bin=$(command -v cmake || true)
cmake_version=0
if [[ -n $cmake_bin ]]; then
  cmake_version=$("$cmake_bin" --version | awk 'NR == 1 { print $3 }')
fi
# The current hipBench requires CMake 3.30.4. The earlier revision supports
# the project's original CMake minimum.
required_cmake=3.30.4
hipbench_args=(-U CPM_nvbench_SOURCE)
if [[ $legacy_hipbench == 1 ]]; then
  required_cmake=3.23.1
  hipbench_revision=f433c8f4c7d2f96d0a6ea4e2ec869cc0c3175b27
  hipbench="$deps/hipbench-$hipbench_revision"
  fetch_archive "https://codeload.github.com/ROCm/hipBench/tar.gz/$hipbench_revision" \
    "$hipbench" CMakeLists.txt
  hipbench_args=(-D "CPM_nvbench_SOURCE=$hipbench")
fi
if [[ $(printf '%s\n' "$required_cmake" "$cmake_version" | sort -V | head -n 1) != "$required_cmake" ]]; then
  machine=$(uname -m)
  case "$machine" in
    x86_64) cmake_sha256=9114e33358a9efc93d6ea658805280fc3201b882b944a4d946edd9472fd1eec7 ;;
    aarch64) cmake_sha256=9ae2b709ed3aaef504dd25fb6abe7dd4df68cd46824e45d7ee89ae57951d215a ;;
    *) fail "Install CMake 3.30.4 or later for $machine." ;;
  esac
  cmake_release="cmake-3.30.9-linux-$machine"
  fetch_archive "https://github.com/Kitware/CMake/releases/download/v3.30.9/$cmake_release.tar.gz" \
    "$deps/$cmake_release" bin/cmake "$cmake_sha256"
  cmake_bin="$deps/$cmake_release/bin/cmake"
fi

compiler_include="$("$compiler" -print-resource-dir)/include"

"$cmake_bin" -S "$src" -B "$build" -G Ninja \
  -D CMAKE_BUILD_TYPE=Release \
  -D CMAKE_CXX_COMPILER="$compiler" -D CMAKE_HIP_COMPILER="$compiler" \
  -D CMAKE_HIP_COMPILER_ROCM_ROOT="$dtk" -D CMAKE_HIP_ARCHITECTURES="$arch" \
  -D CMAKE_CXX_STANDARD=20 -D CMAKE_HIP_STANDARD=20 \
  -D CMAKE_PREFIX_PATH="$dtk;$dtk/hip" -D CMAKE_INSTALL_PREFIX="$prefix" \
  -D CMAKE_FIND_NO_INSTALL_PREFIX=ON \
  -D HIP_CLANG_INCLUDE_PATH="$compiler_include" \
  -D CMAKE_TRY_COMPILE_PLATFORM_VARIABLES=HIP_CLANG_INCLUDE_PATH \
  -D CMAKE_HIP_FLAGS="--rocm-path=$dtk --hip-path=$dtk/hip -include hip/hip_runtime.h -mcode-object-version=5" \
  -D RAPIDS_CMAKE_MODULE_PATH="$rocmds/rapids-cmake" \
  -D CPM_DOWNLOAD_LOCATION="$cpm" -D CPM_libhipcxx_SOURCE="$hipcxx" \
  "${hipbench_args[@]}" \
  -D BUILD_TESTS=OFF -D BUILD_BENCHMARKS=ON -D BUILD_EXAMPLES=ON \
  -D CUCO_DOWNLOAD_ROARING_TESTDATA=ON -D INSTALL_CUCO=ON
"$cmake_bin" --build "$build" --parallel "$jobs" --target STATIC_MAP_HOST_BULK_EXAMPLE benchmarks/all
"$cmake_bin" --install "$build"
printf 'hipCollections installed at %s\n' "$prefix"
printf 'Benchmark executables are in %s/benchmarks\n' "$build"
