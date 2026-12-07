#include <jni.h>
#include <android/log.h>
#include <cstdio>
#include <climits>
#include "startup.h"

#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "orderfiles", __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, "orderfiles", __VA_ARGS__)

#ifdef ORDER_FILE
extern "C" int __llvm_profile_set_filename(const char *);
extern "C" int __llvm_profile_initialize_file(void);
extern "C" int __llvm_profile_dump(void);
#endif

// Writes the profile at the point we consider startup finished. That call is
// what defines the window being measured, which is why it is made by hand.
static bool dump_profile(const char *cache_dir) {
#ifdef ORDER_FILE
    char path[PATH_MAX];
    std::snprintf(path, sizeof(path), "%s/orderfiles.profraw", cache_dir);
    __llvm_profile_set_filename(path);
    __llvm_profile_initialize_file();
    if (__llvm_profile_dump() != 0) {
        LOGE("profile NOT written to %s", path);
        return false;
    }
    LOGI("PROFILE WRITTEN to %s", path);
    return true;
#else
    (void) cache_dir;
    return false;
#endif
}

extern "C" JNIEXPORT jboolean JNICALL
Java_com_swmansion_orderfiles_MainActivity_runStartup(JNIEnv *env, jobject, jstring cacheDir) {
    startup_sequence();

    const char *dir = env->GetStringUTFChars(cacheDir, nullptr);
    bool written = dump_profile(dir);
    env->ReleaseStringUTFChars(cacheDir, dir);

    post_dump_sequence();
    LOGI("startup complete");
    return written ? JNI_TRUE : JNI_FALSE;
}
