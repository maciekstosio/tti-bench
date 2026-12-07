package com.swmansion.startupwork

import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.module.annotations.ReactModule

// The Turbo Module itself is only a doorway. Everything it calls lives in
// libstartupwork.so, built from src/main/cpp, which is the same C and C++ the
// native Android examples are built from.
@ReactModule(name = StartupWorkModule.NAME)
class StartupWorkModule(reactContext: ReactApplicationContext) :
  NativeStartupWorkSpec(reactContext) {

  override fun getName() = NAME

  override fun runStartup(): Boolean {
    nativeRunStartup()
    return true
  }

  override fun runWorkload(iterations: Double): Double =
    nativeRunWorkload(iterations.toInt()).toDouble()

  override fun writeProfile(): Boolean {
    // The app's external files directory is readable with a plain adb pull,
    // so the profile comes off the device without a debuggable build.
    val dir = reactApplicationContext.getExternalFilesDir(null) ?: reactApplicationContext.cacheDir
    return nativeWriteProfile(dir.absolutePath)
  }

  override fun runRest(): Boolean {
    nativeRunRest()
    return true
  }

  private external fun nativeRunStartup()

  private external fun nativeRunWorkload(iterations: Int): Long

  private external fun nativeWriteProfile(dir: String): Boolean

  private external fun nativeRunRest()

  companion object {
    const val NAME = "StartupWork"

    init {
      System.loadLibrary("startupwork")
    }
  }
}
