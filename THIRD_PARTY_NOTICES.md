# Third-Party Notices

The upstream project attribution and license notices are in [NOTICE.txt](NOTICE.txt).
The following revisions document changes adapted from NVIDIA cuCollections and ROCm hipCollections.
They are covered by the [Apache License 2.0](LICENSE.TXT).

| Upstream revision | Local source | Adaptation |
| --- | --- | --- |
| [NVIDIA/cuCollections `9715bc5f38a6`](https://github.com/NVIDIA/cuCollections/commit/9715bc5f38a6e0b41cce456a86b4c6d12fb3f2a1) | `include/cuco/sectorized_bloom_filter_policy.cuh` | The upstream parametric sectorized Bloom filter is the reference for the HCU sectorized fingerprint policy. The local implementation supports separate HCU layouts for insertion and lookup. |
| [NVIDIA/cuCollections `e41c68511ad4`](https://github.com/NVIDIA/cuCollections/commit/e41c68511ad4d83d04492cacae974bdbaf7592df) | `tests/utility/ref_rebind_test.cu` and the static table reference implementations | The erased-sentinel rebind fix and regression tests were adapted to the HIP APIs and the static table variants in this repository. |
| [ROCm/hipCollections `95578ff691c8`](https://github.com/ROCm/hipCollections/blob/95578ff691c8387cb2245599b8319bdfdba9bbd5/include/cuco/dynamic_map.cuh) | `include/cuco/experimental/dynamic_map.cuh` | The experimental dynamic map retains portions of the original API and adds HCU single-table rehash and bulk operations. |
