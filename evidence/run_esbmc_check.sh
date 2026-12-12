#!/usr/bin/env bash
set -u

OUT=/workspace/evidence/static
WORK=/tmp/esbmc_work
mkdir -p "$OUT" "$WORK"

LOG="$OUT/esbmc_2090.log"
: > "$LOG"

{
  echo "=== ESBMC VERSION ==="
  esbmc --version
  echo ""

  echo "=== [1] TARGETED FUNCTION HARNESS 1: A4 tjBufSize() (turbojpeg.c:505) ==="
  cat << 'EOF' > "$WORK/esbmc_a4_tjbufsize.c"
#include <limits.h>
int __VERIFIER_nondet_int(void);

#define PAD(v, p) ((v + (p) - 1) & (~((p) - 1)))

unsigned long tjBufSize_model(int width, int height) {
    if (width < 1 || height < 1 || width > 65500 || height > 65500)
        return (unsigned long)-1;
    int mcuw = 8, mcuh = 8, chromasf = 4;
    // Exact signed 32-bit int expression from libjpeg-turbo 2.0.90 turbojpeg.c:505
    unsigned long long retval = PAD(width, mcuw) * PAD(height, mcuh) * (2ULL + chromasf) + 2048ULL;
    return (unsigned long)retval;
}

int main(void) {
    int w = __VERIFIER_nondet_int();
    int h = __VERIFIER_nondet_int();
    unsigned long sz = tjBufSize_model(w, h);
    (void)sz;
    return 0;
}
EOF
  t0=$(date +%s)
  esbmc "$WORK/esbmc_a4_tjbufsize.c" --overflow-check --unwind 5 2>&1
  rc1=$?
  t1=$(date +%s)
  echo "TEST1_EXIT=$rc1 TEST1_SEC=$((t1 - t0))s"
  echo ""

  echo "=== [2] TARGETED FUNCTION HARNESS 2: M11 xformtypes[op] (turbojpeg.c:1934) ==="
  cat << 'EOF' > "$WORK/esbmc_m11_xformtypes.c"
int __VERIFIER_nondet_int(void);

static const int xformtypes[8] = { 0, 1, 2, 3, 4, 5, 6, 7 };

int main(void) {
    int op = __VERIFIER_nondet_int();
    if (op < 0 || op > 16) return 0;
    // Missing upper-bound check < 8 in turbojpeg.c:1934
    int code = xformtypes[op];
    return code;
}
EOF
  t0=$(date +%s)
  esbmc "$WORK/esbmc_m11_xformtypes.c" --unwind 5 2>&1
  rc2=$?
  t1=$(date +%s)
  echo "TEST2_EXIT=$rc2 TEST2_SEC=$((t1 - t0))s"
  echo ""

  echo "=== [3] FULL CLI DECODER SCALABILITY TEST: djpeg.c (30s timeout) ==="
  t0=$(date +%s)
  timeout 30s esbmc \
    -I/workspace/libjpeg-turbo-2.0.90 \
    -I/workspace/libjpeg-turbo-2.0.90/build-asan \
    /workspace/libjpeg-turbo-2.0.90/djpeg.c \
    --unwind 5 --no-unwinding-assertions 2>&1 | tail -n 40
  rc3=${PIPESTATUS[0]}
  t1=$(date +%s)
  echo "TEST3_EXIT=$rc3 TEST3_SEC=$((t1 - t0))s"
} | tee "$LOG"
