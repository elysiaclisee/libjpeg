#include <stdio.h>
#include "turbojpeg.h"

int main(void) {
    unsigned long sz = tjBufSize(65536, 65536, TJSAMP_444);
    printf("tjBufSize(65536, 65536, TJSAMP_444) = %lu\n", sz);
    return 0;
}
