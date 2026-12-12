#define _POSIX_C_SOURCE 200809L
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <time.h>
#include "jpeglib.h"

#ifndef ROOT_DIR
#define ROOT_DIR "/workspace"
#endif

int main(int argc, char **argv) {
    const char *path = argc > 1 ? argv[1] : ROOT_DIR "/seeds_baseline/baseline.jpg";
    FILE *f = fopen(path, "rb");
    if (!f) {
        fprintf(stderr, "Failed to open %s\n", path);
        return 1;
    }
    fseek(f, 0, SEEK_END);
    long base_sz = ftell(f);
    rewind(f);
    unsigned char *base = malloc((size_t)base_sz);
    fread(base, 1, (size_t)base_sz, f);
    fclose(f);

    const int counts[4] = { 5000, 10000, 20000, 40000 };
    for (int k = 0; k < 4; k++) {
        int n = counts[k];
        size_t total_sz = (size_t)base_sz + (size_t)n * 4;
        unsigned char *buf = malloc(total_sz);
        buf[0] = base[0];
        buf[1] = base[1];
        for (int i = 0; i < n; i++) {
            size_t off = 2 + (size_t)i * 4;
            buf[off] = 0xFF;
            buf[off + 1] = 0xFE;
            buf[off + 2] = 0x00;
            buf[off + 3] = 0x02;
        }
        memcpy(buf + 2 + (size_t)n * 4, base + 2, (size_t)(base_sz - 2));

        struct timespec t0, t1;
        clock_gettime(CLOCK_MONOTONIC, &t0);

        struct jpeg_decompress_struct cinfo;
        struct jpeg_error_mgr jerr;
        cinfo.err = jpeg_std_error(&jerr);
        jpeg_create_decompress(&cinfo);
        cinfo.mem->max_memory_to_use = 1024L * 1024L; /* 1 MB limit */
        jpeg_save_markers(&cinfo, JPEG_COM, 0xFFFF);
        jpeg_mem_src(&cinfo, buf, (unsigned long)total_sz);
        jpeg_read_header(&cinfo, TRUE);
        jpeg_destroy_decompress(&cinfo);

        clock_gettime(CLOCK_MONOTONIC, &t1);
        double ms = (double)(t1.tv_sec - t0.tv_sec) * 1000.0 +
                    (double)(t1.tv_nsec - t0.tv_nsec) / 1e6;
        struct rusage ru;
        getrusage(RUSAGE_SELF, &ru);
        printf("markers=%d file_bytes=%zu time_ms=%.2f peak_rss_kb=%ld\n",
               n, total_sz, ms, ru.ru_maxrss);
        free(buf);
    }

    free(base);
    return 0;
}
