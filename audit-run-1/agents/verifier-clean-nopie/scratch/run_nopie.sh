#!/usr/bin/env bash
set -u
export ASAN_OPTIONS=detect_leaks=0

CFLAGS_ASAN="-fno-pie -fsanitize=address -g -O1 -fno-omit-frame-pointer"
LDFLAGS_ASAN="-no-pie -fsanitize=address"
CFLAGS_UBSAN="-fno-pie -fsanitize=address,undefined -fno-sanitize-recover=all -g -O1 -fno-omit-frame-pointer"
LDFLAGS_UBSAN="-no-pie -fsanitize=address,undefined"

echo "[*] Building clean non-PIE ASan/UBSan/SIMD/Plain/12bit..."
mkdir -p /work/b210-asan /work/b210-ubsan /work/b210-plain /work/b2090-simd /work/b210-simd /work/b210-12bit

cd /work/b210-asan
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=clang -DCMAKE_C_FLAGS="$CFLAGS_ASAN" -DCMAKE_EXE_LINKER_FLAGS="$LDFLAGS_ASAN" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 cjpeg-static djpeg-static jpegtran-static turbojpeg-static >/dev/null 2>&1

cd /work/b210-ubsan
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=clang -DCMAKE_C_FLAGS="$CFLAGS_UBSAN" -DCMAKE_EXE_LINKER_FLAGS="$LDFLAGS_UBSAN" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 cjpeg-static djpeg-static turbojpeg-static >/dev/null 2>&1

cd /work/b210-plain
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=gcc -DCMAKE_C_FLAGS="-g -gdwarf-4 -O1" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 cjpeg-static djpeg-static jpegtran-static >/dev/null 2>&1

cd /work/b2090-simd
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=clang -DCMAKE_C_FLAGS="$CFLAGS_ASAN" -DCMAKE_EXE_LINKER_FLAGS="$LDFLAGS_ASAN" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=1 /src/libjpeg-turbo-2.0.90 >/dev/null 2>&1
make -j2 cjpeg-static >/dev/null 2>&1

cd /work/b210-simd
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=clang -DCMAKE_C_FLAGS="$CFLAGS_ASAN" -DCMAKE_EXE_LINKER_FLAGS="$LDFLAGS_ASAN" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=1 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 cjpeg-static >/dev/null 2>&1

cd /work/b210-12bit
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=clang -DCMAKE_C_FLAGS="$CFLAGS_ASAN" -DCMAKE_EXE_LINKER_FLAGS="$LDFLAGS_ASAN" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 -DWITH_12BIT=1 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 djpeg-static >/dev/null 2>&1

cd /work

# Helpers
python3 - << 'PY'
with open('/tmp/g1x4.pgm', 'wb') as f: f.write(b'P5\n1 4\n255\n' + bytes([10,20,30,40]))
with open('/tmp/rgb16x8.ppm', 'wb') as f: f.write(b'P6\n16 8\n255\n' + bytes([120,130,140]*(16*8)))
with open('/tmp/rgb32x32.ppm', 'wb') as f: f.write(b'P6\n32 32\n255\n' + bytes([100,150,200]*(32*32)))
PY
/work/b210-plain/cjpeg-static -sample 1x4 -outfile /tmp/g1x4.jpg /tmp/g1x4.pgm
/work/b210-plain/cjpeg-static -progressive -outfile /tmp/prog32x32.jpg /tmp/rgb32x32.ppm

# 1. PDF #5 SSE2 jcphuff-sse2.asm OOB write (2.0.90 vs 2.1.0)
echo "=== PDF #5: SSE2 jcphuff-sse2.asm OOB write (2.0.90 vs 2.1.0) ===" > /scratch/pdf5_sse2_jcphuff_nopie.log
echo "--- 2.0.90 (WITH_SIMD=1 + ASan) ---" >> /scratch/pdf5_sse2_jcphuff_nopie.log
timeout 10 /work/b2090-simd/cjpeg-static -scans /src/libjpeg-turbo-2.1.0/testimages/test.scan -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig.ppm >> /scratch/pdf5_sse2_jcphuff_nopie.log 2>&1
echo "EXIT_2090=$?" >> /scratch/pdf5_sse2_jcphuff_nopie.log
echo "--- 2.1.0 (WITH_SIMD=1 + ASan) ---" >> /scratch/pdf5_sse2_jcphuff_nopie.log
timeout 10 /work/b210-simd/cjpeg-static -scans /src/libjpeg-turbo-2.1.0/testimages/test.scan -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig.ppm >> /scratch/pdf5_sse2_jcphuff_nopie.log 2>&1
echo "EXIT_210=$?" >> /scratch/pdf5_sse2_jcphuff_nopie.log

