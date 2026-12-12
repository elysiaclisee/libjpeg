#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "turbojpeg.h"

#ifndef ROOT_DIR
#define ROOT_DIR "/workspace"
#endif

static const unsigned char *rfind_marker(const unsigned char *buf, size_t len, unsigned char m) {
    for (size_t i = len >= 2 ? len - 2 : 0; i > 0; i--) {
        if (buf[i] == 0xFF && buf[i + 1] == m) return buf + i;
    }
    return NULL;
}

int main(int argc, char **argv) {
    const char *path = argc > 1 ? argv[1] : ROOT_DIR "/seeds/progressive.jpg";
    FILE *f = fopen(path, "rb");
    if (!f) {
        fprintf(stderr, "Failed to open %s\n", path);
        return 1;
    }
    fseek(f, 0, SEEK_END);
    long sz = ftell(f);
    rewind(f);
    unsigned char *orig = malloc((size_t)sz);
    fread(orig, 1, (size_t)sz, f);
    fclose(f);

    const unsigned char *sos = rfind_marker(orig, (size_t)sz, 0xDA);
    const unsigned char *eoi = rfind_marker(orig, (size_t)sz, 0xD9);
    if (!sos || !eoi || eoi <= sos) {
        free(orig);
        return 1;
    }

    size_t chunk_len = (size_t)(eoi - sos);
    size_t prefix_len = (size_t)(eoi - orig);
    size_t out_len = prefix_len + 505 * chunk_len + 2;
    unsigned char *buf = malloc(out_len);
    memcpy(buf, orig, prefix_len);
    for (int i = 0; i < 505; i++) {
        memcpy(buf + prefix_len + (size_t)i * chunk_len, sos, chunk_len);
    }
    buf[out_len - 2] = 0xFF;
    buf[out_len - 1] = 0xD9;
    free(orig);

    tjhandle h = tjInitDecompress();
    int w = 0, hgt = 0, subsamp = 0, cs = 0;
    if (tjDecompressHeader3(h, buf, (unsigned long)out_len, &w, &hgt, &subsamp, &cs) < 0) {
        printf("HEADER_ERR: %s\n", tjGetErrorStr2(h));
        tjDestroy(h);
        free(buf);
        return 2;
    }

    unsigned char *dst = malloc((size_t)w * (size_t)hgt * 3);
    int flags = 0;
#ifdef TJFLAG_LIMITSCANS
    flags = TJFLAG_LIMITSCANS;
    printf("API_HAS_TJFLAG_LIMITSCANS=1\n");
#else
    printf("API_HAS_TJFLAG_LIMITSCANS=0\n");
#endif
    int rc = tjDecompress2(h, buf, (unsigned long)out_len, dst, w, 0, hgt, TJPF_RGB, flags);
    printf("tjDecompress2(>500 scans) rc=%d err=%s\n", rc, rc < 0 ? tjGetErrorStr2(h) : "NONE");

    free(dst);
    tjDestroy(h);
    free(buf);
    return 0;
}
