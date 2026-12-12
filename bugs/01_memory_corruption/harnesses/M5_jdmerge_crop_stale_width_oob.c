#include <stdio.h>
#include <stdlib.h>
#include "jpeglib.h"

#ifndef ROOT_DIR
#define ROOT_DIR "/workspace"
#endif

int main(int argc, char **argv) {
    const char *path = argc > 1 ? argv[1]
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
    cinfo.do_fancy_upsampling = FALSE;
    jpeg_start_decompress(&cinfo);

    JDIMENSION x = 0, w = 16;
    jpeg_crop_scanline(&cinfo, &x, &w);
    unsigned char *row = malloc((size_t)cinfo.output_width * (size_t)cinfo.output_components);
    JSAMPROW rp[1] = { row };
    printf("Allocated cropped row buffer: %u bytes\n",
           cinfo.output_width * cinfo.output_components);
    jpeg_read_scanlines(&cinfo, rp, 1);
    jpeg_read_scanlines(&cinfo, rp, 1);
    printf("M5 read 2 scanlines cleanly\n");

    free(row);
    jpeg_destroy_decompress(&cinfo);
    fclose(f);
    return 0;
}
