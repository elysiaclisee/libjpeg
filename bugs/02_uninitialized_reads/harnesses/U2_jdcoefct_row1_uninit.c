#include <stdio.h>
#include <stdlib.h>
#include "jpeglib.h"

static void encode_3scan_dc_32x32(unsigned char **outbuf, unsigned long *outsize) {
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
    for (int i = 0; i < 3; i++) {
        cinfo.comp_info[i].h_samp_factor = 1;
        cinfo.comp_info[i].v_samp_factor = 1;
    }

    static jpeg_scan_info scans[3] = {
        { 1, {0}, 0, 0, 0, 0 },
        { 1, {1}, 0, 0, 0, 0 },
        { 1, {2}, 0, 0, 0, 0 }
    };
    cinfo.scan_info = scans;
    cinfo.num_scans = 3;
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
    encode_3scan_dc_32x32(&jbuf, &jsz);

    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_mem_src(&cinfo, jbuf, jsz);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.buffered_image = TRUE;
    jpeg_start_decompress(&cinfo);

    int ret;
    while ((ret = jpeg_consume_input(&cinfo)) != JPEG_REACHED_EOI) {
        if (ret == JPEG_REACHED_SOS && cinfo.input_scan_number == 3) break;
    }

    jpeg_start_output(&cinfo, 2);
    unsigned char *row = malloc((size_t)cinfo.output_width * (size_t)cinfo.output_components);
    JSAMPROW rp[1] = { row };
    while (cinfo.output_scanline < cinfo.output_height) {
        jpeg_read_scanlines(&cinfo, rp, 1);
    }
    jpeg_finish_output(&cinfo);

    free(row);
    jpeg_destroy_decompress(&cinfo);
    free(jbuf);
    printf("U2 buffered_image run finished\n");
    return 0;
}
