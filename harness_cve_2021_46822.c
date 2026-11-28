#include <stdio.h>
#include <stdlib.h>
#include <turbojpeg.h>

int main(int argc, char **argv) {
    if (argc < 2) return 1;
    int width = 0, height = 0;
    int pixelFormat = TJPF_GRAY;
    unsigned char *imgBuf = tjLoadImage(argv[1], &width, 1, &height, &pixelFormat, 0);
    if (!imgBuf) {
        fprintf(stderr, "tjLoadImage error: %s\n", tjGetErrorStr());
        return 1;
    }
    printf("Loaded OK: %dx%d, pixelFormat=%d\n", width, height, pixelFormat);
    tjFree(imgBuf);
    return 0;
}
