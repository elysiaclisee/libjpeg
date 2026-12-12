#include <stdio.h>
#include <stdlib.h>
#include "turbojpeg.h"

int main(int argc, char **argv) {
    if (argc < 2) {
        fprintf(stderr, "Usage: %s <16bit.ppm>\n", argv[0]);
        return 2;
    }
    int width = 0, height = 0;
    int pixelFormat = TJPF_GRAY;
    unsigned char *img = tjLoadImage(argv[1], &width, 1, &height, &pixelFormat, 0);
    if (!img) {
        printf("tjLoadImage safely rejected input: %s\n", tjGetErrorStr());
        return 0;
    }
    printf("tjLoadImage loaded %dx%d (pixelFormat=%d)\n", width, height, pixelFormat);
    tjFree(img);
    return 0;
}
