#!/bin/bash
set -e
mkdir -p /workspace/evidence/tv3 /tmp/build-asan /tmp/build-valgrind

echo "[1/4] Build ASan & Valgrind targets..."
cd /tmp/build-asan && cmake -G"Unix Makefiles" -DWITH_SIMD=0 -DCMAKE_C_FLAGS="-fsanitize=address -g -fno-omit-frame-pointer" /workspace/libjpeg-turbo-2.0.90 && make -j$(nproc)
cd /tmp/build-valgrind && cmake -G"Unix Makefiles" -DWITH_SIMD=0 -DCMAKE_C_FLAGS="-gdwarf-4 -O0" /workspace/libjpeg-turbo-2.0.90 && make -j$(nproc)

clang -fsanitize=address -g -fno-omit-frame-pointer -I/workspace/libjpeg-turbo-2.0.90 /workspace/harness_cve_2021_46822.c /tmp/build-asan/libturbojpeg.a /tmp/build-asan/libjpeg.a -o /tmp/harness_asan
clang -gdwarf-4 -O0 -I/workspace/libjpeg-turbo-2.0.90 /workspace/harness_cve_2021_46822.c /tmp/build-valgrind/libturbojpeg.a /tmp/build-valgrind/libjpeg.a -o /tmp/harness_valgrind

echo "[2/4] Verify CLI limitation (cjpeg)..."
(
  nm -C /tmp/build-asan/cjpeg | grep tjLoadImage || echo "Khong tim thay tjLoadImage trong binary cjpeg"
  /tmp/build-asan/cjpeg /workspace/crashes/poc_cve_2021_46822_16bit.ppm > /dev/null && echo "cjpeg chay xong KHONG CRASH"
) > /workspace/evidence/tv3/cli_limit_verify.log 2>&1

echo "[3/4] Verify Heap Overflow via ASan & Valgrind..."
/tmp/harness_asan /workspace/crashes/poc_cve_2021_46822_16bit.ppm > /workspace/evidence/tv3/cve_2021_46822_asan_full.log 2>&1 || true
valgrind --tool=memcheck --leak-check=full /tmp/harness_valgrind /workspace/crashes/poc_cve_2021_46822_16bit.ppm > /workspace/evidence/tv3/cve_2021_46822_valgrind.log 2>&1 || true

echo "[4/4] Benchmark Performance (Native vs ASan vs Valgrind)..."
python3 -c '
with open("/tmp/valid_1024.ppm", "wb") as f:
    f.write(b"P6\n1024 1024\n255\n" + b"\x80\x80\x80" * (1024 * 1024))
'
(
  echo "=== 1. NATIVE ===" && /usr/bin/time -v /tmp/harness_valgrind /tmp/valid_1024.ppm 2>&1 | grep -E "Elapsed|Maximum resident"
  echo "=== 2. ASAN ===" && /usr/bin/time -v /tmp/harness_asan /tmp/valid_1024.ppm 2>&1 | grep -E "Elapsed|Maximum resident"
  echo "=== 3. VALGRIND ===" && /usr/bin/time -v valgrind --tool=memcheck /tmp/harness_valgrind /tmp/valid_1024.ppm 2>&1 | grep -E "Elapsed|Maximum resident"
) > /workspace/evidence/tv3/perf_benchmark.log 2>&1
