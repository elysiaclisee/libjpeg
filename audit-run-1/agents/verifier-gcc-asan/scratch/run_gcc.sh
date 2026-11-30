#!/usr/bin/env bash
set -u
export ASAN_OPTIONS=detect_leaks=0

CFLAGS_A="-fsanitize=address,undefined -fno-sanitize-recover=all -g -O1 -fno-omit-frame-pointer"
LDFLAGS_A="-fsanitize=address,undefined"

echo "[*] Building with GCC ASan+UBSan (zero WSL2 ASLR flake)..."
mkdir -p /work/g210 /work/g2090-simd /work/g210-simd /work/g210-12bit

cd /work/g210
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=gcc -DCMAKE_C_FLAGS="$CFLAGS_A" -DCMAKE_EXE_LINKER_FLAGS="$LDFLAGS_A" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 cjpeg-static djpeg-static jpegtran-static turbojpeg-static >/dev/null 2>&1

cd /work/g2090-simd
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=gcc -DCMAKE_C_FLAGS="-fsanitize=address -g -O1 -fno-omit-frame-pointer" -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=1 /src/libjpeg-turbo-2.0.90 >/dev/null 2>&1
make -j2 cjpeg-static >/dev/null 2>&1

cd /work/g210-simd
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=gcc -DCMAKE_C_FLAGS="-fsanitize=address -g -O1 -fno-omit-frame-pointer" -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=1 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 cjpeg-static >/dev/null 2>&1

cd /work/g210-12bit
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=gcc -DCMAKE_C_FLAGS="-fsanitize=address -g -O1 -fno-omit-frame-pointer" -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 -DWITH_12BIT=1 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 djpeg-static >/dev/null 2>&1

cd /work

# Helpers
python3 - << 'PY'
with open('/tmp/g1x4.pgm', 'wb') as f: f.write(b'P5\n1 4\n255\n' + bytes([10,20,30,40]))
with open('/tmp/rgb16x8.ppm', 'wb') as f: f.write(b'P6\n16 8\n255\n' + bytes([120,130,140]*(16*8)))
with open('/tmp/rgb32x32.ppm', 'wb') as f: f.write(b'P6\n32 32\n255\n' + bytes([100,150,200]*(32*32)))
PY
/work/g210/cjpeg-static -sample 1x4 -outfile /tmp/g1x4.jpg /tmp/g1x4.pgm
/work/g210/cjpeg-static -progressive -outfile /tmp/prog32x32.jpg /tmp/rgb32x32.ppm
echo "0,1,2: 0 0 0 0;" > /tmp/dc_only.scan
/work/g210/cjpeg-static -sample 1x1 -scans /tmp/dc_only.scan -outfile /tmp/dc16x8.jpg /tmp/rgb16x8.ppm

# 1. PDF #5 SSE2 jcphuff-sse2.asm OOB write (2.0.90 vs 2.1.0)
echo "=== PDF #5: SSE2 jcphuff-sse2.asm OOB write (2.0.90 vs 2.1.0) ===" > /scratch/pdf5_sse2_jcphuff_gcc.log
echo "--- 2.0.90 (WITH_SIMD=1 + GCC ASan) ---" >> /scratch/pdf5_sse2_jcphuff_gcc.log
timeout 10 /work/g2090-simd/cjpeg-static -scans /src/libjpeg-turbo-2.1.0/testimages/test.scan -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig.ppm >> /scratch/pdf5_sse2_jcphuff_gcc.log 2>&1
echo "EXIT_2090=$?" >> /scratch/pdf5_sse2_jcphuff_gcc.log
echo "--- 2.1.0 (WITH_SIMD=1 + GCC ASan) ---" >> /scratch/pdf5_sse2_jcphuff_gcc.log
timeout 10 /work/g210-simd/cjpeg-static -scans /src/libjpeg-turbo-2.1.0/testimages/test.scan -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig.ppm >> /scratch/pdf5_sse2_jcphuff_gcc.log 2>&1
echo "EXIT_210=$?" >> /scratch/pdf5_sse2_jcphuff_gcc.log

# 2. 2.1.0 tjDecompressToYUV2 scaled dims heap overflow
echo "=== 2.1.0 tjDecompressToYUV2 unscaled dims heap overflow ===" > /scratch/210_tjDecompressToYUV2_gcc.log
cat << 'EOF' > /tmp/t_yuv2.c
#include <stdio.h>
#include <stdlib.h>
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
    printf("Allocated scaled 50x50 4:2:0 YUV buffer: %lu bytes\n", yuvSz);
    int rc = tjDecompressToYUV2(dh, jbuf, jsz, yuv, 0, 4, 50, 0);
    printf("rc=%d\n", rc);
    free(yuv); tjFree(jbuf); tjDestroy(dh);
    return 0;
}
EOF
gcc $CFLAGS_A $LDFLAGS_A -I/src/libjpeg-turbo-2.1.0 -I/work/g210 /tmp/t_yuv2.c /work/g210/libturbojpeg.a -o /work/t_yuv2
timeout 5 /work/t_yuv2 >> /scratch/210_tjDecompressToYUV2_gcc.log 2>&1
echo "EXIT=$?" >> /scratch/210_tjDecompressToYUV2_gcc.log

