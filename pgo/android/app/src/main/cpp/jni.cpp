#include <jni.h>
#include <android/log.h>
#include <cstdio>
#include "workload.h"

#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "pgo", __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, "pgo", __VA_ARGS__)

#ifdef PGO_GENERATE
extern "C" void __llvm_profile_set_filename(const char *);
extern "C" int __llvm_profile_write_file(void);
#endif

// An Android process is killed rather than exited, so nothing registered with
// atexit runs and the counters are never flushed on their own. The write has
// to be asked for, at a point the app chooses.
static bool write_profile(const char *dir) {
#ifdef PGO_GENERATE
    char path[1024];
    snprintf(path, sizeof(path), "%s/pgo.profraw", dir);
    __llvm_profile_set_filename(path);
    if (__llvm_profile_write_file() != 0) {
        LOGE("profile NOT written to %s", path);
        return false;
    }
    LOGI("PROFILE WRITTEN to %s", path);
    return true;
#else
    (void) dir;
    return false;
#endif
}

extern "C" JNIEXPORT jboolean JNICALL
Java_com_swmansion_pgo_MainActivity_runWorkload(JNIEnv *env, jobject, jstring outDir, jint iterations) {
    long total = pgo_run_workload(iterations);
    LOGI("workload done, total=%ld", total);

    const char *dir = env->GetStringUTFChars(outDir, nullptr);
    bool written = write_profile(dir);
    env->ReleaseStringUTFChars(outDir, dir);
    return written ? JNI_TRUE : JNI_FALSE;
}
