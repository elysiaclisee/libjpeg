#!/usr/bin/env bash
set -uo pipefail
export ASAN_OPTIONS=detect_leaks=0

echo "[*] Building 2.1.0 ASan+UBSan (no-SIMD) and SIMD+ASan..."
mkdir -p /work/b-asan /work/b-simd
cd /work/b-asan
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=clang -DCMAKE_C_FLAGS="-fsanitize=address,undefined -fno-sanitize-recover=all -g -O1 -fno-omit-frame-pointer" -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address,undefined" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 cjpeg-static jpegtran-static turbojpeg-static >/dev/null 2>&1

cd /work/b-simd
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=clang -DCMAKE_C_FLAGS="-fsanitize=address -g -O1 -fno-omit-frame-pointer" -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=1 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 jpeg-static >/dev/null 2>&1

cd /work

# CHECK 1: tjDecompressToYUV2 unscaled dims heap overflow
echo "=== CHECK 1: 2.1.0 tjDecompressToYUV2 unscaled dims heap overflow ===" > /scratch/210_tjDecompressToYUV2_scaled_oob.log
cat << 'EOF' > /tmp/t_yuv2_oob.c
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "turbojpeg.h"
int main(void) {
    unsigned char *rgb = calloc(100 * 100 * 3, 1);
    tjhandle ch = tjInitCompress();
    unsigned char *jbuf = NULL; unsigned long jsz = 0;
    tjCompress2(ch, rgb, 100, 0, 100, TJPF_RGB, &jbuf, &jsz, TJSAMP_420, 85, 0);
    tjDestroy(ch); free(rgb);

    tjhandle dh = tjInitDecompress();
    unsigned long yuvSz = tjBufSizeYUV2(50, 4, 50, TJSAMP_420);
    unsigned char *yuv = malloc(yuvSz);
    printf("Allocated scaled 50x50 4:2:0 YUV buffer: %lu bytes; calling tjDecompressToYUV2(w=0, pad=4, h=50)\n", yuvSz);
    int rc = tjDecompressToYUV2(dh, jbuf, jsz, yuv, 0, 4, 50, 0);
    printf("rc=%d\n", rc);
    free(yuv); tjFree(jbuf); tjDestroy(dh);
    return 0;
}
EOF
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b-asan /tmp/t_yuv2_oob.c /work/b-asan/libturbojpeg.a -o /work/t_yuv2_oob
/work/t_yuv2_oob >> /scratch/210_tjDecompressToYUV2_scaled_oob.log 2>&1
echo "EXIT=$?" >> /scratch/210_tjDecompressToYUV2_scaled_oob.log

# CHECK 2: transupp.c do_crop_ext_flat OOB read & do_crop_ext_reflect infinite loop
echo "=== CHECK 2: 2.1.0 transupp.c do_crop_ext_flat OOB & do_crop_ext_reflect hang ===" > /scratch/210_transupp_crop_ext_flat_oob_and_reflect_hang.log
python3 - << 'PY'
with open('/tmp/g4x8.pgm', 'wb') as f:
    f.write(b'P5\n4 8\n255\n' + bytes([128]*32))
PY
/work/b-asan/cjpeg-static -outfile /tmp/g4x8.jpg /tmp/g4x8.pgm
echo "--- do_crop_ext_flat (-crop 32fx8+0+0) ---" >> /scratch/210_transupp_crop_ext_flat_oob_and_reflect_hang.log
/work/b-asan/jpegtran-static -crop 32fx8+0+0 -outfile /dev/null /tmp/g4x8.jpg >> /scratch/210_transupp_crop_ext_flat_oob_and_reflect_hang.log 2>&1
echo "EXIT_FLAT=$?" >> /scratch/210_transupp_crop_ext_flat_oob_and_reflect_hang.log
echo "--- do_crop_ext_reflect (-crop 32rx8+0+0, timeout 2s) ---" >> /scratch/210_transupp_crop_ext_flat_oob_and_reflect_hang.log
timeout 2 /work/b-asan/jpegtran-static -crop 32rx8+0+0 -outfile /dev/null /tmp/g4x8.jpg >> /scratch/210_transupp_crop_ext_flat_oob_and_reflect_hang.log 2>&1
echo "EXIT_REFLECT=$? (124=timeout/infinite-loop)" >> /scratch/210_transupp_crop_ext_flat_oob_and_reflect_hang.log

# CHECK 3: tjTransform unchecked t[i].op OOB static array read
echo "=== CHECK 3: 2.1.0 tjTransform unvalidated t[i].op OOB read ===" > /scratch/210_tjTransform_op_oob.log
cat << 'EOF' > /tmp/t_op_oob.c
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "turbojpeg.h"
int main(void) {
    FILE *f = fopen("/src/libjpeg-turbo-2.1.0/testimages/testorig.jpg", "rb");
    fseek(f, 0, SEEK_END); long sz = ftell(f); rewind(f);
    unsigned char *src = malloc(sz); fread(src, 1, sz, f); fclose(f);
    tjhandle h = tjInitTransform();
    tjtransform t; memset(&t, 0, sizeof(t));
    t.op = 8; // TJ_NUMXOP == 8, out-of-bounds of xformtypes[8]
    unsigned char *dst = NULL; unsigned long dstSz = 0;
    int rc = tjTransform(h, src, sz, 1, &dst, &dstSz, &t, 0);
    printf("rc=%d\n", rc);
    if (dst) tjFree(dst);
    tjDestroy(h); free(src);
    return 0;
}
EOF
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b-asan /tmp/t_op_oob.c /work/b-asan/libturbojpeg.a -o /work/t_op_oob
/work/t_op_oob >> /scratch/210_tjTransform_op_oob.log 2>&1
echo "EXIT=$?" >> /scratch/210_tjTransform_op_oob.log

