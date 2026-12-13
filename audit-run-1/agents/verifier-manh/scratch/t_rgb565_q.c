#include <stdio.h>
#include <stdlib.h>
#include "jpeglib.h"
int main(int argc, char **argv) {
    int two_pass = argc > 1 ? atoi(argv[1]) : 0;
    FILE *f = fopen("/workspace/libjpeg-turbo-2.1.0/testimages/testorig.jpg", "rb");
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