# 2. jpegtran -drop bypasses -maxscans (plain gcc)
echo "=== jpegtran -maxscans 2 -drop bypass (2.1.0 plain) ===" > /scratch/jpegtran_drop_nopie.log
echo "$ jpegtran -maxscans 2 /src/seeds/progressive.jpg" >> /scratch/jpegtran_drop_nopie.log
/work/b210-plain/jpegtran-static -maxscans 2 -outfile /dev/null /src/seeds/progressive.jpg >> /scratch/jpegtran_drop_nopie.log 2>&1
echo "EXIT_SRC=$?" >> /scratch/jpegtran_drop_nopie.log
echo "$ jpegtran -maxscans 2 -drop +0+0 /src/seeds/progressive.jpg /src/seeds_baseline/baseline.jpg" >> /scratch/jpegtran_drop_nopie.log
/work/b210-plain/jpegtran-static -maxscans 2 -drop +0+0 /src/seeds/progressive.jpg -outfile /dev/null /src/seeds_baseline/baseline.jpg >> /scratch/jpegtran_drop_nopie.log 2>&1
echo "EXIT_DROP=$?" >> /scratch/jpegtran_drop_nopie.log
echo "$ jpegtran -maxscans 2 -verbose /src/seeds/progressive.jpg" >> /scratch/jpegtran_drop_nopie.log
/work/b210-plain/jpegtran-static -maxscans 2 -verbose -outfile /dev/null /src/seeds/progressive.jpg 2>&1 | tail -n 5 >> /scratch/jpegtran_drop_nopie.log
echo "EXIT_VERBOSE=${PIPESTATUS[0]}" >> /scratch/jpegtran_drop_nopie.log

# 3. 2.1.0 tjDecompressToYUV2 scaled dims heap overflow
echo "=== 2.1.0 tjDecompressToYUV2 unscaled dims heap overflow ===" > /scratch/210_tjDecompressToYUV2_nopie.log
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
clang $CFLAGS_ASAN $LDFLAGS_ASAN -I/src/libjpeg-turbo-2.1.0 -I/work/b210-asan /tmp/t_yuv2.c /work/b210-asan/libturbojpeg.a -o /work/t_yuv2
timeout 5 /work/t_yuv2 >> /scratch/210_tjDecompressToYUV2_nopie.log 2>&1
echo "EXIT=$?" >> /scratch/210_tjDecompressToYUV2_nopie.log

# 4. 2.1.0 tjTransform unvalidated t[i].op OOB read
echo "=== 2.1.0 tjTransform unvalidated t[i].op OOB read ===" > /scratch/210_tjTransform_op_nopie.log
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
clang $CFLAGS_ASAN $LDFLAGS_ASAN -I/src/libjpeg-turbo-2.1.0 -I/work/b210-asan /tmp/t_op.c /work/b210-asan/libturbojpeg.a -o /work/t_op
timeout 5 /work/t_op >> /scratch/210_tjTransform_op_nopie.log 2>&1
echo "EXIT=$?" >> /scratch/210_tjTransform_op_nopie.log

# 5. 2.1.0 jdcol565 num_cols underflow heap OOB write
echo "=== 2.1.0 jdcol565.c num_cols underflow OOB write ===" > /scratch/210_jdcol565_nopie.log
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
clang $CFLAGS_ASAN $LDFLAGS_ASAN -I/src/libjpeg-turbo-2.1.0 -I/work/b210-asan /tmp/t_rgb565.c /work/b210-asan/libjpeg.a -o /work/t_rgb565
timeout 5 /work/t_rgb565 >> /scratch/210_jdcol565_nopie.log 2>&1
echo "EXIT=$?" >> /scratch/210_jdcol565_nopie.log

