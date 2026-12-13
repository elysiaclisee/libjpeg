#include <stdio.h>
#include <stddef.h>
#include <string.h>
#include "jpeglib.h"
#include "jpegint.h"
#include "jdsample.h"
int main(void) {
    FILE *f = fopen("/workspace/libjpeg-turbo-2.1.0/testimages/testorig.jpg", "rb");
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_stdio_src(&cinfo, f);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.do_fancy_upsampling = FALSE;
    jpeg_start_decompress(&cinfo);
    unsigned char *raw = (unsigned char *)cinfo.upsample;
    unsigned char before[256];
    memcpy(before, raw, 256);
    JDIMENSION x = 0, w = 1;
    jpeg_crop_scanline(&cinfo, &x, &w);
    int corrupted_bytes = 0;
    for (int i = 88; i < (int)sizeof(my_upsampler) && i < 256; i++) {
        if (raw[i] != before[i]) corrupted_bytes++;
    }
    printf("sizeof(my_upsampler)=%zu; bytes corrupted past offset 88 (outside my_merged_upsampler) in JPOOL_IMAGE slab: %d\n",
           sizeof(my_upsampler), corrupted_bytes);
    jpeg_destroy_decompress(&cinfo); fclose(f);
    return 0;
}
