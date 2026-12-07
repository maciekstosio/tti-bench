#include <jni.h>
#include <android/log.h>
#include "ProfileDump.h"
#include "startup.h"
#include "workload.h"

#define LOGI(...) __android_log_print(ANDROID_LOG_INFO, "startupwork", __VA_ARGS__)

extern "C" {

JNIEXPORT void JNICALL
Java_com_swmansion_startupwork_StartupWorkModule_nativeRunStartup(JNIEnv *, jobject) {
    startup_sequence();
}

JNIEXPORT jlong JNICALL
Java_com_swmansion_startupwork_StartupWorkModule_nativeRunWorkload(JNIEnv *, jobject, jint iterations) {
    return pgo_run_workload(iterations);
}

JNIEXPORT jboolean JNICALL
Java_com_swmansion_startupwork_StartupWorkModule_nativeWriteProfile(JNIEnv *env, jobject, jstring dir) {
    const char *path = env->GetStringUTFChars(dir, nullptr);
    bool written = startup_write_profile(path);
    env->ReleaseStringUTFChars(dir, path);
    LOGI("profile written: %d", written);
    return written ? JNI_TRUE : JNI_FALSE;
}

JNIEXPORT void JNICALL
Java_com_swmansion_startupwork_StartupWorkModule_nativeRunRest(JNIEnv *, jobject) {
    post_dump_sequence();
    LOGI("startup complete");
}

}
