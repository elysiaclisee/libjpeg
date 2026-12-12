#!/usr/bin/env bash
set -u

OUT=/workspace/evidence/bench
mkdir -p "$OUT" /tmp/bench_work

echo "=== [1] ENSURE PLAIN BUILD EXISTS FOR BENCHMARK ==="
if [ ! -x /workspace/libjpeg-turbo-2.0.90/build-plain/cjpeg-static ] || [ ! -x /workspace/libjpeg-turbo-2.0.90/build-plain/djpeg-static ]; then
  mkdir -p /tmp/bench_work/plain_2090
  cd /tmp/bench_work/plain_2090
  cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=gcc -DCMAKE_C_FLAGS="-g -gdwarf-4 -O1" \
    -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 /workspace/libjpeg-turbo-2.0.90 >/dev/null
  make -j"$(nproc)" cjpeg-static djpeg-static >/dev/null
  PLAIN_CJPEG=/tmp/bench_work/plain_2090/cjpeg-static
  PLAIN_DJPEG=/tmp/bench_work/plain_2090/djpeg-static
else
  PLAIN_CJPEG=/workspace/libjpeg-turbo-2.0.90/build-plain/cjpeg-static
  PLAIN_DJPEG=/workspace/libjpeg-turbo-2.0.90/build-plain/djpeg-static
fi

echo ""
echo "=== [2] BENCHMARK 1024x1024 PPM OVERHEAD (NATIVE vs ASAN vs VALGRIND) ==="
cat << 'EOF' > /tmp/bench_work/rusage_bench.c
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <sys/time.h>
#include <sys/wait.h>
#include <unistd.h>
#include <fcntl.h>

int main(int argc, char **argv) {
    if (argc < 3) return 2;
    const char *label = argv[1];
    struct timeval t0, t1;
    gettimeofday(&t0, NULL);
    pid_t pid = vfork();
    if (pid == 0) {
        int devnull = open("/dev/null", O_WRONLY);
        if (devnull >= 0) {
            dup2(devnull, STDOUT_FILENO);
            dup2(devnull, STDERR_FILENO);
            close(devnull);
        }
        execvp(argv[2], &argv[2]);
        _exit(127);
    }
    int status = 0;
    struct rusage ru;
    if (wait4(pid, &status, 0, &ru) < 0) return 3;
    gettimeofday(&t1, NULL);
    double dt = (t1.tv_sec - t0.tv_sec) + (t1.tv_usec - t0.tv_usec) / 1e6;
    double rss_mb = ru.ru_maxrss / 1024.0;
    int rc = WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
    printf("%-28s %14.4f %15.2f %6d\n", label, dt, rss_mb, rc);
    return 0;
}
EOF
gcc -O2 /tmp/bench_work/rusage_bench.c -o /tmp/bench_work/rusage_bench

python3 - "$PLAIN_CJPEG" "$PLAIN_DJPEG" << 'PY' | tee "$OUT/perf_overhead_1024x1024.log"
import os, sys, subprocess

plain_cjpeg, plain_djpeg = sys.argv[1], sys.argv[2]
asan_cjpeg = "/workspace/libjpeg-turbo-2.0.90/build-asan/cjpeg-static"
asan_djpeg = "/workspace/libjpeg-turbo-2.0.90/build-asan/djpeg-static"
bench_bin  = "/tmp/bench_work/rusage_bench"

ppm_path = "/tmp/bench_work/bench_1024.ppm"
jpg_path = "/tmp/bench_work/bench_1024.jpg"
w, h = 1024, 1024
hdr = f"P6\n{w} {h}\n255\n".encode()
row = bytes([(x * 3) % 256 for x in range(w * 3)])
with open(ppm_path, "wb") as f:
    f.write(hdr)
    for y in range(h):
        f.write(bytes([(b + y) & 0xFF for b in row]))

subprocess.run([plain_cjpeg, "-outfile", jpg_path, ppm_path], check=True)
print(f"Input PPM: {os.path.getsize(ppm_path)} bytes (1024x1024 RGB)")
print(f"Input JPG: {os.path.getsize(jpg_path)} bytes")
print("-" * 70)
print(f"{'Mode':<28} {'Wall Time (s)':>14} {'Peak RSS (MB)':>15} {'Exit':>6}")
print("-" * 70)

def measure(label, cmd, env=None):
    e = os.environ.copy()
    if env:
        e.update(env)
    out = subprocess.check_output([bench_bin, label] + cmd, env=e, text=True).rstrip()
    print(out)

asan_env = {"ASAN_OPTIONS": "detect_leaks=0"}
measure("Native Plain (cjpeg)", [plain_cjpeg, "-outfile", "/dev/null", ppm_path])
measure("Native Plain (djpeg)", [plain_djpeg, "-outfile", "/dev/null", jpg_path])
measure("ASan (cjpeg)",         [asan_cjpeg,  "-outfile", "/dev/null", ppm_path], asan_env)
measure("ASan (djpeg)",         [asan_djpeg,  "-outfile", "/dev/null", jpg_path], asan_env)
measure("Valgrind (cjpeg)",     ["valgrind", "--track-origins=yes", plain_cjpeg, "-outfile", "/dev/null", ppm_path])
measure("Valgrind (djpeg)",     ["valgrind", "--track-origins=yes", plain_djpeg, "-outfile", "/dev/null", jpg_path])
print("-" * 70)
PY
