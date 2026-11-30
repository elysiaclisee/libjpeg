#!/usr/bin/env bash
set -uo pipefail
export ASAN_OPTIONS=detect_leaks=0

echo "[*] Building plain 2.1.0 for Valgrind comparisons..."
mkdir -p /work/build-plain-210
cd /work/build-plain-210
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=gcc -DCMAKE_C_FLAGS="-g -gdwarf-4 -O1" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 cjpeg-static djpeg-static >/dev/null 2>&1

echo "[*] Building ASan+UBSan 2.1.0 for 2.0.90 vs 2.1.0 comparisons..."
mkdir -p /work/build-ubsan-210
cd /work/build-ubsan-210
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=clang -DCMAKE_C_FLAGS="-fsanitize=address,undefined -fno-sanitize-recover=all -g -O1" -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address,undefined" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 cjpeg-static djpeg-static >/dev/null 2>&1

echo "[*] Building SSE2 SIMD + ASan 2.0.90 and 2.1.0 for PDF #5..."
mkdir -p /work/build-simd-2090 /work/build-simd-210
cd /work/build-simd-2090
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=clang -DCMAKE_C_FLAGS="-fsanitize=address -g -O1 -fno-omit-frame-pointer" -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=1 /src/libjpeg-turbo-2.0.90 >/dev/null 2>&1
make -j2 cjpeg-static >/dev/null 2>&1
cd /work/build-simd-210
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=clang -DCMAKE_C_FLAGS="-fsanitize=address -g -O1 -fno-omit-frame-pointer" -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=1 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 cjpeg-static >/dev/null 2>&1

cd /work

# CHECK 1: PDF #2 Valgrind jdcoefct.c prev_coef_bits_latch (2.0.90 vs 2.1.0)
echo "=== PDF #2: Valgrind jdcoefct.c uninit prev_coef_bits_latch ===" > /scratch/pdf2_jdcoefct_uninit_valgrind.log
echo "--- 2.0.90 ---" >> /scratch/pdf2_jdcoefct_uninit_valgrind.log
valgrind --track-origins=yes /src/libjpeg-turbo-2.0.90/build-plain/djpeg -outfile /dev/null /src/clusterfuzz-testcase-5728375846731776.txt 2>&1 | grep -E "Conditional jump|Use of uninitialised|jdcoefct|ERROR SUMMARY" | head -n 30 >> /scratch/pdf2_jdcoefct_uninit_valgrind.log
echo "--- 2.1.0 ---" >> /scratch/pdf2_jdcoefct_uninit_valgrind.log
valgrind --track-origins=yes /work/build-plain-210/djpeg-static -outfile /dev/null /src/clusterfuzz-testcase-5728375846731776.txt 2>&1 | grep -E "Conditional jump|Use of uninitialised|jdcoefct|ERROR SUMMARY" | head -n 30 >> /scratch/pdf2_jdcoefct_uninit_valgrind.log

# CHECK 2: PDF #5 SSE2 progressive AC refinement OOB (2.0.90 vs 2.1.0)
echo "=== PDF #5: SSE2 jcphuff-sse2.asm OOB write/read (2.0.90 vs 2.1.0) ===" > /scratch/pdf5_sse2_jcphuff_2090_vs_210.log
echo "--- 2.0.90 (WITH_SIMD=1 + ASan) ---" >> /scratch/pdf5_sse2_jcphuff_2090_vs_210.log
/work/build-simd-2090/cjpeg-static -scans /src/libjpeg-turbo-2.1.0/testimages/test.scan -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig.ppm >> /scratch/pdf5_sse2_jcphuff_2090_vs_210.log 2>&1
echo "EXIT_2090=$?" >> /scratch/pdf5_sse2_jcphuff_2090_vs_210.log
echo "--- 2.1.0 (WITH_SIMD=1 + ASan) ---" >> /scratch/pdf5_sse2_jcphuff_2090_vs_210.log
/work/build-simd-210/cjpeg-static -scans /src/libjpeg-turbo-2.1.0/testimages/test.scan -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig.ppm >> /scratch/pdf5_sse2_jcphuff_2090_vs_210.log 2>&1
echo "EXIT_210=$?" >> /scratch/pdf5_sse2_jcphuff_2090_vs_210.log

