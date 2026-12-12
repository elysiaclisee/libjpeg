#include <stdio.h>
#include "jpeglib.h"
#include "jmemsys.h"

int main(void) {
    struct jpeg_decompress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_decompress(&cinfo);

    cinfo.mem->max_memory_to_use = -1000L;
    size_t avail = jpeg_mem_available((j_common_ptr)&cinfo, 1024, 1000000000UL, 0);
    printf("max_memory_to_use=%ld -> jpeg_mem_available=%zu (0x%zx)\n",
           cinfo.mem->max_memory_to_use, avail, avail);

    jpeg_destroy_decompress(&cinfo);
    return 0;
}
