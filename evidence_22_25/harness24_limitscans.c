#include <stdio.h>
#include <stdlib.h>
#include "turbojpeg.h"

#ifndef TJFLAG_LIMITSCANS
#define TJFLAG_LIMITSCANS 2048
#endif

int main(int argc, char **argv) {
    FILE *f = fopen(argv[1], "rb");
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    fseek(f, 0, SEEK_SET);
    unsigned char *buf = malloc(sz);
    fread(buf, 1, sz, f);
    fclose(f);

    tjhandle h = tjInitDecompress();
    int w, h_img, subsamp, cs;
    tjDecompressHeader3(h, buf, sz, &w, &h_img, &subsamp, &cs);
    unsigned char *dst = malloc(w * h_img * 3);
    int rc = tjDecompress2(h, buf, sz, dst, w, 0, h_img, TJPF_RGB, TJFLAG_LIMITSCANS);
    printf("rc=%d | err=%s\n", rc, tjGetErrorStr2(h));
    tjDestroy(h);
    return 0;
}