# 6. 2.1.0 jdapistd.c crop + merged upsample type confusion (corrupts Cr_r_tab in JPOOL_IMAGE)
echo "=== 2.1.0 jdapistd.c crop + merged upsample type confusion ===" > /scratch/210_typeconf_nopie.log
cat << 'EOF' > /tmp/t_tc.c
#include <stdio.h>
#include <stddef.h>
#include "jpeglib.h"
#include "jpegint.h"
#include "jdmerge.h"
#include "jdsample.h"
int main(void) {
    printf("sizeof(my_merged_upsampler)=%zu sizeof(my_upsampler)=%zu\n", sizeof(my_merged_upsampler), sizeof(my_upsampler));
    printf("offsetof(my_upsampler, methods)=%zu offsetof(my_upsampler, rowgroup_height)=%zu\n",
           offsetof(my_upsampler, methods), offsetof(my_upsampler, rowgroup_height));
    FILE *f = fopen("/src/libjpeg-turbo-2.1.0/testimages/testorig.jpg", "rb");
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_stdio_src(&cinfo, f);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.do_fancy_upsampling = FALSE;
    jpeg_start_decompress(&cinfo);
    my_merged_upsample_ptr m = (my_merged_upsample_ptr)cinfo.upsample;
    int *cr = m->Cr_r_tab;
    printf("Cr_r_tab=%p (upsample=%p, diff=%td bytes)\n", (void*)cr, (void*)m, (char*)cr - (char*)m);
    int before[8];
    for (int i = 0; i < 8; i++) before[i] = cr[i];
    JDIMENSION x = 0, w = 1;
    jpeg_crop_scanline(&cinfo, &x, &w);
    int changed = 0;
    for (int i = 0; i < 8; i++) {
        if (cr[i] != before[i]) {
            printf("CORRUPTED Cr_r_tab[%d]: before=%d after=%d (0x%x)\n", i, before[i], cr[i], (unsigned)cr[i]);
            changed++;
        }
    }
    printf("Total corrupted entries in Cr_r_tab[0..7] (adjacent struct in JPOOL_IMAGE): %d\n", changed);
    jpeg_destroy_decompress(&cinfo); fclose(f);
    return 0;
}
EOF
gcc -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b210-plain /tmp/t_tc.c /work/b210-plain/libjpeg.a -o /work/t_tc
/work/t_tc >> /scratch/210_typeconf_nopie.log 2>&1

# 7. 2.1.0 jdapistd.c crop u32 wraparound OOB (xoffset=1, width=0xFFFFFFFF -> sum=0 <= output_width!)
echo "=== 2.1.0 jdapistd.c crop u32 wraparound OOB ===" > /scratch/210_crop_u32_wrap_nopie.log
timeout 5 /work/b210-asan/djpeg-static -crop 4294967295x16+1+0 -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig.jpg >> /scratch/210_crop_u32_wrap_nopie.log 2>&1
echo "EXIT_WRAP0=$?" >> /scratch/210_crop_u32_wrap_nopie.log
echo "--- test width=0xFFFFFF00, xoffset=0x100 + 16 (wrapped sum=16, output_width=0xFFFFFF00) ---" >> /scratch/210_crop_u32_wrap_nopie.log
timeout 5 /work/b210-asan/djpeg-static -crop 4294967040x16+272+0 -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig.jpg >> /scratch/210_crop_u32_wrap_nopie.log 2>&1
echo "EXIT_WRAP16=$?" >> /scratch/210_crop_u32_wrap_nopie.log

# 8. 2.1.0 jdapistd.c skip_scanlines u32 wraparound barray OOB
echo "=== 2.1.0 jpeg_skip_scanlines u32 wraparound barray OOB ===" > /scratch/210_skip_u32_wrap_nopie.log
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
    // output_scanline=1, num_lines=UINT_MAX -> sum wraps to 0 < output_height (4)
    jpeg_skip_scanlines(&cinfo, UINT_MAX);
    printf("After skip(UINT_MAX): output_scanline=%u\n", cinfo.output_scanline);
    jpeg_read_scanlines(&cinfo, rp, 1);
    free(row); jpeg_destroy_decompress(&cinfo); fclose(f);
    return 0;
}
EOF
clang $CFLAGS_ASAN $LDFLAGS_ASAN -I/src/libjpeg-turbo-2.1.0 -I/work/b210-asan /tmp/t_skip.c /work/b210-asan/libjpeg.a -o /work/t_skip
timeout 5 /work/t_skip >> /scratch/210_skip_u32_wrap_nopie.log 2>&1
echo "EXIT=$?" >> /scratch/210_skip_u32_wrap_nopie.log

