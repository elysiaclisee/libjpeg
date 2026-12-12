#!/usr/bin/env bash
set -u

OUT=/workspace/evidence/tv2/afl_30min_prog_dict
LOG=/workspace/evidence/tv2/afl_30min_summary.log
mkdir -p /workspace/evidence/tv2 /tmp/afl30_build

echo "=== [1] ENSURE AFL++ IS INSTALLED ==="
if ! command -v afl-fuzz >/dev/null 2>&1 || ! command -v afl-clang-fast >/dev/null 2>&1; then
  echo "[*] Installing afl++ inside container..."
  apt-get update -qq && apt-get install -y -qq afl++ >/dev/null
fi
afl-fuzz -h | head -n 2

echo "=== [2] BUILD djpeg-static WITH AFL_USE_ASAN=1 (-DWITH_SIMD=0) ==="
if [ ! -x /tmp/afl30_build/djpeg-static ]; then
  cd /tmp/afl30_build
  AFL_USE_ASAN=1 CC=afl-clang-fast CXX=afl-clang-fast++ cmake -G "Unix Makefiles" \
    -DCMAKE_BUILD_TYPE=Debug \
    -DENABLE_SHARED=OFF \
    -DENABLE_STATIC=ON \
    -DWITH_SIMD=0 \
    /workspace/libjpeg-turbo-2.0.90 >/dev/null
  AFL_USE_ASAN=1 make -j"$(nproc)" djpeg-static >/dev/null
fi
nm /tmp/afl30_build/djpeg-static | grep -m1 "__asan_init"
nm /tmp/afl30_build/djpeg-static | grep -m1 "__afl_area_ptr"

echo "=== [3] RUN 30-MINUTE (-V 1800) AFL++ + ASAN CAMPAIGN (~900k-1M EXECUTIONS) ==="
rm -rf "$OUT" /tmp/.cur_input
export AFL_I_DONT_CARE_ABOUT_MISSING_CRASHES=1
export AFL_SKIP_CPUFREQ=1
export AFL_TMPDIR=/tmp
export ASAN_OPTIONS="abort_on_error=1:symbolize=0:detect_leaks=0"

afl-fuzz -V 1800 -m none -t 1000 \
  -i /workspace/seeds_jpeg \
  -o "$OUT" \
  -x /workspace/jpeg.dict \
  -- /tmp/afl30_build/djpeg-static -outfile /dev/null @@ || true

echo "=== [4] EXTRACT SUMMARY STATS ==="
{
  echo "AFL++ 30-Minute Campaign Summary (-V 1800, AFL_USE_ASAN=1)"
  if [ -f "$OUT/default/fuzzer_stats" ]; then
    grep -E "^(run_time|execs_done|execs_per_sec|corpus_count|edges_found|total_edges|bitmap_cvg|saved_crashes|saved_hangs|stability)" "$OUT/default/fuzzer_stats"
  else
    echo "ERROR: fuzzer_stats not found"
  fi
} | tee "$LOG"
