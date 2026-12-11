#!/usr/bin/env bash
# Copyright (c) 2026 Hygon Information Technology Co., Ltd.
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
build_dir=${1:-"$source_dir/build/hcu-tests"}
dtk=${DTK:-/opt/dtk}
compiler="$dtk/aillvm/bin/clang++"
arch=${TARGET_ARCH:-gfx938}
case "$arch" in
  gfx936|gfx938) ;;
  *) printf 'Unsupported HCU architecture: %s\n' "$arch" >&2; exit 2 ;;
esac
if [[ ! -x "$compiler" ]]; then
  printf 'AICC compiler unavailable at %s\n' "$compiler" >&2
  exit 2
fi

mkdir -p -- "$build_dir"
build_dir=$(cd -- "$build_dir" && pwd)
deps_dir=${HIPCOLLECTIONS_TEST_DEPS:-"$build_dir/upstream-deps"}
mkdir -p -- "$deps_dir"
deps_dir=$(cd -- "$deps_dir" && pwd)

export ROCM_PATH="$dtk" HIP_PATH="$dtk/hip"
export AMDGPU_TARGETS="$arch" GPU_TARGETS="$arch"
export HIP_VISIBLE_DEVICES=${HIP_VISIBLE_DEVICES:-0}
export PATH="$dtk/aillvm/bin:$dtk/bin:$PATH"
export LD_LIBRARY_PATH="$dtk/lib:$dtk/hip/lib:$dtk/aillvm/lib:$dtk/dcc/lib:/opt/hyhal/lib${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

download() {
  curl --fail --location --silent --show-error --retry 3 \
       --connect-timeout 15 --max-time 180 --output "$2" "$1"
}

fetch_source() {
  local repository=$1 revision=$2 destination=$3 marker=$4
  if [[ ! -s "$destination/$marker" ]]; then
    local archive
    archive=$(mktemp "$build_dir/source.XXXXXX")
    download "https://codeload.github.com/$repository/tar.gz/$revision" "$archive"
    mkdir -p -- "$destination"
    tar -xzf "$archive" --strip-components=1 -C "$destination"
    rm -- "$archive"
    test -s "$destination/$marker"
  fi
}

rapids_revision=6e6fd2bc3137862ec0e2aa3e65cbb51e4a425ef8
hipcxx_revision=90b6a2b5768fecb243d30fb3c0f34223031bd355
catch_revision=c837cb4a8aaa2064f63e67ed0a7f7055dbf159c5 # Catch2 v3.3.0
rapids_cmake="$deps_dir/ROCmDS-CMake-$rapids_revision/rapids-cmake"
hipcxx="$deps_dir/libhipcxx-$hipcxx_revision"
catch2="$deps_dir/Catch2-$catch_revision"
cpm="$deps_dir/CPM_0.40.2.cmake"
fetch_source ROCm-DS/ROCmDS-CMake "$rapids_revision" "${rapids_cmake%/rapids-cmake}" rapids-cmake/rapids-cmake.cmake
fetch_source ROCm/libhipcxx "$hipcxx_revision" "$hipcxx" CMakeLists.txt
fetch_source catchorg/Catch2 "$catch_revision" "$catch2" CMakeLists.txt
if [[ ! -s "$cpm" ]]; then
  download https://github.com/cpm-cmake/CPM.cmake/releases/download/v0.40.2/CPM.cmake "$cpm.tmp"
  mv -- "$cpm.tmp" "$cpm"
fi
printf '%s  %s\n' c8cdc32c03816538ce22781ed72964dc864b2a34a310d3b7104812a5ca2d835d "$cpm" | sha256sum --check

cmake -S "$source_dir" -B "$build_dir" -G Ninja \
  -D CMAKE_BUILD_TYPE=Release \
  -D CMAKE_CXX_COMPILER="$compiler" -D CMAKE_HIP_COMPILER="$compiler" \
  -D CMAKE_HIP_COMPILER_ROCM_ROOT="$dtk" -D CMAKE_HIP_ARCHITECTURES="$arch" \
  -D CMAKE_CXX_STANDARD=20 -D CMAKE_HIP_STANDARD=20 \
  -D "CMAKE_PREFIX_PATH=$dtk;$dtk/hip" -D CMAKE_FIND_NO_INSTALL_PREFIX=ON \
  -D "HIP_CLANG_INCLUDE_PATH=$("$compiler" -print-resource-dir)/include" \
  -D CMAKE_TRY_COMPILE_PLATFORM_VARIABLES=HIP_CLANG_INCLUDE_PATH \
  -D "CMAKE_HIP_FLAGS=--rocm-path=$dtk --hip-path=$dtk/hip -include hip/hip_runtime.h -mcode-object-version=5" \
  -D RAPIDS_CMAKE_MODULE_PATH="$rapids_cmake" -D "rapids-cmake-dir=$rapids_cmake" \
  -D CPM_DOWNLOAD_LOCATION="$cpm" -D CPM_libhipcxx_SOURCE="$hipcxx" -D CPM_Catch2_SOURCE="$catch2" \
  -D BUILD_TESTS=ON -D BUILD_BENCHMARKS=OFF -D BUILD_EXAMPLES=OFF \
  -D INSTALL_CUCO=OFF -D CUCO_DOWNLOAD_ROARING_TESTDATA=ON \
  2>&1 | tee "$build_dir/configure.log"

cmake --build "$build_dir" --parallel "${JOBS:-8}" 2>&1 | tee "$build_dir/build.log"

# Header checks alone must not make an empty Catch2 suite appear to pass.
inventory=$(LC_ALL=C ctest --test-dir "$build_dir" -N --exclude-regex '^cuco_header_')
if ! grep -Eq '^Total Tests: [1-9][0-9]*$' <<< "$inventory"; then
  printf '%s\n' "$inventory" 'No Catch2 correctness tests were discovered.' >&2
  exit 1
fi
ctest --test-dir "$build_dir" --parallel 1 --timeout 180 --no-tests=error \
  --output-on-failure --output-junit "$build_dir/ctest.xml" 2>&1 | tee "$build_dir/ctest.log"