# 3. 2.1.0 tjTransform unvalidated t[i].op OOB read
echo "=== 2.1.0 tjTransform unvalidated t[i].op OOB read ===" > /scratch/210_tjTransform_op_gcc.log
cat << 'EOF' > /tmp/t_op.c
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
    t.op = 8;
    unsigned char *dst = NULL; unsigned long dstSz = 0;
    int rc = tjTransform(h, src, sz, 1, &dst, &dstSz, &t, 0);
    printf("rc=%d\n", rc);
    if (dst) tjFree(dst);
    tjDestroy(h); free(src);
    return 0;
}
EOF
gcc $CFLAGS_A $LDFLAGS_A -I/src/libjpeg-turbo-2.1.0 -I/work/g210 /tmp/t_op.c /work/g210/libturbojpeg.a -o /work/t_op
timeout 5 /work/t_op >> /scratch/210_tjTransform_op_gcc.log 2>&1
echo "EXIT=$?" >> /scratch/210_tjTransform_op_gcc.log

# 4. 2.1.0 jdcol565 num_cols underflow heap OOB write
echo "=== 2.1.0 jdcol565.c num_cols underflow OOB write ===" > /scratch/210_jdcol565_gcc.log
cat << 'EOF' > /tmp/t_rgb565.c
#include <stdio.h>
#include <stdlib.h>
#include "jpeglib.h"
int main(void) {
    FILE *f = fopen("/tmp/g1x4.jpg", "rb");
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_stdio_src(&cinfo, f);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.out_color_space = JCS_RGB565;
    cinfo.quantize_colors = FALSE;
    jpeg_start_decompress(&cinfo);
    unsigned char *buf = malloc(16);
    JSAMPROW rows[4] = { buf, buf + 2, buf + 4, buf + 6 };
    printf("Calling jpeg_read_scanlines(4) w=%u h=%u max_v=%d\n", cinfo.output_width, cinfo.output_height, cinfo.max_v_samp_factor);
    jpeg_read_scanlines(&cinfo, rows, 4);
    free(buf); jpeg_destroy_decompress(&cinfo); fclose(f);
    return 0;
}
EOF
gcc $CFLAGS_A $LDFLAGS_A -I/src/libjpeg-turbo-2.1.0 -I/work/g210 /tmp/t_rgb565.c /work/g210/libjpeg.a -o /work/t_rgb565
timeout 5 /work/t_rgb565 >> /scratch/210_jdcol565_gcc.log 2>&1
echo "EXIT=$?" >> /scratch/210_jdcol565_gcc.log

# 5. 2.1.0 jdapistd.c crop + merged upsample type confusion (corrupts adjacent JPOOL_IMAGE memory)
echo "=== 2.1.0 jdapistd.c crop + merged upsample type confusion ===" > /scratch/210_typeconf_gcc.log
cat << 'EOF' > /tmp/t_tc.c
#include <stdio.h>
#include <stddef.h>
#include <string.h>
#include "jpeglib.h"
#include "jpegint.h"
#include "jdsample.h"
int main(void) {
    FILE *f = fopen("/src/libjpeg-turbo-2.1.0/testimages/testorig.jpg", "rb");
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_stdio_src(&cinfo, f);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.do_fancy_upsampling = FALSE;
    jpeg_start_decompress(&cinfo);
    // In merged upsampling, cinfo.upsample points to ~88-byte my_merged_upsampler, NOT 256-byte my_upsampler.
    // Snapshot bytes [88..255] after cinfo.upsample before calling jpeg_crop_scanline(0, 1).
    unsigned char *raw = (unsigned char *)cinfo.upsample;
    unsigned char before[256];
    memcpy(before, raw, 256);
    JDIMENSION x = 0, w = 1;
    jpeg_crop_scanline(&cinfo, &x, &w);
    int corrupted_bytes = 0;
    for (int i = 88; i < (int)sizeof(my_upsampler) && i < 256; i++) {
        if (raw[i] != before[i]) corrupted_bytes++;
    }
    printf("sizeof(my_upsampler)=%zu; bytes corrupted past offset 88 (outside my_merged_upsampler) in JPOOL_IMAGE slab: %d\n",
           sizeof(my_upsampler), corrupted_bytes);
    jpeg_destroy_decompress(&cinfo); fclose(f);
    return 0;
}
EOF
gcc -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/g210 /tmp/t_tc.c /work/g210/libjpeg.a $LDFLAGS_A -o /work/t_tc
timeout 5 /work/t_tc >> /scratch/210_typeconf_gcc.log 2>&1

