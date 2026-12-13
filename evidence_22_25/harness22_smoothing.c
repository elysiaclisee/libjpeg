#include <stdio.h>
#include <stdlib.h>
#include "jpeglib.h"

int main(int argc, char **argv) {
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    FILE *infile = fopen(argv[1], "rb");
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);
    jpeg_stdio_src(&cinfo, infile);
    jpeg_read_header(&cinfo, TRUE);
    cinfo.buffered_image = TRUE;
    jpeg_start_decompress(&cinfo);

    printf("input_scan_number = %d\n", cinfo.input_scan_number);
    jpeg_start_output(&cinfo, cinfo.input_scan_number);
    JSAMPARRAY buf = (*cinfo.mem->alloc_sarray)((j_common_ptr)&cinfo, JPOOL_IMAGE, cinfo.output_width * cinfo.output_components, 1);
    while (cinfo.output_scanline < cinfo.output_height) {
        jpeg_read_scanlines(&cinfo, buf, 1);
    }
    jpeg_finish_output(&cinfo);
    fclose(infile);
    return 0;
}
