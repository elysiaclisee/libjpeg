# Architecture Summary — `Libjpeg` (`libjpeg-turbo` 2.0.90 & 2.1.0)

## 1. Product, Principals, Normal Authority, and Protected Resources
- **Product**: Native C/ASM JPEG image codec library (`libjpeg` and `libturbojpeg`), CLI utilities (`cjpeg`, `djpeg`, `jpegtran`, `rdjpgcom`, `wrjpgcom`, `tjbench`, `tjexample`), and optional Java JNI bindings (`turbojpeg-jni.c`, `java/org/libjpegturbo/turbojpeg/*`). This workspace (`d:/Libjpeg`) contains both `libjpeg-turbo-2.0.90` (2.1 beta1) and `libjpeg-turbo-2.1.0` (patched release), plus a Dockerized research/fuzzing setup (`Dockerfile`, `build_asan.sh`, `run_fuzz.ps1`).
- **Principals**:
  - *Lower-trust principals*: Untrusted producers of JPEG bitstreams (baseline/progressive/arithmetic, markers, ICC/EXIF/COM), uncompressed/indexed images (BMP, GIF, PPM/PGM, Targa), auxiliary files (scan scripts, quant tables, colormaps, comment files), or caller-supplied API/JNI parameters and environment variables (`JPEGMEM`, `TJ_*`, `JSIMD_*`, JVM `turbojpeg.*`).
  - *Higher-trust principals*: Host applications/services linking `libjpeg`/`libturbojpeg`, JVM runtimes loading `turbojpeg-jni`, and local operators running CLIs.
- **Protected resources**: Host process memory integrity and confidentiality (no OOB read/write, UAF, or uninitialized heap disclosure), process availability (no reachable crashes/FPEs or unbounded CPU/RAM amplification from small untrusted files), and CLI/caller resource quotas (`-maxmemory`, `-maxscans`, `TJFLAG_LIMITSCANS`, `-strict`).

## 2. Comparable-Software Baseline
- Upstream **IJG `libjpeg` (v6b/v7/v8/v9)** and Rec. ITU-T T.81 (ISO/IEC 10918-1) define the ABI and format baseline (`libjpeg-turbo-2.1.0/README.md:19-24,120-234`). Like IJG `libjpeg`, `libjpeg-turbo` assumes callers configure `max_memory_to_use` and error handlers (`error_exit`), while `libjpeg-turbo` explicitly adds DoS mitigations (`-maxscans`, `-strict`, `TJFLAG_LIMITSCANS`) to counter progressive JPEG scan amplification.

## 3. Tech Stack, Deployment Paths, and Offline Build/Test Limits
- **Stack**: C99 core libraries & CLIs, NASM x86/x86-64 assembly, ARM NEON / MIPS / PowerPC SIMD, optional C++ libFuzzer targets (`2.1.0/fuzz/`), optional Java/JNI wrapper, CMake/CTest build system.
- **Deployment paths**: Static/shared native libraries (`libjpeg`, `libturbojpeg`), standalone CLI binaries, JVM JNI library (`turbojpeg.jar`). Zero HTTP server, network socket, cache, RPC, IPC, or authentication code exists in the repository.
- **Offline execution**: Host Windows lacks `cmake`/`clang`/`nasm`. Existing local Docker image `libjpeg-turbo-fuzz:latest` (Ubuntu 22.04) provides `clang 14`, `gcc`, `cmake`, `nasm`, `valgrind 3.18.1`, `afl++`, `gdb`, and `python3` offline. Verified locked-down sandbox works with `--network none --read-only --cap-drop ALL --security-opt no-new-privileges:true --memory 512m --cpus 2 --pids-limit 64`, RO source mount, scratch-only writes, and `env -i`. Note: `clang 14` MSan fails to mmap shadow memory on this WSL2 kernel; **Valgrind Memcheck (`--track-origins=yes`)** is used for uninitialized-memory checks instead. ARM64 cross-compiler/QEMU is unavailable locally.

## 4. Entry Surfaces and Source-to-Sink Paths
- **JPEG Decompression**: `jdmarker.c:read_markers` -> `jdinput.c:initial_setup` -> `jdmaster.c` -> entropy (`jdhuff.c`, `jdphuff.c`, `jdarith.c`) -> `jdcoefct.c` (block smoothing/IDCT) -> `jdapistd.c` (`jpeg_read_scanlines`, `jpeg_crop_scanline`, `jpeg_skip_scanlines`) -> writers (`wrbmp`, `wrgif`, `wrppm`, `wrtarga`) or TurboJPEG (`tjDecompress2`, `tjDecompressToYUV2/Planes`).
- **Image Reading & Compression**: `cjpeg.c` / `tjLoadImage` -> `rdbmp.c`, `rdgif.c`, `rdppm.c`, `rdtarga.c`, `rdswitch.c` -> `jcmaster.c` -> `jchuff.c`/`jcphuff.c`/`jcarith.c`/`jcphuff-sse2.asm` -> `jdatadst.c`/`jdatadst-tj.c`.
- **Lossless Transform & Markers**: `jpegtran.c` / `tjTransform` -> `jdtrans.c` -> `transupp.c` -> `jctrans.c`; standalone `rdjpgcom.c` / `wrjpgcom.c`; `djpeg -map` -> `rdcolmap.c`.
- **Java JNI FFI**: `turbojpeg-jni.c` wraps `tjCompress*`, `tjDecompress*`, `tjEncodeYUV*`, `tjDecodeYUV*`, `tjTransform` (+ `JNICustomFilter` callback).

