#include <stdio.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef BUILD_DIR
#define BUILD_DIR "/workspace/libjpeg-turbo-2.0.90/build-asan"
#endif

#ifndef ROOT_DIR
#define ROOT_DIR "/workspace"
#endif

static int run_jpegtran(char *const argv[]) {
    pid_t pid = fork();
    if (pid == 0) {
        execv(argv[0], argv);
        _exit(127);
    }
    int status = 0;
    waitpid(pid, &status, 0);
    return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
}

int main(void) {
    const char *prog_jpg = ROOT_DIR "/seeds/progressive.jpg";
    const char *base_jpg = ROOT_DIR "/seeds_baseline/baseline.jpg";

    char bin[512];
    snprintf(bin, sizeof(bin), "%s/jpegtran-static", BUILD_DIR);
    if (access(bin, X_OK) != 0) snprintf(bin, sizeof(bin), "%s/jpegtran", BUILD_DIR);

    char *const args1[] = { bin, "-maxscans", "2", "-outfile", "/dev/null", (char *)prog_jpg, NULL };
    int rc1 = run_jpegtran(args1);

    char *const args2[] = {
        bin, "-maxscans", "2", "-drop", "+0+0", (char *)prog_jpg,
        "-outfile", "/dev/null", (char *)base_jpg, NULL
    };
    int rc2 = run_jpegtran(args2);

    printf("jpegtran -maxscans 2 (src=prog)      exit=%d (expected 1)\n", rc1);
    printf("jpegtran -maxscans 2 -drop +0+0 prog exit=%d (bypass=0)\n", rc2);
    return (rc1 != 0 && rc2 == 0) ? 0 : 1;
}