# 6. 2.1.0 jdapistd.c crop u32 wraparound OOB
echo "=== 2.1.0 jdapistd.c crop u32 wraparound OOB ===" > /scratch/210_crop_u32_wrap_gcc.log
timeout 5 /work/g210/djpeg-static -crop 4294967295x16+1+0 -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig.jpg >> /scratch/210_crop_u32_wrap_gcc.log 2>&1
echo "EXIT_WRAP0=$?" >> /scratch/210_crop_u32_wrap_gcc.log
echo "--- test width=0xFFFFFF10, xoffset=0x100 (sum wraps to 16 <= output_width=227) ---" >> /scratch/210_crop_u32_wrap_gcc.log
timeout 5 /work/g210/djpeg-static -crop 4294967056x16+256+0 -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig.jpg >> /scratch/210_crop_u32_wrap_gcc.log 2>&1
echo "EXIT_WRAP16=$?" >> /scratch/210_crop_u32_wrap_gcc.log

# 7. 2.1.0 jdapistd.c skip_scanlines u32 wraparound barray OOB
echo "=== 2.1.0 jpeg_skip_scanlines u32 wraparound barray OOB ===" > /scratch/210_skip_u32_wrap_gcc.log
cat << 'EOF' > /tmp/t_skip.c
#include <stdio.h>
#include <stdlib.h>
#include <limits.h>
#include "jpeglib.h"
int main(void) {
    FILE *f = fopen("/tmp/prog32x32.jpg", "rb");
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_stdio_src(&cinfo, f);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.scale_num = 1; cinfo.scale_denom = 8;
    jpeg_start_decompress(&cinfo);
    unsigned char *row = malloc(cinfo.output_width * cinfo.output_components);
    JSAMPROW rp[1] = { row };
    jpeg_read_scanlines(&cinfo, rp, 1);
    printf("Before skip: output_scanline=%u output_height=%u\n", cinfo.output_scanline, cinfo.output_height);
    jpeg_skip_scanlines(&cinfo, UINT_MAX);
    printf("After skip(UINT_MAX): output_scanline=%u\n", cinfo.output_scanline);
    jpeg_read_scanlines(&cinfo, rp, 1);
    free(row); jpeg_destroy_decompress(&cinfo); fclose(f);
    return 0;
}
EOF
gcc $CFLAGS_A $LDFLAGS_A -I/src/libjpeg-turbo-2.1.0 -I/work/g210 /tmp/t_skip.c /work/g210/libjpeg.a -o /work/t_skip
timeout 5 /work/t_skip >> /scratch/210_skip_u32_wrap_gcc.log 2>&1
echo "EXIT=$?" >> /scratch/210_skip_u32_wrap_gcc.log

# 8. 2.1.0 jdcoefct.c vertical last_iMCU_row - 1 underflow
echo "=== 2.1.0 jdcoefct.c vertical last_iMCU_row - 1 underflow ===" > /scratch/210_jdcoefct_vertical_gcc.log
echo "--- djpeg 2.1.0 default (block smoothing ON) ---" >> /scratch/210_jdcoefct_vertical_gcc.log
timeout 5 /work/g210/djpeg-static -outfile /dev/null /tmp/dc16x8.jpg >> /scratch/210_jdcoefct_vertical_gcc.log 2>&1
echo "EXIT_DEFAULT=$?" >> /scratch/210_jdcoefct_vertical_gcc.log
echo "--- djpeg 2.1.0 -nosmooth ---" >> /scratch/210_jdcoefct_vertical_gcc.log
timeout 5 /work/g210/djpeg-static -nosmooth -outfile /dev/null /tmp/dc16x8.jpg >> /scratch/210_jdcoefct_vertical_gcc.log 2>&1
echo "EXIT_NOSMOOTH=$?" >> /scratch/210_jdcoefct_vertical_gcc.log

# 9. 2.1.0 rdswitch.c signed long overflow UBSan & 12-bit rdcolmap.c OOB
echo "=== 2.1.0 rdswitch.c signed long overflow UBSan ===" > /scratch/210_rdswitch_and_rdcolmap_gcc.log
echo "99999999999999999999: 0 63 0 0;" > /tmp/ovf.scan
timeout 5 /work/g210/cjpeg-static -scans /tmp/ovf.scan -outfile /dev/null /tmp/rgb16x8.ppm >> /scratch/210_rdswitch_and_rdcolmap_gcc.log 2>&1
echo "EXIT_RDSWITCH=$?" >> /scratch/210_rdswitch_and_rdcolmap_gcc.log
echo "=== 2.1.0 12-bit rdcolmap.c -> jquant2.c error_limit OOB ===" >> /scratch/210_rdswitch_and_rdcolmap_gcc.log
printf "P3\n2 1\n4095\n30000 30000 30000 0 0 0\n" > /tmp/badmap12.ppm
timeout 5 /work/g210-12bit/djpeg-static -map /tmp/badmap12.ppm -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig12.jpg >> /scratch/210_rdswitch_and_rdcolmap_gcc.log 2>&1
echo "EXIT_RDCOLMAP12=$?" >> /scratch/210_rdswitch_and_rdcolmap_gcc.log

echo "GCC_ASAN_DONE"
