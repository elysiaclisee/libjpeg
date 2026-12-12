#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "turbojpeg.h"

#ifndef ROOT_DIR
#define ROOT_DIR "/workspace"
#endif

static int fail_filter(short *coeffs, tjregion arrayRegion, tjregion planeRegion,
                       int componentID, int transformID, tjtransform *transform) {
    (void)coeffs; (void)arrayRegion; (void)planeRegion;
    (void)componentID; (void)transformID; (void)transform;
    return -1;
}

int main(int argc, char **argv) {
    const char *path = argc > 1 ? argv[1]
                                : ROOT_DIR "/seeds_baseline/baseline.jpg";
    FILE *f = fopen(path, "rb");
    if (!f) {
        fprintf(stderr, "Failed to open %s\n", path);
        return 1;
    }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    rewind(f);

    /* Inject 5000-byte COM marker after SOI so output exceeds 4096-byte buffer and triggers realloc */
    unsigned long total_sz = (unsigned long)sz + 5004;
    unsigned char *src = malloc(total_sz);
    fread(src, 1, 2, f);
    src[2] = 0xFF;
    src[3] = 0xFE;
    src[4] = (unsigned char)(5002 >> 8);
    src[5] = (unsigned char)(5002 & 0xFF);
    memset(src + 6, 'A', 5000);
    fread(src + 5006, 1, (size_t)(sz - 2), f);
    fclose(f);

    tjhandle h = tjInitTransform();
    tjtransform t;
    memset(&t, 0, sizeof(t));
    t.customFilter = fail_filter;
    unsigned char *dst = NULL;
    unsigned long dstSize = 0;

    int rc = tjTransform(h, src, total_sz, 1, &dst, &dstSize, &t, 0);
    printf("tjTransform rc=%d dst=%p dstSize=%lu\n", rc, (void *)dst, dstSize);
    if (dst) tjFree(dst);

    tjDestroy(h);
    free(src);
    return 0;
}
