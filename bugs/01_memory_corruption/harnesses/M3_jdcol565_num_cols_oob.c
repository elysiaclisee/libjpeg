#include <stdio.h>
#include <stdlib.h>
#include "jpeglib.h"

static void encode_1x4_gray(unsigned char **outbuf, unsigned long *outsize) {
    struct jpeg_compress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_compress(&cinfo);
    jpeg_mem_dest(&cinfo, outbuf, outsize);

    cinfo.image_width = 1;
    cinfo.image_height = 4;
    cinfo.input_components = 1;
    cinfo.in_color_space = JCS_GRAYSCALE;
    jpeg_set_defaults(&cinfo);
    cinfo.comp_info[0].h_samp_factor = 1;
    cinfo.comp_info[0].v_samp_factor = 4;
    jpeg_start_compress(&cinfo, TRUE);

    unsigned char pix[4] = { 10, 20, 30, 40 };
    for (int y = 0; y < 4; y++) {
        JSAMPROW rp[1] = { &pix[y] };
        jpeg_write_scanlines(&cinfo, rp, 1);
    }
    jpeg_finish_compress(&cinfo);
    jpeg_destroy_compress(&cinfo);
}

int main(void) {
    unsigned char *jbuf = NULL;
    unsigned long jsz = 0;
    encode_1x4_gray(&jbuf, &jsz);

    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_mem_src(&cinfo, jbuf, jsz);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.out_color_space = JCS_RGB565;
    cinfo.quantize_colors = FALSE;
    jpeg_start_decompress(&cinfo);

    unsigned char *buf = calloc(16, 1);
    JSAMPROW rows[4] = { buf, buf + 2, buf + 4, buf + 6 };
    printf("Calling jpeg_read_scanlines(4) w=%u h=%u max_v=%d\n",
           cinfo.output_width, cinfo.output_height, cinfo.max_v_samp_factor);
    jpeg_read_scanlines(&cinfo, rows, 4);
    printf("M3 finished cleanly\n");

    free(buf);
    jpeg_destroy_decompress(&cinfo);
    free(jbuf);
    return 0;
}
