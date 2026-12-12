# Security Analysis of `libjpeg-turbo` (v2.0.90 vs. v2.1.0)

Security evaluation, vulnerability discovery, and multi-tool analysis benchmark on **`libjpeg-turbo`** (baseline **2.0.90** and **2.1.0**), covering CLI utilities (`cjpeg`, `djpeg`, `jpegtran`), core `libjpeg` APIs, high-level `TurboJPEG` APIs, custom memory management (`JPOOL_IMAGE`), and resource-limit enforcement.

---

## Course & Team Information

- **University:** Hanoi University of Science and Technology (HUST) — School of Information and Communications Technology (SOICT)
- **Subject:** Software Security (`IT4508E`) — Class `175889`
- **Supervisor:** Dr. Trần Văn Đặng

| Member | Student ID |
| :--- | :--- |
| Nguyễn Minh Hằng | `202416792` |
| Đặng Thuỳ Minh | `202416808` |
| Nguyễn Khánh Linh | `202416805` |
| Nguyễn Hiền Thục | `202416830` |

---

## Analysis Toolchain

| Role | Tools | Purpose in Study |
| :--- | :--- | :--- |
| **Static Finders** | `Cppcheck 2.7`, `Clang Static Analyzer`, `GCC -fanalyzer`, `ESBMC v8.8` | Source scanning, dataflow/symbolic checks, and bounded model checking (`Bitwuzla 0.9.0`) |
| **Dynamic Finders** | `AFL++` (`afl-clang-fast` + `jpeg.dict`), `Radamsa`, CLI flag matrices, C API harnesses | Coverage-guided & black-box input generation + targeted API/CLI reachability |
| **Runtime Oracles** | `ASan`, `UBSan`, `Valgrind Memcheck` (`--track-origins=yes`), `JPOOL_IMAGE` slab checkpoints, Timeout / `Max RSS` monitors | Fail-fast heap OOB detection, C UB checks, bit-level uninit audits, intra-slab overwrites, and DoS measurement |

---

## Repository Structure

```text
.
├── bugs/                              # All 28 bugs as standalone C harnesses & code-named logs
│   ├── Makefile                       # Compiles all 28 C harnesses (VER=2.0.90 / 2.1.0, MODE=asan / plain)
│   ├── 01_memory_corruption/          # M1–M11 (harnesses/ + logs/)
│   ├── 02_uninitialized_reads/        # U1–U4  (harnesses/ + logs/)
│   ├── 03_arithmetic_errors/          # A1–A7  (harnesses/ + logs/)
│   └── 04_resource_limit_bypass/      # R1–R6  (harnesses/ + logs/)
├── evidence/                          # Fuzzing, static benchmark, and overhead logs/scripts
│   ├── bench/                         # Native vs. ASan vs. Valgrind wall-time & Max RSS benchmarks
│   ├── static/                        # Cppcheck, Clang SA, GCC -fanalyzer, ESBMC logs + TP cross-check
│   ├── tv1/                           # Radamsa & seed minimalism (35 B vs. 5,462 B GIF) logs
│   └── tv2/                           # AFL++ 60s & 30-min campaign logs and minimized PoCs
├── seeds/, seeds_baseline/, seeds_jpeg/ # Baseline/Progressive JPEG and GIF test seeds
├── libjpeg-turbo-2.0.90/              # Vulnerable baseline source tree
├── libjpeg-turbo-2.1.0/               # Upstream 2.1.0 source tree (with ASan build & patch verification)
├── Dockerfile                         # Reproducible Ubuntu 22.04 container image
├── build_asan.sh                      # ASan + -DWITH_SIMD=0 static build helper
├── jpeg.dict                          # 40-token JPEG marker dictionary for AFL++
└── run_fuzz.ps1                       # Windows PowerShell launcher for Docker
```

---

## Summary of 28 Confirmed Bugs

### 1. Memory Corruption & Out-of-Bounds Access (`bugs/01_memory_corruption/`)
| Code | Severity | Bug Summary | Primary Oracle |
| :--- | :--- | :--- | :--- |
| `M1` | High | **CVE-2021-29390**: 2-byte heap OOB read in `decompress_smooth_data()` (`jdcoefct.c:595`) when `width <= 8` | ASan, Valgrind |
| `M2` | High | **CVE-2021-46822**: Heap overflow in `get_word_rgb_row()` (`rdppm.c:540`) loading 16-bit PPM as `TJPF_GRAY` | ASan, Valgrind |
| `M3` | High | `jdcol565.c` `num_cols` underflow on unaligned `1x4` `JCS_RGB565` decode | ASan |
| `M4` | High | `tjDecompressToYUV2()` writes unscaled YUV plane size into scaled buffer | ASan |
| `M5` | High | `merged_2v_upsample()` (`jdmerge.c:549`) uses stale `out_row_width` after `jpeg_crop_scanline()` | ASan |
| `M6` | High | 32-bit unsigned wraparound in `djpeg -crop` / `jpeg_crop_scanline()` writes OOB at `jdsample.c:395` | ASan |
| `M7` | High | Struct type confusion in `jpeg_crop_scanline()` overwrites 36 B inside `JPOOL_IMAGE` slab | Slab Checkpoint |
| `M8` | High | `do_crop_ext_flat()` OOB read & `do_crop_ext_reflect()` infinite loop (`transupp.c`) on narrow crops | ASan, Timeout |
| `M9` | High | Heap OOB read & `bytes_in_buffer` underflow in `HUFF_DECODE_FAST` (`2.0.90` `jdhuff.h:237`) | ASan |
| `M10` | High | Double-free in `TurboJPEG` `bailout:` (`2.0.90` `turbojpeg.c`) skipping `term_destination()` after `realloc` | ASan |
| `M11` | Medium | Unvalidated `t[i].op` OOB static array read on `xformtypes[8]` in `tjTransform()` | UBSan, ESBMC |