# 9. 2.1.0 jdcoefct.c vertical last_iMCU_row - 1 underflow
echo "=== 2.1.0 jdcoefct.c vertical last_iMCU_row - 1 underflow ===" > /scratch/210_jdcoefct_vertical_nopie.log
echo "0,1,2: 0 0 0 0;" > /tmp/dc_only.scan
/work/b210-plain/cjpeg-static -sample 1x1 -scans /tmp/dc_only.scan -outfile /tmp/dc16x8.jpg /tmp/rgb16x8.ppm
echo "--- djpeg 2.1.0 default (block smoothing ON) ---" >> /scratch/210_jdcoefct_vertical_nopie.log
/work/b210-asan/djpeg-static -outfile /dev/null /tmp/dc16x8.jpg >> /scratch/210_jdcoefct_vertical_nopie.log 2>&1
echo "EXIT_DEFAULT=$?" >> /scratch/210_jdcoefct_vertical_nopie.log
echo "--- djpeg 2.1.0 -nosmooth ---" >> /scratch/210_jdcoefct_vertical_nopie.log
/work/b210-asan/djpeg-static -nosmooth -outfile /dev/null /tmp/dc16x8.jpg >> /scratch/210_jdcoefct_vertical_nopie.log 2>&1
echo "EXIT_NOSMOOTH=$?" >> /scratch/210_jdcoefct_vertical_nopie.log

# 10. 2.1.0 jdcoefct.c missing access_rows += v_samp_factor on row 1 (Valgrind)
echo "=== 2.1.0 jdcoefct.c missing access_rows increment row 1 uninit ===" > /scratch/210_jdcoefct_row1_uninit_nopie.log
printf "0: 0 0 0 0;\n1: 0 0 0 0;\n2: 0 0 0 0;\n" > /tmp/sep_dc.scan
/work/b210-plain/cjpeg-static -sample 1x1 -scans /tmp/sep_dc.scan -outfile /tmp/sep32x32.jpg /tmp/rgb32x32.ppm
cat << 'EOF' > /tmp/t_row1.c
#include <stdio.h>
#include <stdlib.h>
#include "jpeglib.h"
int main(void) {
    FILE *f = fopen("/tmp/sep32x32.jpg", "rb");
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_stdio_src(&cinfo, f);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.buffered_image = TRUE;
    jpeg_start_decompress(&cinfo);
    int ret;
    while ((ret = jpeg_consume_input(&cinfo)) != JPEG_REACHED_EOI) {
        if (ret == JPEG_REACHED_SOS && cinfo.input_scan_number == 3) break;
    }
    jpeg_start_output(&cinfo, 2);
    unsigned char *row = malloc(cinfo.output_width * cinfo.output_components);
    JSAMPROW rp[1] = { row };
    while (cinfo.output_scanline < cinfo.output_height) jpeg_read_scanlines(&cinfo, rp, 1);
    jpeg_finish_output(&cinfo);
    free(row); jpeg_destroy_decompress(&cinfo); fclose(f);
    return 0;
}
EOF
gcc -g -gdwarf-4 -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b210-plain /tmp/t_row1.c /work/b210-plain/libjpeg.a -o /work/t_row1
valgrind --track-origins=yes /work/t_row1 2>&1 | grep -E "Conditional jump|Use of uninitialised|jdcoefct|ERROR SUMMARY" | head -n 25 >> /scratch/210_jdcoefct_row1_uninit_nopie.log

# 11. 2.1.0 rdswitch.c signed long overflow UBSan & 12-bit rdcolmap.c OOB
echo "=== 2.1.0 rdswitch.c signed long overflow UBSan ===" > /scratch/210_rdswitch_and_rdcolmap_nopie.log
echo "99999999999999999999: 0 63 0 0;" > /tmp/ovf.scan
timeout 5 /work/b210-ubsan/cjpeg-static -scans /tmp/ovf.scan -outfile /dev/null /tmp/rgb16x8.ppm >> /scratch/210_rdswitch_and_rdcolmap_nopie.log 2>&1
echo "EXIT_RDSWITCH=$?" >> /scratch/210_rdswitch_and_rdcolmap_nopie.log
echo "=== 2.1.0 12-bit rdcolmap.c -> jquant2.c error_limit OOB ===" >> /scratch/210_rdswitch_and_rdcolmap_nopie.log
printf "P3\n2 1\n4095\n30000 30000 30000 0 0 0\n" > /tmp/badmap12.ppm
timeout 5 /work/b210-12bit/djpeg-static -map /tmp/badmap12.ppm -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig12.jpg >> /scratch/210_rdswitch_and_rdcolmap_nopie.log 2>&1
echo "EXIT_RDCOLMAP12=$?" >> /scratch/210_rdswitch_and_rdcolmap_nopie.log

echo "NOPIE_DONE"
