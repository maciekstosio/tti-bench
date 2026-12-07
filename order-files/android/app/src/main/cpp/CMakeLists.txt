cmake_minimum_required(VERSION 3.22.1)
project(orderfiles LANGUAGES C CXX)

include(CheckCCompilerFlag)
include(CheckLinkerFlag)

add_library(orderfiles SHARED jni.cpp startup.cpp cppmodule.cpp cmodule.c)
target_link_libraries(orderfiles log)

# Align the loadable segments to the page size of the device under test. Android
# is moving to 16 KB pages, and a library aligned to 4 KB will not load on a
# 16 KB device at all. NDK r28 and later already default to this, older ones
# need telling, and setting it everywhere keeps the three variants comparable.
target_link_options(orderfiles PRIVATE
    "-Wl,-z,max-page-size=${DEVICE_PAGE_SIZE}"
    "-Wl,-z,common-page-size=${DEVICE_PAGE_SIZE}")

# ORDER_FILE_MODE is set by the Gradle build type:
#   generate  instrument, and compile in the profile-writing call
#   consume   lay the library out according to the recorded startup order
#
# Which flags exist depends on the LLVM the NDK ships, so everything below is
# detected rather than assumed. Feature detection beats comparing versions here,
# because NDK numbers and LLVM numbers do not move together. Run
# ./scripts/capabilities.sh to see the same answers outside a build.

if(ORDER_FILE_MODE STREQUAL "generate")
    # The -ftemporal-profile driver flag arrived in LLVM 20. Older NDKs reach
    # the same machinery under its LLVM backend option name, which works but is
    # internal and carries no promise of staying put.
    # clang only accepts the flag next to -fprofile-generate and rejects it on
    # its own, so the probe has to carry the pair, or every NDK looks too old.
    set(CMAKE_REQUIRED_FLAGS "-fprofile-generate")
    set(CMAKE_REQUIRED_LINK_OPTIONS "-fprofile-generate")
    check_c_compiler_flag("-ftemporal-profile" HAVE_FTEMPORAL_PROFILE)
    unset(CMAKE_REQUIRED_FLAGS)
    unset(CMAKE_REQUIRED_LINK_OPTIONS)
    if(HAVE_FTEMPORAL_PROFILE)
        message(STATUS "orderfiles: instrumenting with -ftemporal-profile")
        target_compile_options(orderfiles PRIVATE -fprofile-generate -ftemporal-profile)
    else()
        message(STATUS "orderfiles: no -ftemporal-profile on this NDK, "
                       "falling back to -mllvm -pgo-temporal-instrumentation")
        target_compile_options(orderfiles PRIVATE
            -fprofile-generate -mllvm -pgo-temporal-instrumentation)
    endif()
    target_link_options(orderfiles PRIVATE -fprofile-generate)
    target_compile_definitions(orderfiles PRIVATE ORDER_FILE=1)

elseif(ORDER_FILE_MODE STREQUAL "consume")
    # There are two ways to get the layout in, and which one is available also
    # depends on the NDK.
    #
    #   linker     lld from NDK r30 onwards clusters the functions itself from
    #              the merged profile, so no order file is generated or kept in
    #              sync, and no symbol names have to be matched up.
    #   orderfile  older lld takes a finished list of symbols instead.
    #
    # ORDER_FILE_ROUTE picks between them. The default, auto, takes the linker
    # route wherever it exists, and the two explicit values force one route so
    # that a toolchain offering both can be made to demonstrate either.
    if(NOT ORDER_FILE_ROUTE)
        set(ORDER_FILE_ROUTE "auto")
    endif()

    # check_linker_flag skips its test when the result variable already has a
    # value, so the decision is kept in a second variable that the check never
    # touches. Pre-seeding the result variable here would silently disable the
    # probe and pin the build to the order file route forever.
    set(USE_LINKER_ROUTE FALSE)
    if(NOT ORDER_FILE_ROUTE STREQUAL "orderfile" AND EXISTS "${PROFILE_PATH}")
        check_linker_flag(C
            "LINKER:--irpgo-profile=${PROFILE_PATH},--bp-startup-sort=function"
            HAVE_BP_STARTUP_SORT)
        if(HAVE_BP_STARTUP_SORT)
            set(USE_LINKER_ROUTE TRUE)
        endif()
    endif()

    # Without a merged profile the linker route cannot even be tested, because
    # lld needs a real one to read. Say so, rather than quietly dropping to the
    # older route on a toolchain that supports the newer one.
    if(ORDER_FILE_ROUTE STREQUAL "auto" AND NOT EXISTS "${PROFILE_PATH}")
        message(WARNING
            "orderfiles: ${PROFILE_PATH} is missing, so the linker route cannot "
            "be tried and this build falls back to the order file. If this NDK "
            "is r30 or newer, run ./scripts/merge-profiles.sh to take the "
            "shorter route instead.")
    endif()

    if(ORDER_FILE_ROUTE STREQUAL "linker" AND NOT USE_LINKER_ROUTE)
        message(FATAL_ERROR
            "orderfiles: the linker route was requested, and this toolchain cannot "
            "take it. Either ${PROFILE_PATH} is missing, in which case run "
            "./scripts/merge-profiles.sh, or this lld has no --bp-startup-sort, "
            "which ./scripts/capabilities.sh will confirm.")
    endif()

    # Record the decision next to the build it applies to. Configure results are
    # cached, so this file survives a rebuild that skips the checks above, and
    # build.sh copies it out of whichever configuration produced the library,
    # so verify.sh does not have to guess which route that was.
    if(USE_LINKER_ROUTE)
        file(WRITE "${CMAKE_BINARY_DIR}/route.txt" "linker\n")
    else()
        file(WRITE "${CMAKE_BINARY_DIR}/route.txt" "orderfile\n")
    endif()

    if(USE_LINKER_ROUTE)
        message(STATUS "orderfiles: linker route, layout built from ${PROFILE_PATH}")
        target_link_options(orderfiles PRIVATE
            "-Wl,--irpgo-profile=${PROFILE_PATH}"
            "-Wl,--bp-startup-sort=function"
            "-Wl,--verbose-bp-section-orderer")
        # Ninja only sees the inputs CMake tells it about, and a file named
        # inside a linker flag is not one of them. Without this, a profile
        # merged after the first consume build never reaches the library.
        set_property(TARGET orderfiles APPEND PROPERTY LINK_DEPENDS "${PROFILE_PATH}")
    elseif(EXISTS "${ORDER_FILE_PATH}")
        message(STATUS "orderfiles: order file route, reading ${ORDER_FILE_PATH}")
        # lld names every entry it could not place, which is its verdict on
        # whether the order file still fits the code. The NDK builds with
        # --fatal-warnings, and an order file is expected to drift, so the
        # report stays on and stops being fatal.
        target_link_options(orderfiles PRIVATE
            "-Wl,--symbol-ordering-file=${ORDER_FILE_PATH}"
            "-Wl,--no-fatal-warnings")
        # Same reason as on the linker route: a regenerated order file has to
        # relink the library, and only a declared dependency makes that happen.
        set_property(TARGET orderfiles APPEND PROPERTY LINK_DEPENDS "${ORDER_FILE_PATH}")
    else()
        message(FATAL_ERROR
            "orderfiles: neither a merged profile nor an order file was found. "
            "Looked for ${PROFILE_PATH} and ${ORDER_FILE_PATH}. "
            "Run ./scripts/collect-profiles.sh and then ./scripts/merge-profiles.sh.")
    endif()

else()
    message(STATUS "orderfiles: baseline, nothing added")
endif()
