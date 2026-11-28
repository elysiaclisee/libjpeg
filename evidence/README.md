# Minh chứng thực nghiệm (Thành viên 1 & 2) & Tài nguyên cho Thành viên 3 & 4

Thư mục này tổng hợp các tệp **PoC**, **log ASan/Valgrind**, **bảng so sánh AFL++** và **script tái lập** cho:
- **TV1 — CVE-2021-20205** (Divide by zero / FPE tại `jmemmgr.c:457` qua `cjpeg` + Radamsa)
- **TV2 — CVE-2021-29390** (Heap buffer over-read 2 bytes tại `jdcoefct.c:594-595` qua `djpeg` + AFL++ + ASan)

---

## Danh sách PoC & Log chính (dùng cho Thành viên 3 & 4)

### 1. CVE-2021-20205 (GIF → `cjpeg`)
- **PoC tìm bởi Radamsa:** `evidence/tv1/poc_cve_2021_20205.gif` (và `evidence/tv1/radamsa_crash_timed.gif`)
- **Full ASan stack trace (2.0.90):** `evidence/tv1/cve_2021_20205_asan_full.log`
- **Kiểm chứng bản vá (2.1.0):** `evidence/tv1/cve_2021_20205_patched_2.1.0.log`
- **Kết quả đo định lượng Radamsa:** `evidence/tv1/radamsa_timed_run.log` (238 vòng lặp / 34.26 giây)
- **Kiểm chứng build ASan:** `evidence/tv1/build_verify.log`

### 2. CVE-2021-29390 (Progressive JPEG → `djpeg`)
- **PoC do AFL++ + ASan tự tìm thấy (sau 28s):** `evidence/tv2/afl_found_crash.jpg`
  - Log ASan trên `2.0.90`: `evidence/tv2/afl_found_crash_asan.log` (`READ of size 2` tại `jdcoefct.c:595`)
  - Log kiểm chứng bản vá `2.1.0`: `evidence/tv2/afl_found_crash_patched_2.1.0.log`
- **PoC tối giản (163 bytes, 4x16 Progressive):** `evidence/tv2/poc_cve_2021_29390.jpg`
  - Log ASan trên `2.0.90`: `evidence/tv2/cve_2021_29390_asan_2.0.90.log` (`READ of size 2` tại `jdcoefct.c:594`)
  - Log kiểm chứng bản vá `2.1.0`: `evidence/tv2/cve_2021_29390_patched_2.1.0.log`
  - Log Valgrind (build thường, không ASan): `evidence/tv2/cve_2021_29390_valgrind_2.0.90.log`
- **Log kiểm chứng build `build-afl` (có cả AFL++ & ASan):** `evidence/tv2/build_afl_asan_verify.log`
- **Bảng tổng hợp so sánh 3 kịch bản AFL++ (Baseline vs Progressive vs Progressive + `jpeg.dict`):** `evidence/tv2/afl_comparison_summary.log`

> **Lưu ý cho TV3 & TV4:** File `clusterfuzz-testcase-5728375846731776.txt` ở thư mục gốc kích hoạt lỗi *uninitialised value* tại `jdcoefct.c:406`, **không phải** CVE-2021-29390. Hãy dùng `evidence/tv2/afl_found_crash.jpg` hoặc `evidence/tv2/poc_cve_2021_29390.jpg` để test đúng CVE-2021-29390.

---

## Hướng dẫn nhanh cho Thành viên 3 (Valgrind) & Thành viên 4 (Kiểm chứng bản vá)

### Chạy lại môi trường Docker
```bash
docker run --privileged --security-opt seccomp=unconfined -it --rm -v "${PWD}:/workspace" -w /workspace libjpeg-turbo-fuzz:latest /bin/bash
```

### Build bản thường (không ASan, dùng cho Valgrind 3.18)
```bash
mkdir -p /workspace/libjpeg-turbo-2.0.90/build-plain && cd /workspace/libjpeg-turbo-2.0.90/build-plain
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=gcc -DCMAKE_C_FLAGS="-g -gdwarf-4 -O1" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 /workspace/libjpeg-turbo-2.0.90
make -j$(nproc)
```

### Chạy lại PoC bằng Valgrind (TV3)
```bash
# CVE-2021-20205
valgrind --leak-check=yes --track-origins=yes /workspace/libjpeg-turbo-2.0.90/build-plain/cjpeg-static -outfile /dev/null /workspace/evidence/tv1/poc_cve_2021_20205.gif

# CVE-2021-29390
valgrind --leak-check=yes --track-origins=yes /workspace/libjpeg-turbo-2.0.90/build-plain/djpeg-static -outfile /dev/null /workspace/evidence/tv2/afl_found_crash.jpg
```
