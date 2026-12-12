#include <stdio.h>
#include <stdlib.h>
#include "turbojpeg.h"

int main(void) {
    unsigned char *rgb = calloc(100 * 100 * 3, 1);
    tjhandle ch = tjInitCompress();
    unsigned char *jbuf = NULL;
    unsigned long jsz = 0;
    tjCompress2(ch, rgb, 100, 0, 100, TJPF_RGB, &jbuf, &jsz, TJSAMP_420, 85, 0);
    tjDestroy(ch);
    free(rgb);

    tjhandle dh = tjInitDecompress();
    unsigned long yuvSz = tjBufSizeYUV2(50, 4, 50, TJSAMP_420);
    unsigned char *yuv = malloc(yuvSz);
    printf("Allocated scaled 50x50 4:2:0 YUV buffer: %lu bytes\n", yuvSz);
    int rc = tjDecompressToYUV2(dh, jbuf, jsz, yuv, 0, 4, 50, 0);
    printf("tjDecompressToYUV2 rc=%d\n", rc);

    free(yuv);
    tjFree(jbuf);
    tjDestroy(dh);
    return 0;
}
