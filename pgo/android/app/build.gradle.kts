plugins { id("com.android.application") }

val ndkPin: String by lazy { property("ndkVersion") as String }

// Which instrumentation family to use, "ir" or "frontend". The same value has
// to be used for the instrumented build and the optimised one.
val family: String = (findProperty("pgo.family") as String?) ?: "ir"

android {
    namespace = "com.swmansion.pgo"
    compileSdk = 36
    ndkVersion = ndkPin

    defaultConfig {
        applicationId = "com.swmansion.pgo"
        minSdk = 24
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
        ndk { abiFilters += "arm64-v8a" }
        externalNativeBuild {
            cmake {
                arguments += "-DANDROID_STL=c++_shared"
                // Android is moving to 16 KB pages and a 4 KB aligned library
                // will not load at all on a 16 KB device.
                arguments += "-DCMAKE_SHARED_LINKER_FLAGS=-Wl,-z,max-page-size=16384"
            }
        }
    }

    externalNativeBuild { cmake { path = file("src/main/cpp/CMakeLists.txt") } }

    buildTypes {
        release {
            isMinifyEnabled = false
            signingConfig = signingConfigs.getByName("debug")
        }

        create("releaseGenerate") {
            initWith(getByName("release"))
            externalNativeBuild {
                cmake {
                    arguments += "-DPGO_MODE=generate"
                    arguments += "-DPGO_FAMILY=$family"
                }
            }
        }

        create("releaseOptimize") {
            initWith(getByName("release"))
            externalNativeBuild {
                cmake {
                    arguments += "-DPGO_MODE=use"
                    arguments += "-DPGO_FAMILY=$family"
                    arguments += "-DPGO_PROFILE=${rootProject.file("config/merged-$family.profdata")}"
                }
            }
        }
    }
}