# CHECK 3: PDF #13 jdphuff.c / jdarith.c uninit prev_coef_bits (2.0.90 vs 2.1.0)
echo "=== PDF #13: jdphuff.c uninit prev_coef_bits (2.0.90 vs 2.1.0) ===" > /scratch/pdf13_jdphuff_jdarith_uninit_valgrind.log
cat << 'EOF' > /tmp/two_comp.scan
0: 0 0 0 0;
1: 0 0 0 0;
2: 0 0 0 0;
EOF
/work/build-plain-210/cjpeg-static -scans /tmp/two_comp.scan -outfile /tmp/two_comp_full.jpg /src/libjpeg-turbo-2.1.0/testimages/testorig.ppm
python3 - << 'PY'
with open('/tmp/two_comp_full.jpg', 'rb') as f:
    d = f.read()
# Find 2nd SOS (component 1) and truncate shortly after it so scan 1 (comp 0) is complete and scan 2 (comp 1) is incomplete
p1 = d.find(b'\xff\xda')
p2 = d.find(b'\xff\xda', p1 + 2)
with open('/tmp/two_comp_trunc.jpg', 'wb') as f:
    f.write(d[:p2 + 20])
PY
echo "--- 2.0.90 (Valgrind) ---" >> /scratch/pdf13_jdphuff_jdarith_uninit_valgrind.log
valgrind --track-origins=yes /src/libjpeg-turbo-2.0.90/build-plain/djpeg -outfile /dev/null /tmp/two_comp_trunc.jpg 2>&1 | grep -E "Conditional jump|Use of uninitialised|jdcoefct|jdphuff|ERROR SUMMARY" | head -n 30 >> /scratch/pdf13_jdphuff_jdarith_uninit_valgrind.log
echo "--- 2.1.0 (Valgrind) ---" >> /scratch/pdf13_jdphuff_jdarith_uninit_valgrind.log
valgrind --track-origins=yes /work/build-plain-210/djpeg-static -outfile /dev/null /tmp/two_comp_trunc.jpg 2>&1 | grep -E "Conditional jump|Use of uninitialised|jdcoefct|jdphuff|ERROR SUMMARY" | head -n 30 >> /scratch/pdf13_jdphuff_jdarith_uninit_valgrind.log

# CHECK 4: PDF #14 rdbmp.c UBSan signed overflow + rdppm.c Valgrind uninit rescale (2.0.90 vs 2.1.0)
echo "=== PDF #14: rdbmp.c UBSan & rdppm.c Valgrind (2.0.90 vs 2.1.0) ===" > /scratch/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log
python3 - << 'PY'
import struct
# Minimal 54-byte 24-bit BMP with biWidth = 0x2AAAAAAB (overflows signed int * 3)
hdr = b'BM' + struct.pack('<IHHI', 54, 0, 0, 54)
dib = struct.pack('<IIIHHIIIIII', 40, 0x2AAAAAAB, 1, 1, 24, 0, 0, 0, 0, 0, 0)
with open('/tmp/bmp_ovf.bmp', 'wb') as f:
    f.write(hdr + dib)
# Minimal P6 PPM with maxval=1 and raw pixel byte 0xFF (> maxval)
with open('/tmp/ppm_uninit.ppm', 'wb') as f:
    f.write(b'P6\n2 2\n1\n' + bytes([0xFF]*12))
