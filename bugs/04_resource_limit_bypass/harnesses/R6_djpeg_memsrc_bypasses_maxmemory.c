#define _DEFAULT_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <sys/resource.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef BUILD_DIR
#define BUILD_DIR "/workspace/libjpeg-turbo-2.0.90/build-asan"
#endif

#ifndef ROOT_DIR
#define ROOT_DIR "/workspace"
#endif

int main(void) {
    const char *base_jpg = ROOT_DIR "/seeds_baseline/baseline.jpg";
    const char *pad_path = "/tmp/r6_padded_8mb.jpg";

    FILE *fin = fopen(base_jpg, "rb");
    if (!fin) {
        fprintf(stderr, "Failed to open %s\n", base_jpg);
        return 1;
    }
    fseek(fin, 0, SEEK_END);
    long base_sz = ftell(fin);
    rewind(fin);
    unsigned char *base = malloc((size_t)base_sz);
    fread(base, 1, (size_t)base_sz, fin);
    fclose(fin);

    FILE *fout = fopen(pad_path, "wb");
    if (!fout) {
        free(base);
        return 1;
    }
    fwrite(base, 1, (size_t)base_sz, fout);
    free(base);
    size_t pad_bytes = 8 * 1024 * 1024;
    unsigned char *zeros = calloc(pad_bytes, 1);
    fwrite(zeros, 1, pad_bytes, fout);
    free(zeros);
    fclose(fout);

    char bin[512];
    snprintf(bin, sizeof(bin), "%s/djpeg-static", BUILD_DIR);
    if (access(bin, X_OK) != 0) snprintf(bin, sizeof(bin), "%s/djpeg", BUILD_DIR);

    pid_t pid = fork();
    if (pid == 0) {
        char *const args[] = { bin, "-maxmemory", "1m", "-memsrc", "-outfile", "/dev/null", (char *)pad_path, NULL };
        execv(bin, args);
        _exit(127);
    }

    int status = 0;
    struct rusage ru;
    wait4(pid, &status, 0, &ru);
    int rc = WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
    printf("input_bytes=%ld maxmemory=1m exit=%d peak_rss_kb=%ld\n",
           base_sz + (long)pad_bytes, rc, ru.ru_maxrss);
    return rc;
}
