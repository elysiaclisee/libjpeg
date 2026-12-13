#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "turbojpeg.h"
int main(void) {
    FILE *f = fopen("/workspace/libjpeg-turbo-2.1.0/testimages/testorig.jpg", "rb");
    fseek(f, 0, SEEK_END); long sz = ftell(f); rewind(f);
    unsigned char *src = malloc(sz); fread(src, 1, sz, f); fclose(f);
    tjhandle h = tjInitTransform();
    tjtransform t; memset(&t, 0, sizeof(t));
    t.op = 8;
    unsigned char *dst = NULL; unsigned long dstSz = 0;
    int rc = tjTransform(h, src, sz, 1, &dst, &dstSz, &t, 0);
    printf("rc=%d\n", rc);
    if (dst) tjFree(dst);
    tjDestroy(h); free(src);
    return 0;
}
