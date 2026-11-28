#!/usr/bin/env bash
set -u

mkdir -p /workspace/evidence/tv1 /workspace/evidence/tv2

echo "=== [1] VERIFY TV1 BUILD-ASAN BINARIES ===" | tee /workspace/evidence/tv1/build_verify.log
for ver in 2.0.90 2.1.0; do
  echo "--- libjpeg-turbo-${ver}/build-asan ---" | tee -a /workspace/evidence/tv1/build_verify.log
  ls -la /workspace/libjpeg-turbo-${ver}/build-asan/cjpeg* /workspace/libjpeg-turbo-${ver}/build-asan/djpeg* 2>&1 | tee -a /workspace/evidence/tv1/build_verify.log
  /workspace/libjpeg-turbo-${ver}/build-asan/cjpeg -version 2>&1 | head -n 3 | tee -a /workspace/evidence/tv1/build_verify.log
  echo -n "ASan symbol (__asan_init) in cjpeg-static: " | tee -a /workspace/evidence/tv1/build_verify.log
  nm /workspace/libjpeg-turbo-${ver}/build-asan/cjpeg-static 2>/dev/null | grep -m1 "__asan_init" | tee -a /workspace/evidence/tv1/build_verify.log
done

echo ""
echo "=== [2] TV1: FULL ASAN STACK TRACE FOR CVE-2021-20205 (2.0.90) ==="
{
  echo "$ /workspace/libjpeg-turbo-2.0.90/build-asan/cjpeg -outfile /dev/null /workspace/crashes/crash_1794059306.gif"
  ASAN_OPTIONS=detect_leaks=0 /workspace/libjpeg-turbo-2.0.90/build-asan/cjpeg -outfile /dev/null /workspace/crashes/crash_1794059306.gif 2>&1
  echo "Exit code: $?"
} | tee /workspace/evidence/tv1/cve_2021_20205_asan_full.log

echo ""
echo "=== [3] TV1: VERIFY PATCHED 2.1.0 ON SAME POC ==="
{
  echo "$ /workspace/libjpeg-turbo-2.1.0/build-asan/cjpeg -outfile /dev/null /workspace/crashes/crash_1794059306.gif"
  ASAN_OPTIONS=detect_leaks=0 /workspace/libjpeg-turbo-2.1.0/build-asan/cjpeg -outfile /dev/null /workspace/crashes/crash_1794059306.gif 2>&1
  echo "Exit code: $?"
} | tee /workspace/evidence/tv1/cve_2021_20205_patched_2.1.0.log

echo ""
echo "=== [4] TV1: TIMED RADAMSA RUN WITH ITERATION COUNTER ==="
{
  echo "Starting timed Radamsa fuzzing on /workspace/seeds/sample.gif -> cjpeg (2.0.90 + ASan)"
  start_ns=$(date +%s%N)
  count=0
  found=0
  while [ $count -lt 5000 ]; do
    count=$((count + 1))
    radamsa /workspace/seeds/sample.gif > /tmp/mutated_timed.gif
    out=$(ASAN_OPTIONS=detect_leaks=0 /workspace/libjpeg-turbo-2.0.90/build-asan/cjpeg -outfile /dev/null /tmp/mutated_timed.gif 2>&1)
    rc=$?
    if echo "$out" | grep -qE "AddressSanitizer: FPE|Floating point exception"; then
      end_ns=$(date +%s%N)
      elapsed_ms=$(( (end_ns - start_ns) / 1000000 ))
      cp /tmp/mutated_timed.gif /workspace/evidence/tv1/radamsa_crash_timed.gif
      echo "[!] CRASH FOUND!"
      echo "Iterations: ${count}"
      echo "Elapsed time: ${elapsed_ms} ms"
      echo "Exit code: ${rc}"
      echo "--- Full ASan Output ---"
      echo "$out"
      found=1
      break
    fi
  done
  if [ $found -eq 0 ]; then
    echo "No crash found within 5000 iterations."
  fi
} | tee /workspace/evidence/tv1/radamsa_timed_run.log

echo ""
echo "=== [5] CHECK AFL++ INSTALLATION ==="
if ! command -v afl-clang-fast >/dev/null 2>&1; then
  echo "[*] afl-clang-fast not found in image, installing afl++..."
  apt-get update -qq && apt-get install -y -qq afl++ >/dev/null
fi
afl-clang-fast --version | head -n 2

echo ""
echo "=== [6] TV2: REBUILD build-afl WITH AFL_USE_ASAN=1 ==="
{
  rm -rf /workspace/libjpeg-turbo-2.0.90/build-afl
  mkdir -p /workspace/libjpeg-turbo-2.0.90/build-afl
  cd /workspace/libjpeg-turbo-2.0.90/build-afl
  AFL_USE_ASAN=1 CC=afl-clang-fast CXX=afl-clang-fast++ cmake -G "Unix Makefiles" \
    -DCMAKE_BUILD_TYPE=Debug \
    -DENABLE_SHARED=OFF \
    -DENABLE_STATIC=ON \
    -DWITH_SIMD=0 \
    /workspace/libjpeg-turbo-2.0.90
  AFL_USE_ASAN=1 make -j"$(nproc)"
  ln -sf cjpeg-static cjpeg
  ln -sf djpeg-static djpeg
  echo "--- Verify instrumentation in build-afl/djpeg-static ---"
  ls -la djpeg* cjpeg*
  echo -n "ASan symbol: "
  nm djpeg-static | grep -m1 "__asan_init"
  echo -n "AFL symbol:  "
  nm djpeg-static | grep -m1 "__afl_area_ptr"
} | tee /workspace/evidence/tv2/build_afl_asan_verify.log

echo ""
echo "=== [7] BUILD PLAIN (NO ASAN) FOR VALGRIND VERIFICATION ==="
mkdir -p /workspace/libjpeg-turbo-2.0.90/build-plain
cd /workspace/libjpeg-turbo-2.0.90/build-plain
cmake -G "Unix Makefiles" \
  -DCMAKE_C_COMPILER=clang \
  -DCMAKE_C_FLAGS="-g -O1" \
  -DENABLE_SHARED=OFF \
  -DENABLE_STATIC=ON \
  -DWITH_SIMD=0 \
  /workspace/libjpeg-turbo-2.0.90 >/dev/null
make -j"$(nproc)" >/dev/null
ln -sf cjpeg-static cjpeg
ln -sf djpeg-static djpeg
echo "[+] build-plain ready."
