#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "turbojpeg.h"

#ifndef ROOT_DIR
#define ROOT_DIR "/workspace"
#endif

int main(int argc, char **argv) {
    const char *path = argc > 1 ? argv[1]
                                : ROOT_DIR "/libjpeg-turbo-2.1.0/testimages/testorig.jpg";
    FILE *f = fopen(path, "rb");
    if (!f) {
        fprintf(stderr, "Failed to open %s\n", path);
        return 1;
    }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    rewind(f);
    unsigned char *src = malloc((size_t)sz);
    fread(src, 1, (size_t)sz, f);
    fclose(f);

    tjhandle h = tjInitTransform();
    tjtransform t;
    memset(&t, 0, sizeof(t));
    t.op = 8; /* Out-of-bounds of xformtypes[8] */

    unsigned char *dst = NULL;
    unsigned long dstSz = 0;
    int rc = tjTransform(h, src, (unsigned long)sz, 1, &dst, &dstSz, &t, 0);
    printf("tjTransform(op=8) rc=%d\n", rc);

    if (dst) tjFree(dst);
    tjDestroy(h);
    free(src);
    return 0;
}
