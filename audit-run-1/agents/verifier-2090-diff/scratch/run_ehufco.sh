#!/usr/bin/env bash
set -u
mkdir -p /work/p210
cd /work/p210
cmake -G "Unix Makefiles" -DCMAKE_C_COMPILER=gcc -DCMAKE_C_FLAGS="-g -gdwarf-4 -O1" -DENABLE_SHARED=OFF -DENABLE_STATIC=ON -DWITH_SIMD=0 /src/libjpeg-turbo-2.1.0 >/dev/null 2>&1
make -j2 jpeg-static >/dev/null 2>&1

cat << 'EOF' > /tmp/t_ehufco.c
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "jpeglib.h"
int main(void) {
    struct jpeg_compress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_compress(&cinfo);
    unsigned char *out = NULL; unsigned long outsz = 0;
    jpeg_mem_dest(&cinfo, &out, &outsz);
    cinfo.image_width = 8; cinfo.image_height = 8;
    cinfo.input_components = 1; cinfo.in_color_space = JCS_GRAYSCALE;
    jpeg_set_defaults(&cinfo);
    cinfo.optimize_coding = FALSE;
    // Remove DC symbol 1..11 from dc_huff_tbl_ptrs[0] so only DC symbol 0 exists, then encode non-zero pixels
    memset(cinfo.dc_huff_tbl_ptrs[0]->bits, 0, sizeof(cinfo.dc_huff_tbl_ptrs[0]->bits));
    memset(cinfo.dc_huff_tbl_ptrs[0]->huffval, 0, sizeof(cinfo.dc_huff_tbl_ptrs[0]->huffval));
    cinfo.dc_huff_tbl_ptrs[0]->bits[1] = 1;
    cinfo.dc_huff_tbl_ptrs[0]->huffval[0] = 0;
    jpeg_start_compress(&cinfo, TRUE);
    unsigned char row[8] = {255,255,255,255,255,255,255,255};
    JSAMPROW rp[1] = {row};
    for (int i = 0; i < 8; i++) jpeg_write_scanlines(&cinfo, rp, 1);
    jpeg_finish_compress(&cinfo);
    printf("outsz=%lu first_bytes=%02x%02x\n", outsz, out[0], out[1]);
    jpeg_destroy_compress(&cinfo);
    free(out);
    return 0;
}
EOF
gcc -g -gdwarf-4 -O1 -I/src/libjpeg-turbo-2.0.90 -I/src/libjpeg-turbo-2.0.90/build-plain /tmp/t_ehufco.c /src/libjpeg-turbo-2.0.90/build-plain/libjpeg.a -o /work/t_ehufco_2090
gcc -g -gdwarf-4 -O1 -I/src/libjpeg-turbo-2.1.0 -I/work/p210 /tmp/t_ehufco.c /work/p210/libjpeg.a -o /work/t_ehufco_210

echo "=== 2.0.90 jchuff.c uninit ehufco (Valgrind) ===" > /scratch/2090_jchuff_uninit_ehufco.log
echo "--- 2.0.90 ---" >> /scratch/2090_jchuff_uninit_ehufco.log
valgrind --track-origins=yes /work/t_ehufco_2090 2>&1 | grep -E "Conditional jump|Use of uninitialised|jchuff|ERROR SUMMARY|outsz=" | head -n 30 >> /scratch/2090_jchuff_uninit_ehufco.log
echo "--- 2.1.0 ---" >> /scratch/2090_jchuff_uninit_ehufco.log
valgrind --track-origins=yes /work/t_ehufco_210 2>&1 | grep -E "Conditional jump|Use of uninitialised|jchuff|ERROR SUMMARY|outsz=" | head -n 30 >> /scratch/2090_jchuff_uninit_ehufco.log
