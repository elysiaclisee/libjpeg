#!/usr/bin/env bash
set -uo pipefail
export ASAN_OPTIONS=detect_leaks=0

echo "=== CHECK 1: djpeg -maxscans 2 vs -maxscans 2 -verbose ===" > /scratch/cdjpeg_verbose_bypasses_maxscans.log
echo "$ /src/libjpeg-turbo-2.1.0/build-asan/djpeg -maxscans 2 -outfile /dev/null /src/seeds/progressive.jpg" >> /scratch/cdjpeg_verbose_bypasses_maxscans.log
/src/libjpeg-turbo-2.1.0/build-asan/djpeg -maxscans 2 -outfile /dev/null /src/seeds/progressive.jpg >> /scratch/cdjpeg_verbose_bypasses_maxscans.log 2>&1
echo "EXIT_CODE_MAXSCANS_ONLY=$?" >> /scratch/cdjpeg_verbose_bypasses_maxscans.log
echo "$ /src/libjpeg-turbo-2.1.0/build-asan/djpeg -maxscans 2 -verbose -outfile /dev/null /src/seeds/progressive.jpg" >> /scratch/cdjpeg_verbose_bypasses_maxscans.log
/src/libjpeg-turbo-2.1.0/build-asan/djpeg -maxscans 2 -verbose -outfile /dev/null /src/seeds/progressive.jpg >> /scratch/cdjpeg_verbose_bypasses_maxscans.log 2>&1
echo "EXIT_CODE_WITH_VERBOSE=$?" >> /scratch/cdjpeg_verbose_bypasses_maxscans.log

echo "=== CHECK 2: jpegtran -maxscans 2 -drop bypass ===" > /scratch/jpegtran_drop_bypasses_maxscans.log
echo "$ /src/libjpeg-turbo-2.1.0/build-asan/jpegtran -maxscans 2 -outfile /dev/null /src/seeds/progressive.jpg" >> /scratch/jpegtran_drop_bypasses_maxscans.log
/src/libjpeg-turbo-2.1.0/build-asan/jpegtran -maxscans 2 -outfile /dev/null /src/seeds/progressive.jpg >> /scratch/jpegtran_drop_bypasses_maxscans.log 2>&1
echo "EXIT_CODE_SRC_PROGRESSIVE=$?" >> /scratch/jpegtran_drop_bypasses_maxscans.log
echo "$ /src/libjpeg-turbo-2.1.0/build-asan/jpegtran -maxscans 2 -drop +0+0 /src/seeds/progressive.jpg -outfile /dev/null /src/seeds_baseline/baseline.jpg" >> /scratch/jpegtran_drop_bypasses_maxscans.log
/src/libjpeg-turbo-2.1.0/build-asan/jpegtran -maxscans 2 -drop +0+0 /src/seeds/progressive.jpg -outfile /dev/null /src/seeds_baseline/baseline.jpg >> /scratch/jpegtran_drop_bypasses_maxscans.log 2>&1
echo "EXIT_CODE_DROP_PROGRESSIVE=$?" >> /scratch/jpegtran_drop_bypasses_maxscans.log

echo "=== CHECK 3: save_marker O(N^2) append & maxmemory bypass ===" > /scratch/save_marker_quadratic_and_maxmemory.log
python3 - << 'PY' >> /scratch/save_marker_quadratic_and_maxmemory.log 2>&1
import subprocess, time, resource

with open('/src/seeds_baseline/baseline.jpg', 'rb') as f:
    base = f.read()
assert base[:2] == b'\xff\xd8'

for count in [5000, 10000, 20000, 40000]:
    path = f'/tmp/markers_{count}.jpg'
    with open(path, 'wb') as f:
        f.write(base[:2] + (b'\xff\xfe\x00\x02' * count) + base[2:])
    t0 = time.monotonic()
    r = subprocess.run(['/src/libjpeg-turbo-2.1.0/build-asan/jpegtran', '-maxmemory', '1m', '-outfile', '/dev/null', path],
                       capture_output=True, text=True)
    dt = (time.monotonic() - t0) * 1000.0
    print(f"markers={count} file_bytes={len(base)+4*count} exit={r.returncode} time_ms={dt:.2f}")
PY

echo "=== CHECK 4: djpeg -memsrc bypasses -maxmemory 1m ===" > /scratch/djpeg_memsrc_bypasses_maxmemory.log
python3 - << 'PY' >> /scratch/djpeg_memsrc_bypasses_maxmemory.log 2>&1
import subprocess
with open('/src/seeds_baseline/baseline.jpg', 'rb') as f:
    base = f.read()
pad_file = '/tmp/padded_4mb.jpg'
with open(pad_file, 'wb') as f:
    f.write(base + b'\x00' * (4 * 1024 * 1024))
