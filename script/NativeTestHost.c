/* Axiom's development-only Darwin test host, not a shipped product.
 *
 * SwiftPM's documented Darwin test-bundle contract is --test-bundle-path
 * followed by its exported C main(argc, argv). This independently written C
 * adapter uses public CoreFoundation and POSIX loader APIs. Its own real
 * __TEXT,__info_plist identity is needed by native framework preferences.
 * See Docs/NativeTestHost.md for the pinned upstream contract and evidence.
 */
#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static int identity(char *value, size_t capacity) {
    CFBundleRef bundle = CFBundleGetMainBundle();
    CFStringRef identifier = bundle ? CFBundleGetIdentifier(bundle) : NULL;
    if (!identifier || !CFStringGetCString(identifier, value, capacity, kCFStringEncodingUTF8) || !value[0]) {
        fprintf(stderr, "AXIOM_NATIVE_TEST_HOST missing actual main-bundle identifier\n");
        return 0;
    }
    /* Bundle identifiers use this restricted alphabet. Keep receipt JSON
     * unambiguous and reject an incorrectly generated host plist. */
    for (const char *c = value; *c; ++c) {
        if (!((*c >= 'a' && *c <= 'z') || (*c >= 'A' && *c <= 'Z') ||
              (*c >= '0' && *c <= '9') || *c == '.' || *c == '-')) {
            fprintf(stderr, "AXIOM_NATIVE_TEST_HOST invalid bundle identifier\n");
            return 0;
        }
    }
    return 1;
}

int main(int argc, char **argv) {
    setvbuf(stderr, NULL, _IONBF, 0);
    char identifier[1024];
    if (!identity(identifier, sizeof(identifier))) return 78;
    if (argc == 2 && strcmp(argv[1], "--identity") == 0) {
        printf("{\"bundleIdentifier\":\"%s\",\"processID\":%d}\n", identifier, getpid());
        return 0;
    }
    if (argc < 3 || strcmp(argv[1], "--test-bundle-path") != 0) {
        fprintf(stderr, "Usage: swiftpm-testing-helper --test-bundle-path BINARY [original Swift Testing arguments]\n");
        return 64;
    }
    void *image = dlopen(argv[2], RTLD_LAZY | RTLD_FIRST);
    if (!image) {
        fprintf(stderr, "AXIOM_NATIVE_TEST_HOST dlopen failed: %s\n", dlerror());
        return 66;
    }
    dlerror();
    int (*test_main)(int, char **) = (int (*)(int, char **))dlsym(image, "main");
    const char *error = dlerror();
    if (error || !test_main) {
        fprintf(stderr, "AXIOM_NATIVE_TEST_HOST missing test entry point: %s\n", error ? error : "main");
        return 65;
    }
    const char *directory = getenv("AXIOM_NATIVE_TEST_HOST_OUTPUT");
    if (directory) {
        char path[4096];
        int length = snprintf(path, sizeof(path), "%s/host-%d.json", directory, getpid());
        if (length < 0 || (size_t)length >= sizeof(path)) return 74;
        FILE *record = fopen(path, "w");
        if (!record) {
            perror("AXIOM_NATIVE_TEST_HOST receipt");
            return 74;
        }
        int written = fprintf(record,
            "{\"schemaVersion\":1,\"bundleIdentifier\":\"%s\",\"processID\":%d,\"testEntryPointLoaded\":true}\n",
            identifier, getpid());
        int closed = fclose(record);
        if (written < 0 || closed != 0) return 74;
    }
    fprintf(stderr, "AXIOM_NATIVE_TEST_HOST bundleIdentifier=%s processID=%d\n", identifier, getpid());
    /* Forward every original argument and the unmodified result. The Swift
     * Testing entry point owns its async execution and process termination. */
    exit(test_main(argc, argv));
}
