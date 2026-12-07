plugins { id("com.android.application") }

// The toolchain and the device page size live in gradle.properties so that the
// build and the scripts under scripts/ read the same values.
val ndkPin: String by lazy { property("ndkVersion") as String }
val pageSize: String by lazy { property("orderfiles.pageSize") as String }

// Which layout mechanism the consume build uses. "auto" lets CMake pick the
// best one the pinned NDK supports, and the other two force a route so both can
// be exercised on a toolchain that offers both.
//   ./gradlew ... -Porderfiles.route=orderfile
val route: String = (findProperty("orderfiles.route") as String?) ?: "auto"

android {
    namespace = "com.swmansion.orderfiles"
    compileSdk = 36
    ndkVersion = ndkPin

    defaultConfig {
        applicationId = "com.swmansion.orderfiles"
        minSdk = 24
        targetSdk = 36
        versionCode = 1
        versionName = "1.0"
        ndk { abiFilters += "arm64-v8a" }
        externalNativeBuild {
            cmake {
                arguments += "-DANDROID_STL=c++_shared"
                arguments += "-DDEVICE_PAGE_SIZE=$pageSize"
            }
        }
    }

    externalNativeBuild { cmake { path = file("src/main/cpp/CMakeLists.txt") } }

    buildTypes {
        release {
            isMinifyEnabled = false
            // Signed with the debug key so the APK installs without any
            // keystore setup. This is a demo, not something to ship.
            signingConfig = signingConfigs.getByName("debug")
        }

        create("releaseGenerateOrderFile") {
            initWith(getByName("release"))
            externalNativeBuild { cmake { arguments += "-DORDER_FILE_MODE=generate" } }
        }

        create("releaseConsumeOrderFile") {
            initWith(getByName("release"))
            externalNativeBuild {
                cmake {
                    arguments += "-DORDER_FILE_MODE=consume"
                    arguments += "-DORDER_FILE_ROUTE=$route"
                    arguments += "-DORDER_FILE_PATH=${rootProject.file("config/order.txt")}"
                    arguments += "-DPROFILE_PATH=${rootProject.file("config/merged.profdata")}"
                }
            }
        }
    }
}
