#include <stdio.h>
#include <stdlib.h>
#include "jpeglib.h"

#ifndef ROOT_DIR
#define ROOT_DIR "/workspace"
#endif

int main(int argc, char **argv) {
    const char *path = argc > 1 ? argv[1]
                                : ROOT_DIR "/clusterfuzz-testcase-5728375846731776.txt";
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
    cinfo.do_block_smoothing = TRUE;
    jpeg_start_decompress(&cinfo);

    size_t row_stride = (size_t)cinfo.output_width * (size_t)cinfo.output_components;
    unsigned char *row = malloc(row_stride > 0 ? row_stride : 1);
    JSAMPROW rp[1] = { row };
    while (cinfo.output_scanline < cinfo.output_height) {
        jpeg_read_scanlines(&cinfo, rp, 1);
    }

    free(row);
    jpeg_finish_decompress(&cinfo);
    jpeg_destroy_decompress(&cinfo);
    fclose(f);
    printf("U3 finished cleanly (run under Valgrind Memcheck on 2.0.90 vs 2.1.0)\n");
    return 0;
}
