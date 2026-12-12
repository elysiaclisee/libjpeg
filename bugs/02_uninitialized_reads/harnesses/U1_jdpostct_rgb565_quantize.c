#include <stdio.h>
#include <stdlib.h>
#include "jpeglib.h"

#ifndef ROOT_DIR
#define ROOT_DIR "/workspace"
#endif

int main(int argc, char **argv) {
    int two_pass = argc > 1 ? atoi(argv[1]) : 0;
    const char *path = argc > 2 ? argv[2]
                                : ROOT_DIR "/libjpeg-turbo-2.1.0/testimages/testorig.jpg";
    FILE *f = fopen(path, "rb");
    if (!f) {
        fprintf(stderr, "Failed to open %s\n", path);
        return 1;
    }

    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_stdio_src(&cinfo, f);
    jpeg_read_header(&cinfo, TRUE);

    /* argv[1]=0 triggers 1-pass uninit heap reads (Valgrind); argv[1]=1 triggers 2-pass c_scales[-1] OOB (UBSan/ASan) */
    cinfo.out_color_space = JCS_RGB565;
    cinfo.quantize_colors = TRUE;
    cinfo.two_pass_quantize = two_pass ? TRUE : FALSE;
    jpeg_start_decompress(&cinfo);

    unsigned char *row = malloc((size_t)cinfo.output_width * 4);
    JSAMPROW rp[1] = { row };
    while (cinfo.output_scanline < cinfo.output_height) {
        jpeg_read_scanlines(&cinfo, rp, 1);
    }

    free(row);
    jpeg_destroy_decompress(&cinfo);
    fclose(f);
    printf("U1 finished cleanly (two_pass=%d)\n", two_pass);
    return 0;
}
