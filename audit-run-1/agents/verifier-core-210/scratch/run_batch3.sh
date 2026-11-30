#!/usr/bin/env bash
set -uo pipefail
export ASAN_OPTIONS=detect_leaks=0

echo "[*] Building 2.1.0 ASan+UBSan, Plain (Valgrind), and 12-bit ASan..."
mkdir -p /work/b-asan /work/b-plain /work/b-12bit
cd /work/b-asan
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=clang -DCMAKE_C_FLAGS="-fsanitize=address,undefined -fno-sanitize-recover=all -g -O1 -fno-omit-frame-pointer" -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address,undefined" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 cjpeg-static djpeg-static >/dev/null 2>&1

cd /work/b-plain
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=gcc -DCMAKE_C_FLAGS="-g -gdwarf-4 -O1" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 cjpeg-static djpeg-static >/dev/null 2>&1

cd /work/b-12bit
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=clang -DCMAKE_C_FLAGS="-fsanitize=address -g -O1 -fno-omit-frame-pointer" -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 -DWITH_12BIT=1 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 cjpeg-static djpeg-static >/dev/null 2>&1

cd /work

# Create helper benign test images using 2.1.0 cjpeg
python3 - << 'PY'
# 1x4 grayscale PPM
with open('/tmp/g1x4.pgm', 'wb') as f:
    f.write(b'P5\n1 4\n255\n' + bytes([10, 20, 30, 40]))
# 16x8 RGB PPM
with open('/tmp/rgb16x8.ppm', 'wb') as f:
    f.write(b'P6\n16 8\n255\n' + bytes([120, 130, 140] * (16 * 8)))
# 32x32 RGB PPM
with open('/tmp/rgb32x32.ppm', 'wb') as f:
    f.write(b'P6\n32 32\n255\n' + bytes([100, 150, 200] * (32 * 32)))
PY
/work/b-plain/cjpeg-static -sample 1x4 -outfile /tmp/g1x4.jpg /tmp/g1x4.pgm
/work/b-plain/cjpeg-static -progressive -outfile /tmp/prog32x32.jpg /tmp/rgb32x32.ppm

# CHECK 1: jdcol565 num_cols underflow heap OOB write
echo "=== CHECK 1: 2.1.0 jdcol565.c num_cols underflow OOB write ===" > /scratch/210_jdcol565_num_cols_oob.log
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
    // 1x4 image, packed 2-byte stride: rows 1 and 3 are 2-mod-4 aligned -> num_cols decremented twice from 1 -> 0xFFFFFFFF
    unsigned char *buf = malloc(16);
    JSAMPROW rows[4] = { buf, buf + 2, buf + 4, buf + 6 };
    printf("Calling jpeg_read_scanlines(4) w=%u h=%u max_v=%d\n", cinfo.output_width, cinfo.output_height, cinfo.max_v_samp_factor);
    jpeg_read_scanlines(&cinfo, rows, 4);
    printf("Done without crash\n");
    free(buf); jpeg_destroy_decompress(&cinfo); fclose(f);
    return 0;
}
EOF
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b-asan /tmp/t_rgb565.c /work/b-asan/libjpeg.a -o /work/t_rgb565
/work/t_rgb565 >> /scratch/210_jdcol565_num_cols_oob.log 2>&1
echo "EXIT=$?" >> /scratch/210_jdcol565_num_cols_oob.log

# CHECK 2: jdpostct JCS_RGB565 + quantize_colors (1-pass Valgrind uninit & 2-pass ASan c_scales[-1])
echo "=== CHECK 2: 2.1.0 JCS_RGB565 + quantize_colors ===" > /scratch/210_jdpostct_rgb565_quantize.log
cat << 'EOF' > /tmp/t_rgb565_q.c
#include <stdio.h>
#include <stdlib.h>
#include "jpeglib.h"
int main(int argc, char **argv) {
    int two_pass = argc > 1 ? atoi(argv[1]) : 0;
    FILE *f = fopen("/src/libjpeg-turbo-2.1.0/testimages/testorig.jpg", "rb");
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_stdio_src(&cinfo, f);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.out_color_space = JCS_RGB565;
    cinfo.quantize_colors = TRUE;
    cinfo.two_pass_quantize = two_pass ? TRUE : FALSE;
    jpeg_start_decompress(&cinfo);
    unsigned char *row = malloc(cinfo.output_width * 4);
    JSAMPROW rp[1] = { row };
    while (cinfo.output_scanline < cinfo.output_height) jpeg_read_scanlines(&cinfo, rp, 1);
    free(row); jpeg_destroy_decompress(&cinfo); fclose(f);
    printf("DONE two_pass=%d\n", two_pass);
    return 0;
}
EOF
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b-asan /tmp/t_rgb565_q.c /work/b-asan/libjpeg.a -o /work/t_rgb565_q_asan
gcc -g -gdwarf-4 -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b-plain /tmp/t_rgb565_q.c /work/b-plain/libjpeg.a -o /work/t_rgb565_q_plain
echo "--- 1-pass Valgrind ---" >> /scratch/210_jdpostct_rgb565_quantize.log
valgrind --track-origins=yes /work/t_rgb565_q_plain 0 2>&1 | grep -E "Conditional jump|Use of uninitialised|jquant1|jdpostct|ERROR SUMMARY" | head -n 20 >> /scratch/210_jdpostct_rgb565_quantize.log
echo "--- 2-pass ASan ---" >> /scratch/210_jdpostct_rgb565_quantize.log
/work/t_rgb565_q_asan 1 >> /scratch/210_jdpostct_rgb565_quantize.log 2>&1
echo "EXIT_2PASS=$?" >> /scratch/210_jdpostct_rgb565_quantize.log

