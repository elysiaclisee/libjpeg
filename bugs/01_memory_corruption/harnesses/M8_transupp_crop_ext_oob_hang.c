#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>
#include "jpeglib.h"

#ifndef BUILD_DIR
#define BUILD_DIR "/workspace/libjpeg-turbo-2.1.0/build-asan"
#endif

static void create_4x8_jpg(const char *path) {
    FILE *f = fopen(path, "wb");
    if (!f) exit(1);

    struct jpeg_compress_struct cinfo;
    struct jpeg_error_mgr jerr;
    cinfo.err = jpeg_std_error(&jerr);
    jpeg_create_compress(&cinfo);
    jpeg_stdio_dest(&cinfo, f);

    cinfo.image_width = 4;
    cinfo.image_height = 8;
    cinfo.input_components = 1;
    cinfo.in_color_space = JCS_GRAYSCALE;
    jpeg_set_defaults(&cinfo);
    jpeg_start_compress(&cinfo, TRUE);

    unsigned char row[4] = { 128, 128, 128, 128 };
    JSAMPROW rp[1] = { row };
    while (cinfo.next_scanline < cinfo.image_height) {
        jpeg_write_scanlines(&cinfo, rp, 1);
    }
    jpeg_finish_compress(&cinfo);
    jpeg_destroy_compress(&cinfo);
    fclose(f);
}

static int run_jpegtran(const char *crop_arg, const char *jpg_path, unsigned int timeout_sec) {
    char bin[512];
    snprintf(bin, sizeof(bin), "%s/jpegtran-static", BUILD_DIR);
    if (access(bin, X_OK) != 0) {
        snprintf(bin, sizeof(bin), "%s/jpegtran", BUILD_DIR);
    }

    pid_t pid = fork();
    if (pid == 0) {
        if (timeout_sec > 0) alarm(timeout_sec);
        char *const args[] = { bin, "-crop", (char *)crop_arg, "-outfile", "/dev/null", (char *)jpg_path, NULL };
        execv(bin, args);
        _exit(127);
    }
    int status = 0;
    waitpid(pid, &status, 0);
    if (WIFEXITED(status)) return WEXITSTATUS(status);
    if (WIFSIGNALED(status)) return 128 + WTERMSIG(status);
    return -1;
}

int main(void) {
    const char *jpg_path = "/tmp/m8_g4x8.jpg";
    create_4x8_jpg(jpg_path);

    printf("--- do_crop_ext_flat (-crop 32fx8+0+0) ---\n");
    int rc_flat = run_jpegtran("32fx8+0+0", jpg_path, 0);
    printf("EXIT_FLAT=%d\n", rc_flat);

    printf("--- do_crop_ext_reflect (-crop 32rx8+0+0, alarm 2s) ---\n");
    int rc_reflect = run_jpegtran("32rx8+0+0", jpg_path, 2);
    printf("EXIT_REFLECT=%d (142=SIGALRM infinite-loop timeout)\n", rc_reflect);
    return (rc_flat != 0 || rc_reflect != 0) ? 1 : 0;
}