PY
echo "--- rdbmp 2.0.90 (ASan+UBSan) ---" >> /scratch/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log
/src/libjpeg-turbo-2.0.90/build-asan/cjpeg -outfile /dev/null /tmp/bmp_ovf.bmp >> /scratch/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log 2>&1
echo "EXIT_BMP_2090=$?" >> /scratch/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log
echo "--- rdbmp 2.1.0 (ASan+UBSan) ---" >> /scratch/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log
/work/build-ubsan-210/cjpeg-static -outfile /dev/null /tmp/bmp_ovf.bmp >> /scratch/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log 2>&1
echo "EXIT_BMP_210=$?" >> /scratch/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log
echo "--- rdppm 2.0.90 (Valgrind) ---" >> /scratch/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log
valgrind --track-origins=yes /src/libjpeg-turbo-2.0.90/build-plain/cjpeg -outfile /dev/null /tmp/ppm_uninit.ppm 2>&1 | grep -E "Conditional jump|Use of uninitialised|rdppm|ERROR SUMMARY" | head -n 25 >> /scratch/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log
echo "--- rdppm 2.1.0 (Valgrind) ---" >> /scratch/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log
valgrind --track-origins=yes /work/build-plain-210/cjpeg-static -outfile /dev/null /tmp/ppm_uninit.ppm 2>&1 | grep -E "Conditional jump|Use of uninitialised|rdppm|ERROR SUMMARY" | head -n 25 >> /scratch/pdf14_rdbmp_ubsan_and_rdppm_valgrind.log

# CHECK 5: 2.0.90 turbojpeg.c bailout double-free (ChangeLog #9)
echo "=== 2.0.90 turbojpeg.c bailout missing term_destination double-free ===" > /scratch/2090_turbojpeg_bailout_double_free.log
python3 - << 'PY'
with open('/src/seeds_baseline/baseline.jpg', 'rb') as f:
    b = f.read()
# Insert a 5000-byte COM marker so output exceeds initial 4096-byte buffer and triggers realloc
com = b'\xff\xfe' + (5002).to_bytes(2, 'big') + (b'A' * 5000)
with open('/tmp/bigcom.jpg', 'wb') as f:
    f.write(b[:2] + com + b[2:])
PY
cat << 'EOF' > /tmp/test_bailout.c
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "turbojpeg.h"

static int fail_filter(short *coeffs, tjregion arrayRegion, tjregion planeRegion,
                       int componentID, int transformID, tjtransform *transform) {
    return -1;
}

int main(void) {
    FILE *f = fopen("/tmp/bigcom.jpg", "rb");
    fseek(f, 0, SEEK_END); long sz = ftell(f); rewind(f);
    unsigned char *src = malloc(sz); fread(src, 1, sz, f); fclose(f);

    tjhandle h = tjInitTransform();
    tjtransform t; memset(&t, 0, sizeof(t));
    t.customFilter = fail_filter;
    unsigned char *dst = NULL;
    unsigned long dstSize = 0;
    int rc = tjTransform(h, src, sz, 1, &dst, &dstSize, &t, 0);
    printf("tjTransform rc=%d dst=%p dstSize=%lu\n", rc, (void*)dst, dstSize);
    if (dst) tjFree(dst);
    tjDestroy(h); free(src);
    return 0;
}
EOF
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.0.90 -I/src/libjpeg-turbo-2.0.90/build-asan /tmp/test_bailout.c /src/libjpeg-turbo-2.0.90/build-asan/libturbojpeg.a -o /work/test_bailout_2090
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/src/libjpeg-turbo-2.1.0/build-asan /tmp/test_bailout.c /src/libjpeg-turbo-2.1.0/build-asan/libturbojpeg.a -o /work/test_bailout_210
echo "--- 2.0.90 ---" >> /scratch/2090_turbojpeg_bailout_double_free.log
/work/test_bailout_2090 >> /scratch/2090_turbojpeg_bailout_double_free.log 2>&1
echo "EXIT_2090=$?" >> /scratch/2090_turbojpeg_bailout_double_free.log
echo "--- 2.1.0 ---" >> /scratch/2090_turbojpeg_bailout_double_free.log
/work/test_bailout_210 >> /scratch/2090_turbojpeg_bailout_double_free.log 2>&1
echo "EXIT_210=$?" >> /scratch/2090_turbojpeg_bailout_double_free.log

