#include <stdio.h>
#include "turbojpeg.h"

int main(void) {
    unsigned char rgb[4 * 4 * 3] = { 0 };
    unsigned char dummy[64] = { 0 };
    tjhandle h = tjInitCompress();
    /* pad=0x40000000 -> strides[0]*ph0 overflows 32-bit signed int in YUV plane offset arithmetic */
    int rc = tjEncodeYUV3(h, rgb, 4, 0, 4, TJPF_RGB, dummy, 0x40000000, TJSAMP_420, 0);
    printf("tjEncodeYUV3 rc=%d\n", rc);
    tjDestroy(h);
    return 0;
}