# CHECK 3: jdapistd.c crop + merged upsample type confusion OOB write
echo "=== CHECK 3: 2.1.0 djpeg -nosmooth -crop 1x1+0+0 type confusion ===" > /scratch/210_jdapistd_crop_merged_type_confusion.log
echo "--- ASan ---" >> /scratch/210_jdapistd_crop_merged_type_confusion.log
/work/b-asan/djpeg-static -nosmooth -crop 1x1+0+0 -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig.jpg >> /scratch/210_jdapistd_crop_merged_type_confusion.log 2>&1
echo "EXIT_ASAN=$?" >> /scratch/210_jdapistd_crop_merged_type_confusion.log
echo "--- Valgrind (note jmemmgr small pool packs structs inside 1 slab, so check output/corruption) ---" >> /scratch/210_jdapistd_crop_merged_type_confusion.log
valgrind --track-origins=yes /work/b-plain/djpeg-static -nosmooth -crop 1x1+0+0 -outfile /tmp/crop_out.ppm /src/libjpeg-turbo-2.1.0/testimages/testorig.jpg 2>&1 | grep -E "Invalid|Uninitialised|ERROR SUMMARY" | head -n 20 >> /scratch/210_jdapistd_crop_merged_type_confusion.log
cat << 'EOF' > /tmp/t_typeconf.c
#include <stdio.h>
#include <stddef.h>
#include "jpeglib.h"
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
    int *cr_before = m->Cr_r_tab;
    int cr0_before = cr_before[0], cr10_before = cr_before[10];
    JDIMENSION x = 0, w = 1;
    jpeg_crop_scanline(&cinfo, &x, &w);
    printf("Cr_r_tab[0] before=%d after=%d | Cr_r_tab[10] before=%d after=%d\n",
           cr0_before, cr_before[0], cr10_before, cr_before[10]);
    jpeg_destroy_decompress(&cinfo); fclose(f);
    return 0;
}
EOF
clang -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b-plain /tmp/t_typeconf.c /work/b-plain/libjpeg.a -o /work/t_typeconf
/work/t_typeconf >> /scratch/210_jdapistd_crop_merged_type_confusion.log 2>&1

# CHECK 4: jdmerge.c stale out_row_width heap overflow
echo "=== CHECK 4: 2.1.0 jdmerge.c stale out_row_width heap overflow ===" > /scratch/210_jdmerge_crop_stale_width_oob.log
cat << 'EOF' > /tmp/t_merge_oob.c
#include <stdio.h>
#include <stdlib.h>
#include "jpeglib.h"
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
    JDIMENSION x = 0, w = 16;
    jpeg_crop_scanline(&cinfo, &x, &w);
    unsigned char *row = malloc(cinfo.output_width * cinfo.output_components);
    JSAMPROW rp[1] = { row };
    printf("Allocated cropped row buffer: %u bytes\n", cinfo.output_width * cinfo.output_components);
    jpeg_read_scanlines(&cinfo, rp, 1);
    jpeg_read_scanlines(&cinfo, rp, 1);
    printf("Read 2 scanlines cleanly\n");
    free(row); jpeg_destroy_decompress(&cinfo); fclose(f);
    return 0;
}
EOF
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b-asan /tmp/t_merge_oob.c /work/b-asan/libjpeg.a -o /work/t_merge_oob
/work/t_merge_oob >> /scratch/210_jdmerge_crop_stale_width_oob.log 2>&1
echo "EXIT=$?" >> /scratch/210_jdmerge_crop_stale_width_oob.log

# CHECK 5: jdapistd.c / djpeg.c crop 32-bit unsigned wraparound OOB
echo "=== CHECK 5: 2.1.0 djpeg -crop u32 wraparound OOB ===" > /scratch/210_jdapistd_crop_u32_wrap_oob.log
/work/b-asan/djpeg-static -crop 4294967295x16+1+0 -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig.jpg >> /scratch/210_jdapistd_crop_u32_wrap_oob.log 2>&1
echo "EXIT=$?" >> /scratch/210_jdapistd_crop_u32_wrap_oob.log