### 2. Uninitialized Memory Reads (`bugs/02_uninitialized_reads/`)
| Code | Severity | Bug Summary | Primary Oracle |
| :--- | :--- | :--- | :--- |
| `U1` | Medium | `JCS_RGB565` + `quantize_colors` writes 2 B/px into 3 B/px buffer (1-pass uninit read; 2-pass `c_scales[-1]` OOB) | Valgrind / UBSan |
| `U2` | Medium | `buffered_image` progressive mode skips `access_rows` advance at `output_iMCU_row == 1` (`jdcoefct.c`) | Valgrind |
| `U3` | Medium | Uninitialized `prev_coef_bits_latch` during first scan in `2.0.90` (`jdcoefct.c`) | Valgrind |
| `U4` | Medium | Uninitialized `rescale[]` lookup in `2.0.90` `rdppm.c` when pixel value exceeds `maxval` | Valgrind |

### 3. Arithmetic & Integer Overflow Errors (`bugs/03_arithmetic_errors/`)
| Code | Severity | Bug Summary | Primary Oracle |
| :--- | :--- | :--- | :--- |
| `A1` | Medium | **CVE-2021-20205**: Zero-width GIF triggers integer divide-by-zero (`jmemmgr.c:457` / `rdgif.c:504`) in `2.0.90` | ASan (FPE), UBSan |
| `A2` | Medium | Vertical `last_iMCU_row - 1` unsigned underflow on height `<= 8` DC-only progressive JPEG (`jdcoefct.c`) | Functional Exit |
| `A3` | Medium | `jpeg_skip_scanlines(UINT_MAX)` unsigned wraparound triggers infinite loop (`jdapistd.c`) | Timeout (`SIGALRM`) |
| `A4` | Medium | `tjBufSize(65536, 65536, TJSAMP_444)` signed 32-bit multiplication overflow (`turbojpeg.c:536`) | UBSan, ESBMC |
| `A5` | Medium | `tjEncodeYUV*` `strides[0] * ph0` signed 32-bit overflow (`turbojpeg.c:942`) | UBSan |
| `A6` | Low | `rdswitch.c:67` signed `long` overflow (`val *= 10`) on oversized `-scans` integers | UBSan |
| `A7` | Low | `rdbmp.c` `biWidth * 3` signed 32-bit overflow in `2.0.90` BMP header parsing | UBSan |

### 4. Resource Limit Bypasses & Denial of Service (`bugs/04_resource_limit_bypass/`)
| Code | Severity | Bug Summary | Primary Oracle |
| :--- | :--- | :--- | :--- |
| `R1` | Medium | `djpeg -verbose` clears `cinfo->progress`, silently disabling `-maxscans` (`cdjpeg.c:67`) | CLI Differential |
| `R2` | Medium | `jpegtran -drop` bypasses `-maxscans` enforcement on the dropped source file | CLI Differential |
| `R3` | Medium | `save_marker()` appends in $O(N^2)$ time and bypasses `max_memory_to_use` (`-maxmemory`) | CPU / RSS Monitor |
| `R4` | Medium | Negative `max_memory_to_use` wraps to `18.4 EB` (`SIZE_MAX` range) in `jpeg_mem_available()` | Allocator State Check |
| `R5` | Medium | `TJFLAG_LIMITSCANS` absent in `2.0.90` TurboJPEG API (added in `2.1.0` to cap `>500` scans) | API Differential |
| `R6` | Low | `djpeg -memsrc` loads entire input buffer into heap outside `-maxmemory` accounting | Max RSS Monitor |

---

## Quick Start

### 1. Build and Enter the Docker Container
```bash
docker build -t libjpeg-turbo-fuzz:latest .
docker run --cap-add=SYS_PTRACE --security-opt seccomp=unconfined -it --rm -v "${PWD}:/workspace" -w /workspace libjpeg-turbo-fuzz:latest /bin/bash
```
On Windows PowerShell:
```powershell
.\run_fuzz.ps1
```

### 2. Compile All 28 Standalone C Harnesses
Inside `/workspace` inside the container:
```bash
# Compile against libjpeg-turbo 2.0.90 (ASan + UBSan)
make -C /workspace/bugs VER=2.0.90 MODE=asan all

# Compile against libjpeg-turbo 2.1.0 (ASan + UBSan)
make -C /workspace/bugs VER=2.1.0 MODE=asan all

# Compile plain debug binaries for Valgrind Memcheck (MODE=plain)
make -C /workspace/bugs VER=2.0.90 MODE=plain all
```
Compiled binaries are placed in `bugs/bin/<VER>-<MODE>/`.

### 3. Run Individual Harnesses Directly (No Shell Scripts Needed)
```bash
ASAN_OPTIONS=detect_leaks=0 /workspace/bugs/bin/2.0.90-asan/M2_cve_2021_46822_rdppm_overflow
ASAN_OPTIONS=detect_leaks=0 /workspace/bugs/bin/2.1.0-asan/M4_tjDecompressToYUV2_oob
ASAN_OPTIONS=detect_leaks=0 /workspace/bugs/bin/2.1.0-asan/A4_tjBufSize_int32_overflow
ASAN_OPTIONS=detect_leaks=0 /workspace/bugs/bin/2.0.90-asan/R4_jmemmgr_negative_maxmemory
```
