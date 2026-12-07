cmake_minimum_required(VERSION 3.22.1)
project(startupwork LANGUAGES C CXX)

include(CheckCCompilerFlag)

# shared/ holds the call that writes the profile, one file for both platforms.
# The iOS pod compiles the same one.
set(SHARED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../../shared")

add_library(startupwork SHARED
    jni.cpp
    "${SHARED_DIR}/ProfileDump.c"
    generated/startup.cpp
    generated/cppmodule.cpp
    generated/cmodule.c
    generated/workload.c)
target_include_directories(startupwork PRIVATE generated "${SHARED_DIR}")
target_link_libraries(startupwork log)

# Align the loadable segments to the page size of the device under test. Android
# is moving to 16 KB pages, and a library aligned to 4 KB will not load on a
# 16 KB device at all. NDK r28 and later already default to this, older ones
# need telling.
target_link_options(startupwork PRIVATE
    "-Wl,-z,max-page-size=${DEVICE_PAGE_SIZE}"
    "-Wl,-z,common-page-size=${DEVICE_PAGE_SIZE}")

# STARTUP_MODE arrives from build.gradle, which reads it from the Gradle
# property startup.mode. Each technique has a build that records and a build
# that uses the recording, the same pairs the native Android examples have.
#
#   orderfile_generate   instrument with timestamps, and compile in the call
#                        that writes the profile
#   orderfile_consume    lay the library out according to the recorded order
#   pgo_generate         instrument, and compile in the same call
#   pgo_optimize         recompile everything against the recorded profile

if(STARTUP_MODE STREQUAL "orderfile_generate")
    # The -ftemporal-profile driver flag arrived in LLVM 20. Older NDKs reach
    # the same machinery under its LLVM backend option name, which works but is
    # internal and carries no promise of staying put. clang only accepts the
    # flag next to -fprofile-generate, so the probe has to carry the pair.
    set(CMAKE_REQUIRED_FLAGS "-fprofile-generate")
    set(CMAKE_REQUIRED_LINK_OPTIONS "-fprofile-generate")
    check_c_compiler_flag("-ftemporal-profile" HAVE_FTEMPORAL_PROFILE)
    unset(CMAKE_REQUIRED_FLAGS)
    unset(CMAKE_REQUIRED_LINK_OPTIONS)
    if(HAVE_FTEMPORAL_PROFILE)
        message(STATUS "startupwork: instrumenting with -ftemporal-profile")
        target_compile_options(startupwork PRIVATE -fprofile-generate -ftemporal-profile)
    else()
        message(STATUS "startupwork: no -ftemporal-profile on this NDK, "
                       "falling back to -mllvm -pgo-temporal-instrumentation")
        target_compile_options(startupwork PRIVATE
            -fprofile-generate -mllvm -pgo-temporal-instrumentation)
    endif()
    target_link_options(startupwork PRIVATE -fprofile-generate)
    target_compile_definitions(startupwork PRIVATE STARTUP_GENERATE=1)

elseif(STARTUP_MODE STREQUAL "orderfile_consume")
    if(NOT EXISTS "${ORDER_FILE_PATH}")
        message(FATAL_ERROR
            "startupwork: no order file at ${ORDER_FILE_PATH}. Run "
            "./scripts/generate-order-file.sh android first.")
    endif()
    message(STATUS "startupwork: laying out from ${ORDER_FILE_PATH}")
    # lld names every entry it could not place, which is its verdict on whether
    # the order file still fits the code. The NDK builds with --fatal-warnings,
    # and an order file is expected to drift, so the report stays on and stops
    # being fatal.
    target_link_options(startupwork PRIVATE
        "-Wl,--symbol-ordering-file=${ORDER_FILE_PATH}"
        "-Wl,--no-fatal-warnings")
    # Ninja only sees the inputs CMake tells it about, and a file named inside
    # a linker flag is not one of them. Without this, a regenerated order file
    # would never reach the library.
    set_property(TARGET startupwork APPEND PROPERTY LINK_DEPENDS "${ORDER_FILE_PATH}")

elseif(STARTUP_MODE STREQUAL "pgo_generate")
    message(STATUS "startupwork: instrumenting with -fprofile-generate")
    target_compile_options(startupwork PRIVATE -fprofile-generate "SHELL:-mllvm -static-func-full-module-prefix=false")
    target_link_options(startupwork PRIVATE -fprofile-generate)
    target_compile_definitions(startupwork PRIVATE STARTUP_GENERATE=1)

elseif(STARTUP_MODE STREQUAL "pgo_optimize")
    if(NOT EXISTS "${PROFILE_PATH}")
        message(FATAL_ERROR
            "startupwork: no profile at ${PROFILE_PATH}. Run "
            "./scripts/merge-profiles.sh android first.")
    endif()
    message(STATUS "startupwork: optimising with -fprofile-use=${PROFILE_PATH}")
    target_compile_options(startupwork PRIVATE "-fprofile-use=${PROFILE_PATH}" "SHELL:-mllvm -static-func-full-module-prefix=false")
    target_link_options(startupwork PRIVATE "-fprofile-use=${PROFILE_PATH}")
    # The profile describes the library as it was when recorded. Anything it no
    # longer recognises is reported rather than passed over, because a count
    # that climbs across releases is how you find out the profile went stale.
    target_compile_options(startupwork PRIVATE
        -Wprofile-instr-out-of-date -Wprofile-instr-unprofiled)
    # Same reason as for the order file: the profile's path stays the same when
    # it is merged again, so only a declared dependency rebuilds the objects.
    get_target_property(STARTUP_SOURCES startupwork SOURCES)
    set_property(SOURCE ${STARTUP_SOURCES} APPEND PROPERTY OBJECT_DEPENDS "${PROFILE_PATH}")

else()
    message(STATUS "startupwork: baseline, nothing added")
endif()
