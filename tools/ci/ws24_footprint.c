#include <dlfcn.h>
#include <errno.h>
#include <libproc.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>
#include <unistd.h>

enum { SET_JETSAM_TASK_LIMIT = 6, GET_MEMLIMIT_PROPERTIES = 8, MEMLIMIT_FATAL = 1 };
struct limits {
    int32_t active;
    uint32_t active_attributes;
    int32_t inactive;
    uint32_t inactive_attributes;
};

int main(int argc, char **argv) {
    if (argc != 3 && argc != 4) return 2;
    int value = atoi(argv[2]);
    if (value <= 0) return 2;

    if (argc == 3 && strcmp(argv[1], "probe") == 0) {
        puts("ready");
        fflush(stdout);
        if (getchar() != 'g') return 2;
        size_t size = (size_t)value * 1024 * 1024;
        volatile unsigned char *buffer = malloc(size);
        if (!buffer) return 3;
        for (size_t i = 0; i < size; i += 4096) buffer[i] = 1;
        sleep(3);
        return buffer[0] != 1;
    }
    if (argc == 3 && strcmp(argv[1], "sample") == 0) {
        struct rusage_info_v4 usage;
        if (proc_pid_rusage(value, RUSAGE_INFO_V4, (rusage_info_t *)&usage) != 0) {
            perror("proc_pid_rusage");
            return 1;
        }
        printf("%llu %llu\n", (unsigned long long)usage.ri_phys_footprint,
            (unsigned long long)usage.ri_lifetime_max_phys_footprint);
        return 0;
    }
    if (argc != 4 || strcmp(argv[1], "limit") != 0) return 2;
    int limit = atoi(argv[3]);
    if (limit <= 0) return 2;
    int (*control)(uint32_t, int32_t, uint32_t, void *, size_t) = dlsym(RTLD_DEFAULT, "memorystatus_control");
    if (!control) {
        fprintf(stderr, "memorystatus_control unavailable: %s\n", dlerror());
        return 1;
    }
    if (control(SET_JETSAM_TASK_LIMIT, value, limit, NULL, 0) < 0) {
        perror("memorystatus_control(SET_JETSAM_TASK_LIMIT)");
        return 1;
    }
    struct limits actual = {0};
    if (control(GET_MEMLIMIT_PROPERTIES, value, 0, &actual, sizeof(actual)) < 0) {
        perror("memorystatus_control(GET_MEMLIMIT_PROPERTIES)");
        return 1;
    }
    printf("pid=%d active=%d attr=%u inactive=%d attr=%u\n", value, actual.active, actual.active_attributes,
        actual.inactive, actual.inactive_attributes);
    return !(limit == actual.active && limit == actual.inactive &&
        (actual.active_attributes & MEMLIMIT_FATAL) && (actual.inactive_attributes & MEMLIMIT_FATAL));
}
