#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail
dtk=${DTK:-/opt/dtk}
directory=$(mktemp -d)
trap 'rm -rf -- "$directory"' EXIT
version=2.0.0+dtk2610.2612111548.gdeb28c
package="dtk_llvm_aicc-${version}-x86_64.run"
curl --noproxy '*' --fail --location --silent --show-error --retry 3 \
  --output "$directory/hcu_llvm_installer.sh" \
  http://42.228.13.241:18000/ai_cc/Nightly/hcu_llvm_installer.sh
printf '%s  %s\n' \
  a15a34c77b3d5372805f99d62d4f9bbf13c9b7f1324958b2aa581eebd3e56067 \
  "$directory/hcu_llvm_installer.sh" | sha256sum --check
curl --noproxy '*' --fail --location --silent --show-error --retry 3 \
  --output "$directory/$package" \
  "http://42.228.13.241:18000/ai_cc/Nightly/${package//+/%2B}"
printf '%s  %s\n' \
  6e578c4a9b9c7541ff27e30544da25502b18e20e2096c61cb9707bb06b790ffd \
  "$directory/$package" | sha256sum --check
(
  cd "$directory"
  bash hcu_llvm_installer.sh --version "$version" --dtk-dir "$dtk"
)
grep -Eq '^完整版本: +2[.]0[.]0\+dtk2610[.]' "$dtk/hcu_llvm.info"
