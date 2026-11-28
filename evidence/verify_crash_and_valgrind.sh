#!/usr/bin/env bash
set -u

echo "=== [1] INSPECT AFL++-FOUND CRASH ==="
CRASH=$(ls /workspace/evidence/tv2/afl_exp_prog_dict/default/crashes/id:* 2>/dev/null | head -n 1)
echo "Crash file: $CRASH"
if [ -n "$CRASH" ]; then
  cp "$CRASH" /workspace/evidence/tv2/afl_found_crash.jpg
  {
    echo "AFL++ discovered crash: $(basename "$CRASH")"
    echo "$ /workspace/libjpeg-turbo-2.0.90/build-asan/djpeg -debug -outfile /dev/null /workspace/evidence/tv2/afl_found_crash.jpg"
    ASAN_OPTIONS=detect_leaks=0 /workspace/libjpeg-turbo-2.0.90/build-asan/djpeg -debug -outfile /dev/null /workspace/evidence/tv2/afl_found_crash.jpg 2>&1
    echo "Exit code: $?"
  } | tee /workspace/evidence/tv2/afl_found_crash_asan.log

  {
    echo "$ /workspace/libjpeg-turbo-2.1.0/build-asan/djpeg -debug -outfile /dev/null /workspace/evidence/tv2/afl_found_crash.jpg"
    ASAN_OPTIONS=detect_leaks=0 /workspace/libjpeg-turbo-2.1.0/build-asan/djpeg -debug -outfile /dev/null /workspace/evidence/tv2/afl_found_crash.jpg 2>&1
    echo "Exit code: $?"
  } | tee /workspace/evidence/tv2/afl_found_crash_patched_2.1.0.log
fi

echo ""
echo "=== [2] REBUILD build-plain WITH GCC -gdwarf-4 FOR VALGRIND 3.18 ==="
rm -rf /workspace/libjpeg-turbo-2.0.90/build-plain
mkdir -p /workspace/libjpeg-turbo-2.0.90/build-plain
cd /workspace/libjpeg-turbo-2.0.90/build-plain
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=gcc -DCMAKE_C_FLAGS="-g -gdwarf-4 -O1" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 /workspace/libjpeg-turbo-2.0.90 >/dev/null
make -j"$(nproc)" >/dev/null
ln -sf djpeg-static djpeg
ln -sf cjpeg-static cjpeg

echo ""
echo "=== [3] VALGRIND ON CVE-2021-29390 POC ==="
{
  echo "$ valgrind --leak-check=yes --track-origins=yes /workspace/libjpeg-turbo-2.0.90/build-plain/djpeg -outfile /dev/null /workspace/evidence/tv2/poc_cve_2021_29390.jpg"
  valgrind --leak-check=yes --track-origins=yes /workspace/libjpeg-turbo-2.0.90/build-plain/djpeg -outfile /dev/null /workspace/evidence/tv2/poc_cve_2021_29390.jpg 2>&1
  echo "Exit code: $?"
} | tee /workspace/evidence/tv2/cve_2021_29390_valgrind_2.0.90.log