# CHECK 4: tjBufSize int32 multiplication overflow
echo "=== CHECK 4: 2.1.0 tjBufSize int32 mult overflow ===" > /scratch/210_tjBufSize_int32_overflow.log
cat << 'EOF' > /tmp/t_bufsz.c
#include <stdio.h>
#include "turbojpeg.h"
int main(void) {
    unsigned long sz = tjBufSize(65536, 65536, TJSAMP_444);
    printf("tjBufSize(65536, 65536, 444) = %lu\n", sz);
    return 0;
}
EOF
clang -fsanitize=address,undefined -fno-sanitize-recover=all -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b-asan /tmp/t_bufsz.c /work/b-asan/libturbojpeg.a -o /work/t_bufsz_ubsan
clang -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b-asan /tmp/t_bufsz.c /work/b-asan/libturbojpeg.a -fsanitize=address -o /work/t_bufsz_asan
echo "--- UBSan ---" >> /scratch/210_tjBufSize_int32_overflow.log
/work/t_bufsz_ubsan >> /scratch/210_tjBufSize_int32_overflow.log 2>&1
echo "EXIT_UBSAN=$?" >> /scratch/210_tjBufSize_int32_overflow.log
echo "--- Non-UBSan wrapped return ---" >> /scratch/210_tjBufSize_int32_overflow.log
/work/t_bufsz_asan >> /scratch/210_tjBufSize_int32_overflow.log 2>&1
echo "EXIT_ASAN=$?" >> /scratch/210_tjBufSize_int32_overflow.log

# CHECK 5: YUV plane offset int32 overflow
echo "=== CHECK 5: 2.1.0 YUV plane offset int32 overflow ===" > /scratch/210_yuv_plane_offset_int32_overflow.log
cat << 'EOF' > /tmp/t_yuv_ovf.c
#include <stdio.h>
#include <stdlib.h>
#include "turbojpeg.h"
int main(void) {
    unsigned char rgb[4 * 4 * 3] = {0};
    unsigned char dummy[64] = {0};
    tjhandle h = tjInitCompress();
    // 4x4 4:2:0 with pad=0x40000000 -> strides[0]=0x40000000, ph0=4 -> strides[0]*ph0 overflows 32-bit signed int
    int rc = tjEncodeYUV3(h, rgb, 4, 0, 4, TJPF_RGB, dummy, 0x40000000, TJSAMP_420, 0);
    printf("rc=%d\n", rc);
    tjDestroy(h);
    return 0;
}
EOF
clang -fsanitize=address,undefined -fno-sanitize-recover=all -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b-asan /tmp/t_yuv_ovf.c /work/b-asan/libturbojpeg.a -o /work/t_yuv_ovf
/work/t_yuv_ovf >> /scratch/210_yuv_plane_offset_int32_overflow.log 2>&1
echo "EXIT=$?" >> /scratch/210_yuv_plane_offset_int32_overflow.log

# CHECK 6: jchuff-sse2.asm DC diff OOB read of jpeg_nbits_table
echo "=== CHECK 6: 2.1.0 jchuff-sse2.asm DC nbits table OOB read ===" > /scratch/210_jchuff_sse2_dc_nbits_oob.log
cat << 'EOF' > /tmp/t_sse2_dc.c
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "jpeglib.h"
int main(void) {
    struct jpeg_compress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_compress(&cinfo);
    unsigned char *outbuf = NULL; unsigned long outsz = 0;
    jpeg_mem_dest(&cinfo, &outbuf, &outsz);
    cinfo.image_width = 16; cinfo.image_height = 8;
    cinfo.input_components = 1; cinfo.in_color_space = JCS_GRAYSCALE;
    jpeg_set_defaults(&cinfo);
    cinfo.optimize_coding = FALSE;
    jvirt_barray_ptr *coefs = (jvirt_barray_ptr *)(*cinfo.mem->alloc_small)((j_common_ptr)&cinfo, JPOOL_IMAGE, sizeof(jvirt_barray_ptr));
    coefs[0] = (*cinfo.mem->request_virt_barray)((j_common_ptr)&cinfo, JPOOL_IMAGE, TRUE, 2, 1, 1);
    jpeg_write_coefficients(&cinfo, coefs);
    JBLOCKARRAY rows = (*cinfo.mem->access_virt_barray)((j_common_ptr)&cinfo, coefs[0], 0, 1, TRUE);
    rows[0][0][0] = 32767;
    rows[0][1][0] = -32768; // diff = -65535 -> adc -1 => -65536 (far outside [-32768..32767] of jpeg_nbits_table)
    jpeg_finish_compress(&cinfo);
    printf("Finished write_coefficients outsz=%lu\n", outsz);
    jpeg_destroy_compress(&cinfo);
    free(outbuf);
    return 0;
}
EOF
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b-simd /tmp/t_sse2_dc.c /work/b-simd/libjpeg.a -o /work/t_sse2_dc
/work/t_sse2_dc >> /scratch/210_jchuff_sse2_dc_nbits_oob.log 2>&1
echo "EXIT=$?" >> /scratch/210_jchuff_sse2_dc_nbits_oob.log
gdb -batch -ex "b jsimd_huff_encode_one_block_sse2" -ex "run" -ex "continue" -ex "x/5i \$rip" -ex "disas" /work/t_sse2_dc 2>&1 | head -n 30 >> /scratch/210_jchuff_sse2_dc_nbits_oob.log

echo "BATCH4_DONE"
