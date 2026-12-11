#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0

set -euo pipefail
dtk=${DTK:-/opt/dtk}
directory=$(mktemp -d)
trap 'rm -rf -- "$directory"' EXIT
curl --fail --location --silent --show-error --retry 3 \
  --output "$directory/hcu_llvm_installer.sh" \
  http://42.228.13.241:18000/ai_cc/Nightly/hcu_llvm_installer.sh
(
  cd "$directory"
  bash hcu_llvm_installer.sh --dtk dtk2610 --dtk-dir "$dtk"
)
grep -Eq '^完整版本: +2[.]0[.]0\+dtk2610[.]' "$dtk/hcu_llvm.info"