# CHECK 6: 2.0.90 jdhuff.h HUFF_DECODE_FAST 64-bit over-read & bytes_in_buffer underflow
echo "=== 2.0.90 jdhuff.h HUFF_DECODE_FAST over-read (2.0.90 vs 2.1.0) ===" > /scratch/2090_jdhuff_fast_overread.log
python3 - << 'PY'
# Minimal 1-component 16x8 baseline JPEG with 256-symbol DC & AC DHT (bits[9]=255, bits[10]=1, huffval[255]=15/0x0F) and 512 bytes of 0xFF 0x00
def seg(marker, payload):
    return b'\xff' + bytes([marker]) + (len(payload) + 2).to_bytes(2, 'big') + payload

dqt = seg(0xDB, bytes([0]) + bytes([1]*64))
sof0 = seg(0xC0, bytes([8]) + (8).to_bytes(2,'big') + (16).to_bytes(2,'big') + bytes([1, 1, 0x11, 0]))
bits = bytes([0,0,0,0,0,0,0,0, 255, 1, 0,0,0,0,0,0])
dc_vals = bytes([0]*255 + [15])
ac_vals = bytes([0]*255 + [0x0F])
dht_dc = seg(0xC4, bytes([0x00]) + bits + dc_vals)
dht_ac = seg(0xC4, bytes([0x10]) + bits + ac_vals)
sos = seg(0xDA, bytes([1, 1, 0x00, 0, 63, 0]))
jpeg = b'\xff\xd8' + dqt + sof0 + dht_dc + dht_ac + sos + (b'\xff\x00' * 256)
with open('/tmp/huff_fast.jpg', 'wb') as f:
    f.write(jpeg)
PY
cat << 'EOF' > /tmp/test_huff_fast.c
#include <stdio.h>
#include <stdlib.h>
#include "turbojpeg.h"
int main(void) {
    FILE *f = fopen("/tmp/huff_fast.jpg", "rb");
    fseek(f, 0, SEEK_END); long sz = ftell(f); rewind(f);
    unsigned char *buf = malloc(sz); fread(buf, 1, sz, f); fclose(f);
    tjhandle h = tjInitDecompress();
    unsigned char dst[16 * 8 * 3];
    int rc = tjDecompress2(h, buf, sz, dst, 16, 0, 8, TJPF_RGB, 0);
    printf("rc=%d err=%s\n", rc, rc < 0 ? tjGetErrorStr2(h) : "NONE");
    tjDestroy(h); free(buf);
    return 0;
}
EOF
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.0.90 -I/src/libjpeg-turbo-2.0.90/build-asan /tmp/test_huff_fast.c /src/libjpeg-turbo-2.0.90/build-asan/libturbojpeg.a -o /work/test_huff_2090
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/src/libjpeg-turbo-2.1.0/build-asan /tmp/test_huff_fast.c /src/libjpeg-turbo-2.1.0/build-asan/libturbojpeg.a -o /work/test_huff_210
echo "--- 2.0.90 ---" >> /scratch/2090_jdhuff_fast_overread.log
/work/test_huff_2090 >> /scratch/2090_jdhuff_fast_overread.log 2>&1
echo "EXIT_2090=$?" >> /scratch/2090_jdhuff_fast_overread.log
echo "--- 2.1.0 ---" >> /scratch/2090_jdhuff_fast_overread.log
/work/test_huff_210 >> /scratch/2090_jdhuff_fast_overread.log 2>&1
echo "EXIT_210=$?" >> /scratch/2090_jdhuff_fast_overread.log
echo "BATCH2_DONE"
