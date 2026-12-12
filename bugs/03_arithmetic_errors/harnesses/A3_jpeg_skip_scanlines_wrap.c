#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>
#include "jpeglib.h"

static void encode_prog_32x32(unsigned char **outbuf, unsigned long *outsize) {
    struct jpeg_compress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_compress(&cinfo);
    jpeg_mem_dest(&cinfo, outbuf, outsize);

    cinfo.image_width = 32;
    cinfo.image_height = 32;
    cinfo.input_components = 3;
    cinfo.in_color_space = JCS_RGB;
    jpeg_set_defaults(&cinfo);
    jpeg_simple_progression(&cinfo);
    jpeg_start_compress(&cinfo, TRUE);

    unsigned char row[32 * 3];
    for (int i = 0; i < 32 * 3; i += 3) {
        row[i] = 100; row[i + 1] = 150; row[i + 2] = 200;
    }
    JSAMPROW rp[1] = { row };
    while (cinfo.next_scanline < cinfo.image_height) {
        jpeg_write_scanlines(&cinfo, rp, 1);
    }
    jpeg_finish_compress(&cinfo);
    jpeg_destroy_compress(&cinfo);
}

int main(void) {
    unsigned char *jbuf = NULL;
    unsigned long jsz = 0;
    encode_prog_32x32(&jbuf, &jsz);

    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_mem_src(&cinfo, jbuf, jsz);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.scale_num = 1;
    cinfo.scale_denom = 8;
    jpeg_start_decompress(&cinfo);

    unsigned char *row = malloc((size_t)cinfo.output_width * (size_t)cinfo.output_components);
    JSAMPROW rp[1] = { row };
    jpeg_read_scanlines(&cinfo, rp, 1);
    printf("Before skip: output_scanline=%u output_height=%u\n",
           cinfo.output_scanline, cinfo.output_height);

    alarm(5); /* Prevent infinite hang in vulnerable builds */
    jpeg_skip_scanlines(&cinfo, UINT_MAX);
    alarm(0);

    printf("After skip(UINT_MAX): output_scanline=%u\n", cinfo.output_scanline);
    free(row);
    jpeg_destroy_decompress(&cinfo);
    free(jbuf);
    return 0;
}