r = subprocess.run(['/usr/bin/time', '-f', 'max_rss_kb=%M', '/src/libjpeg-turbo-2.1.0/build-asan/djpeg', '-maxmemory', '1m', '-memsrc', '-outfile', '/dev/null', pad_file],
                   capture_output=True, text=True)
print("exit=", r.returncode)
print(r.stderr.strip())
PY

echo "=== CHECK 5: PDF #6 TJFLAG_LIMITSCANS 2.0.90 vs 2.1.0 ===" > /scratch/pdf6_tjflag_limitscans_2090_vs_210.log
python3 - << 'PY'
with open('/src/seeds/progressive.jpg', 'rb') as f:
    data = f.read()
# Duplicate the last SOS scan (before EOI) to create a synthetic 505-scan progressive JPEG
sos_pos = data.rfind(b'\xff\xda')
eoi_pos = data.rfind(b'\xff\xd9')
scan_chunk = data[sos_pos:eoi_pos]
out = data[:eoi_pos] + (scan_chunk * 505) + b'\xff\xd9'
with open('/tmp/prog_515scans.jpg', 'wb') as f:
    f.write(out)
PY
cat << 'EOF' > /tmp/test_limitscans.c
#include <stdio.h>
#include <stdlib.h>
#include "turbojpeg.h"

int main(int argc, char **argv) {
    FILE *f = fopen(argv[1], "rb");
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    rewind(f);
    unsigned char *buf = malloc(sz);
    fread(buf, 1, sz, f);
    fclose(f);

    tjhandle h = tjInitDecompress();
    int w, hgt, subsamp, cs;
    if (tjDecompressHeader3(h, buf, sz, &w, &hgt, &subsamp, &cs) < 0) {
        printf("HEADER_ERR: %s\n", tjGetErrorStr2(h));
        return 2;
    }
    unsigned char *dst = malloc((size_t)w * hgt * 3);
    int flags = 0;
#ifdef TJFLAG_LIMITSCANS
    flags = TJFLAG_LIMITSCANS;
    printf("API_HAS_TJFLAG_LIMITSCANS=1\n");
#else
    printf("API_HAS_TJFLAG_LIMITSCANS=0\n");
#endif
    int rc = tjDecompress2(h, buf, sz, dst, w, 0, hgt, TJPF_RGB, flags);
    printf("tjDecompress2 rc=%d err=%s\n", rc, rc < 0 ? tjGetErrorStr2(h) : "NONE");
    free(dst); tjDestroy(h); free(buf);
    return 0;
}
EOF
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.0.90 -I/src/libjpeg-turbo-2.0.90/build-asan /tmp/test_limitscans.c /src/libjpeg-turbo-2.0.90/build-asan/libturbojpeg.a -o /work/test_limit_2090 >> /scratch/pdf6_tjflag_limitscans_2090_vs_210.log 2>&1
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/src/libjpeg-turbo-2.1.0/build-asan /tmp/test_limitscans.c /src/libjpeg-turbo-2.1.0/build-asan/libturbojpeg.a -o /work/test_limit_210 >> /scratch/pdf6_tjflag_limitscans_2090_vs_210.log 2>&1
echo "--- 2.0.90 ---" >> /scratch/pdf6_tjflag_limitscans_2090_vs_210.log
/work/test_limit_2090 /tmp/prog_515scans.jpg >> /scratch/pdf6_tjflag_limitscans_2090_vs_210.log 2>&1
echo "--- 2.1.0 ---" >> /scratch/pdf6_tjflag_limitscans_2090_vs_210.log
/work/test_limit_210 /tmp/prog_515scans.jpg >> /scratch/pdf6_tjflag_limitscans_2090_vs_210.log 2>&1

echo "=== CHECK 6: negative -maxmemory sign-extension in jpeg_mem_available ===" > /scratch/jmemmgr_negative_maxmemory.log
cat << 'EOF' > /tmp/test_negmem.c
#include <stdio.h>
#include "jpeglib.h"
#include "jmemsys.h"
int main(void) {
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    cinfo.mem->max_memory_to_use = -1000L;
    size_t avail = jpeg_mem_available((j_common_ptr)&cinfo, 1024, 1000000000UL, 0);
    printf("max_memory_to_use=%ld -> jpeg_mem_available=%zu (0x%zx)\n", cinfo.mem->max_memory_to_use, avail, avail);
    jpeg_destroy_decompress(&cinfo);
    return 0;
}
EOF
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/src/libjpeg-turbo-2.1.0/build-asan /tmp/test_negmem.c /src/libjpeg-turbo-2.1.0/build-asan/libjpeg.a -o /work/test_negmem >> /scratch/jmemmgr_negative_maxmemory.log 2>&1
/work/test_negmem >> /scratch/jmemmgr_negative_maxmemory.log 2>&1
echo "BATCH1_DONE"