# CHECK 6: jdapistd.c jpeg_skip_scanlines u32 wraparound OOB
echo "=== CHECK 6: 2.1.0 jpeg_skip_scanlines u32 wraparound barray OOB ===" > /scratch/210_jdapistd_skip_u32_wrap_oob.log
cat << 'EOF' > /tmp/t_skip_oob.c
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
clang -fsanitize=address -g -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b-asan /tmp/t_skip_oob.c /work/b-asan/libjpeg.a -o /work/t_skip_oob
/work/t_skip_oob >> /scratch/210_jdapistd_skip_u32_wrap_oob.log 2>&1
echo "EXIT=$?" >> /scratch/210_jdapistd_skip_u32_wrap_oob.log

# CHECK 7: jdcoefct.c vertical last_iMCU_row - 1 underflow in 2.1.0
echo "=== CHECK 7: 2.1.0 jdcoefct.c vertical last_iMCU_row - 1 underflow ===" > /scratch/210_jdcoefct_vertical_last_imcu_underflow.log
cat << 'EOF' > /tmp/dc_only.scan
0,1,2: 0 0 0 0;
EOF
/work/b-plain/cjpeg-static -sample 1x1 -scans /tmp/dc_only.scan -outfile /tmp/dc16x8.jpg /tmp/rgb16x8.ppm
echo "--- djpeg 2.1.0 default (block smoothing ON) ---" >> /scratch/210_jdcoefct_vertical_last_imcu_underflow.log
/work/b-asan/djpeg-static -outfile /dev/null /tmp/dc16x8.jpg >> /scratch/210_jdcoefct_vertical_last_imcu_underflow.log 2>&1
echo "EXIT_DEFAULT=$?" >> /scratch/210_jdcoefct_vertical_last_imcu_underflow.log
echo "--- djpeg 2.1.0 -nosmooth ---" >> /scratch/210_jdcoefct_vertical_last_imcu_underflow.log
/work/b-asan/djpeg-static -nosmooth -outfile /dev/null /tmp/dc16x8.jpg >> /scratch/210_jdcoefct_vertical_last_imcu_underflow.log 2>&1
echo "EXIT_NOSMOOTH=$?" >> /scratch/210_jdcoefct_vertical_last_imcu_underflow.log

# CHECK 8: jdcoefct.c missing access_rows += v_samp_factor on row 1 (buffered_image Valgrind)
echo "=== CHECK 8: 2.1.0 jdcoefct.c missing access_rows increment row 1 uninit ===" > /scratch/210_jdcoefct_row1_access_rows_uninit.log
cat << 'EOF' > /tmp/sep_dc.scan
0: 0 0 0 0;
1: 0 0 0 0;
2: 0 0 0 0;
EOF
/work/b-plain/cjpeg-static -sample 1x1 -scans /tmp/sep_dc.scan -outfile /tmp/sep32x32.jpg /tmp/rgb32x32.ppm
cat << 'EOF' > /tmp/t_row1_uninit.c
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
    printf("DONE buffered_image\n");
    return 0;
}
EOF
gcc -g -gdwarf-4 -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/b-plain /tmp/t_row1_uninit.c /work/b-plain/libjpeg.a -o /work/t_row1_uninit
valgrind --track-origins=yes /work/t_row1_uninit 2>&1 | grep -E "Conditional jump|Use of uninitialised|jdcoefct|ERROR SUMMARY" | head -n 25 >> /scratch/210_jdcoefct_row1_access_rows_uninit.log

# CHECK 9: rdswitch.c signed long overflow under UBSan
echo "=== CHECK 9: 2.1.0 rdswitch.c signed long overflow UBSan ===" > /scratch/210_rdswitch_signed_long_overflow.log
echo "99999999999999999999: 0 63 0 0;" > /tmp/ovf.scan
/work/b-asan/cjpeg-static -scans /tmp/ovf.scan -outfile /dev/null /tmp/rgb16x8.ppm >> /scratch/210_rdswitch_signed_long_overflow.log 2>&1
echo "EXIT=$?" >> /scratch/210_rdswitch_signed_long_overflow.log

# CHECK 10: rdcolmap.c 12-bit P3 out-of-range sample -> jquant2.c error_limit OOB
echo "=== CHECK 10: 2.1.0 12-bit rdcolmap.c -> jquant2.c error_limit OOB ===" > /scratch/210_rdcolmap_12bit_oob.log
printf "P3\n2 1\n4095\n30000 30000 30000 0 0 0\n" > /tmp/badmap12.ppm
/work/b-12bit/djpeg-static -map /tmp/badmap12.ppm -outfile /dev/null /src/libjpeg-turbo-2.1.0/testimages/testorig12.jpg >> /scratch/210_rdcolmap_12bit_oob.log 2>&1
echo "EXIT=$?" >> /scratch/210_rdcolmap_12bit_oob.log

echo "BATCH3_DONE"
