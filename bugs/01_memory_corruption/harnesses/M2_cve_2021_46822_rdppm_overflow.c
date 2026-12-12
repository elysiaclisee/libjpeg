#include <stdio.h>
#include <stdlib.h>
#include "turbojpeg.h"

static int write_16bit_ppm(const char *path) {
    FILE *f = fopen(path, "wb");
    if (!f) return -1;
    fprintf(f, "P6\n16 4\n65535\n");
    for (int i = 0; i < 16 * 4; i++) {
        unsigned char px[6] = { 0x01, 0x00, 0x02, 0x00, 0x03, 0x00 };
        fwrite(px, 1, sizeof(px), f);
    }
    fclose(f);
    return 0;
}

int main(int argc, char **argv) {
    const char *path = argc > 1 ? argv[1] : "/tmp/m2_16bit.ppm";
    if (argc <= 1 && write_16bit_ppm(path) != 0) {
        fprintf(stderr, "Failed to write %s\n", path);
        return 1;
    }

    int width = 0, height = 0;
    int pixelFormat = TJPF_GRAY;
    unsigned char *img = tjLoadImage(path, &width, 1, &height, &pixelFormat, 0);
    if (!img) {
        printf("tjLoadImage safely rejected input: %s\n", tjGetErrorStr());
        return 0;
    }
    printf("tjLoadImage loaded %dx%d (pixelFormat=%d)\n", width, height, pixelFormat);
    tjFree(img);
    return 0;
}
