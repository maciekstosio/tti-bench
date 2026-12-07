cmake_minimum_required(VERSION 3.22.1)
project(pgoworkload LANGUAGES C CXX)

add_library(pgoworkload SHARED jni.cpp workload.c)
target_link_libraries(pgoworkload log)

# PGO_MODE comes from the Gradle build type:
#   generate  instrument, and compile in the profile-writing call
#   use       recompile everything against the recorded profile
#
# PGO_FAMILY picks between the two instrumentation families Clang offers. They
# are not interchangeable, and the compiler will not tell you if you cross
# them, so the same value has to be used for both halves of the round trip.
#   ir        -fprofile-generate / -fprofile-use
#             (counters inserted by an LLVM pass)
#   frontend  -fprofile-instr-generate / -fprofile-instr-use
#             (counters inserted by the front end)

if(NOT PGO_FAMILY)
    set(PGO_FAMILY "ir")
endif()

if(PGO_MODE STREQUAL "generate")
    if(PGO_FAMILY STREQUAL "frontend")
        message(STATUS "pgo: instrumenting with -fprofile-instr-generate (front end)")
        target_compile_options(pgoworkload PRIVATE -fprofile-instr-generate)
        target_link_options(pgoworkload PRIVATE -fprofile-instr-generate)
    else()
        message(STATUS "pgo: instrumenting with -fprofile-generate (IR)")
        target_compile_options(pgoworkload PRIVATE -fprofile-generate "SHELL:-mllvm -static-func-full-module-prefix=false")
        target_link_options(pgoworkload PRIVATE -fprofile-generate)
    endif()
    target_compile_definitions(pgoworkload PRIVATE PGO_GENERATE=1)

elseif(PGO_MODE STREQUAL "use")
    if(NOT EXISTS "${PGO_PROFILE}")
        message(FATAL_ERROR
            "pgo: no profile at ${PGO_PROFILE}. "
            "Run ./scripts/build.sh --generate, ./scripts/collect-profiles.sh "
            "and ./scripts/merge-profiles.sh first.")
    endif()
    if(PGO_FAMILY STREQUAL "frontend")
        message(STATUS "pgo: optimising with -fprofile-instr-use=${PGO_PROFILE}")
        target_compile_options(pgoworkload PRIVATE "-fprofile-instr-use=${PGO_PROFILE}")
        target_link_options(pgoworkload PRIVATE "-fprofile-instr-use=${PGO_PROFILE}")
    else()
        message(STATUS "pgo: optimising with -fprofile-use=${PGO_PROFILE}")
        target_compile_options(pgoworkload PRIVATE "-fprofile-use=${PGO_PROFILE}" "SHELL:-mllvm -static-func-full-module-prefix=false")
        target_link_options(pgoworkload PRIVATE "-fprofile-use=${PGO_PROFILE}")
    endif()
    # The profile describes the library as it was when recorded. Anything it no
    # longer recognises is reported rather than passed over, because a count
    # that climbs across releases is how you find out the profile went stale.
    target_compile_options(pgoworkload PRIVATE -Wprofile-instr-out-of-date -Wprofile-instr-unprofiled)
    # The profile's path stays the same when it is merged again with different
    # weights, so the flags do not change either. Without this, the build would
    # treat the objects as up to date and keep the old optimisation decisions.
    set_property(SOURCE jni.cpp workload.c APPEND PROPERTY OBJECT_DEPENDS "${PGO_PROFILE}")
endif()
