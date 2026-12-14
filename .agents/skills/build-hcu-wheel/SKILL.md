---
name: build-hcu-wheel
description: Build and install hipCollections-das for HCU with AICC, or reproduce its PR build and CTest checks. This repository installs headers and builds benchmarks; it does not produce a wheel.
---

# Build hipCollections for HCU

Use `ci/build-install-hcu.sh` as the build entry point. Run it from the repository root in the DTK 26.10 Rocky Linux 8.6 image with AICC 2.0.0 installed at `/opt/dtk`.

```bash
TARGET_ARCH='gfx938;gfx936' bash ci/build-install-hcu.sh "$PWD"
```

The script downloads pinned CMake dependencies, builds the benchmarks and `STATIC_MAP_HOST_BULK_EXAMPLE` for both architectures, then installs the library under `build/aicc-gfx938-gfx936/install`. Set `BUILD_DIR`, `PREFIX`, or `JOBS` only when the build location or parallelism needs to change.

For GPU correctness tests, run `TARGET_ARCH=gfx938 bash ci/test-hcu.sh`. It writes a CTest JUnit report to `build/hcu-tests/ctest.xml`. The PR workflow builds on `hygon-build`, tests on `hygon-bw1100-1card`, and uploads the XML report.
