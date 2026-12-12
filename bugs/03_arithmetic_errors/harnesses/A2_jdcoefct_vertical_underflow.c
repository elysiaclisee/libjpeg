#include <stdio.h>
#include <stdlib.h>
#include "jpeglib.h"

static void encode_dc_16x8(unsigned char **outbuf, unsigned long *outsize) {
    struct jpeg_compress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_compress(&cinfo);
    jpeg_mem_dest(&cinfo, outbuf, outsize);

    cinfo.image_width = 16;
    cinfo.image_height = 8;
    cinfo.input_components = 3;
    cinfo.in_color_space = JCS_RGB;
    jpeg_set_defaults(&cinfo);
    for (int i = 0; i < 3; i++) {
        cinfo.comp_info[i].h_samp_factor = 1;
        cinfo.comp_info[i].v_samp_factor = 1;
    }

    static jpeg_scan_info dc_scan = { 3, {0, 1, 2}, 0, 0, 0, 0 };
    cinfo.scan_info = &dc_scan;
    cinfo.num_scans = 1;
    jpeg_start_compress(&cinfo, TRUE);

    unsigned char row[16 * 3];
    for (int i = 0; i < 16 * 3; i += 3) {
        row[i] = 120; row[i + 1] = 130; row[i + 2] = 140;
    }
    JSAMPROW rp[1] = { row };
    while (cinfo.next_scanline < cinfo.image_height) {
        jpeg_write_scanlines(&cinfo, rp, 1);
    }
    jpeg_finish_compress(&cinfo);
    jpeg_destroy_compress(&cinfo);
}

int main(int argc, char **argv) {
    int nosmooth = argc > 1 ? atoi(argv[1]) : 0;
    unsigned char *jbuf = NULL;
    unsigned long jsz = 0;
    encode_dc_16x8(&jbuf, &jsz);

    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_mem_src(&cinfo, jbuf, jsz);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.do_block_smoothing = nosmooth ? FALSE : TRUE;
    jpeg_start_decompress(&cinfo);

    unsigned char *row = malloc((size_t)cinfo.output_width * (size_t)cinfo.output_components);
    JSAMPROW rp[1] = { row };
    while (cinfo.output_scanline < cinfo.output_height) {
        jpeg_read_scanlines(&cinfo, rp, 1);
    }

    free(row);
    jpeg_finish_decompress(&cinfo);
    jpeg_destroy_decompress(&cinfo);
    free(jbuf);
    printf("A2 finished cleanly (nosmooth=%d)\n", nosmooth);
    return 0;
}