## 5. Trust Boundaries and Strongest Source-Visible Controls
- **JPEG Structural Bounds**: `JPEG_MAX_DIMENSION=65500` (`jmorecfg.h:161`), `MAX_COMPONENTS=10`, `MAX_ALLOC_CHUNK=1e9` (`jmemsys.h:62`).
- **Opt-in Resource Controls (default OFF)**: `max_memory_to_use` (`jmemnobs.c:108`, enforced only in `realize_virt_arrays`), `-maxscans` (`cdjpeg.c:33-41`, disabled when `trace_level != 0`), `TJFLAG_LIMITSCANS` (`2.1.0` `turbojpeg.c:121-139`, caps at 500 scans), `-strict`/`TJFLAG_STOPONWARNING`.
- **Error Recovery**: `libjpeg` defaults to `exit(EXIT_FAILURE)`; `turbojpeg.c` uses `setjmp`/`longjmp` + `jpeg_abort_*`.
- **JNI Boundary**: `GetArrayLength` checks and `GetPrimitiveArrayCritical`/`ReleasePrimitiveArrayCritical` in `turbojpeg-jni.c`.

## 6. Repository-Relative Starting Paths
- Core decoder/encoder: `libjpeg-turbo-{2.0.90,2.1.0}/{jdmarker.c,jdinput.c,jdcoefct.c,jdhuff.c,jdhuff.h,jdphuff.c,jdarith.c,jdapistd.c,jdicc.c,jmemmgr.c,jmemnobs.c,jchuff.c,jcphuff.c,simd/x86_64/jcphuff-sse2.asm}`
- Readers/CLIs: `libjpeg-turbo-{2.0.90,2.1.0}/{cjpeg.c,djpeg.c,jpegtran.c,cdjpeg.c,rdbmp.c,rdgif.c,rdppm.c,rdtarga.c,rdcolmap.c,rdswitch.c,transupp.c}`
- TurboJPEG & JNI: `libjpeg-turbo-{2.0.90,2.1.0}/{turbojpeg.c,turbojpeg.h,turbojpeg-jni.c,jdatadst-tj.c,jdatasrc-tj.c}`

## 7. Prior Coverage Gaps and Exclusions
- No prior `security-audit-skill` ledgers exist.
- **Explicit user exclusions (skip)**: `CVE-2021-20205` (`rdgif.c` width=0 FPE), `CVE-2021-29390` (`jdcoefct.c` component width<=8 OOB read), `CVE-2021-46822` (`rdppm.c` 16-bit PPM/PGM mismatched `tjLoadImage` OOB).
- **13-item verification scope**: Verify remaining 10 items (#2, #5, #6, #9, #10, #11, #12, #13, #14, #15) between `2.0.90` and `2.1.0`, skip invalid/unsupported items immediately, and hunt newly discovered vulnerabilities across both versions.

## 8. Companion Selection Summary
- **Selected**:
  - `MEMORY-SAFETY-AND-BINARY.md` — Required by C/ASM image parsers/decoders (`libjpeg`, `libturbojpeg`, readers/writers, SIMD) and C/Java JNI FFI boundary (`turbojpeg-jni.c`).
  - `RESOURCE-EXHAUSTION-AND-AVAILABILITY.md` — Required by untrusted-input CPU/RAM amplification surfaces (progressive multi-scan DoS, marker list growth, `-maxscans`/`-maxmemory` bypasses, large image allocations).
- **Excluded**:
  - `WEB-PROTOCOL-AND-AUTH.md` — Zero HTTP, web, cache, session, or authentication code exists in the repository.
  - All other companions (`AI-AND-LLM.md`, `CLIENT-SIDE.md`, `CLOUD-AND-DEPLOYMENT.md`, `PROTOCOLS-RPC-AND-MESSAGING.md`, `DATA-ISOLATION-AND-LIFECYCLE.md`, `DESKTOP-MOBILE-AND-LOCAL-IPC.md`, `SUPPLY-CHAIN-AND-RELEASE.md`) — No matching runtime boundaries in source.
