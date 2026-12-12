#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef BUILD_DIR
#define BUILD_DIR "/workspace/libjpeg-turbo-2.0.90/build-asan"
#endif

#ifndef ROOT_DIR
#define ROOT_DIR "/workspace"
#endif

static int run_djpeg(char *const argv[]) {
    pid_t pid = fork();
    if (pid == 0) {
        execv(argv[0], argv);
        _exit(127);
    }
    int status = 0;
    waitpid(pid, &status, 0);
    return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
}

int main(int argc, char **argv) {
    const char *prog_jpg = argc > 1 ? argv[1] : ROOT_DIR "/seeds/progressive.jpg";
    char bin[512];
    snprintf(bin, sizeof(bin), "%s/djpeg-static", BUILD_DIR);
    if (access(bin, X_OK) != 0) snprintf(bin, sizeof(bin), "%s/djpeg", BUILD_DIR);

    char *const args1[] = { bin, "-maxscans", "2", "-outfile", "/dev/null", (char *)prog_jpg, NULL };
    int rc1 = run_djpeg(args1);

    char *const args2[] = { bin, "-maxscans", "2", "-verbose", "-outfile", "/dev/null", (char *)prog_jpg, NULL };
    int rc2 = run_djpeg(args2);

    printf("djpeg -maxscans 2           exit=%d (expected 1)\n", rc1);
    printf("djpeg -maxscans 2 -verbose  exit=%d (bypass=0)\n", rc2);
    return (rc1 != 0 && rc2 == 0) ? 0 : 1;
}
