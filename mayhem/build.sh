#!/usr/bin/env bash
#
# mayhem/build.sh — builds MuJoCo (the pinned third_party/MuJoCo submodule version, cached by the
# Dockerfile under /opt/toolchains/deps/mujoco-<sha>) TWICE: sanitized+SanCov for the fuzz harness, and
# with normal flags for the functional oracle (MuJoCo's CMake always builds libmujoco as a .so, linked via rpath) (mayhem/mjtest). Air-gapped: every FetchContent dep
# comes from the in-image cache.
set -euo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${SANITIZER_FLAGS=-fsanitize=address,undefined -fno-sanitize-recover=all -fno-omit-frame-pointer}"
: "${DEBUG_FLAGS:=-g -gdwarf-3}"
: "${CC:=clang}" ; : "${CXX:=clang++}" ; : "${LIB_FUZZING_ENGINE:=-fsanitize=fuzzer}"
: "${MAYHEM_JOBS:=$(nproc)}"
: "${COVERAGE_FLAGS=}"
export CC CXX

SRC="${SRC:-/mayhem}"
cd "$SRC"
DEP=/opt/toolchains/deps/mujoco-67a1ea6
B="$SRC/mayhem/_build"
mkdir -p "$B"

fc=(-DFETCHCONTENT_FULLY_DISCONNECTED=ON)
for s in "$DEP"/fetchcontent/*-src; do
  n=$(basename "$s" -src)
  fc+=("-DFETCHCONTENT_SOURCE_DIR_${n^^}=$s")
done

build_mujoco() {  # <build dir> <flags> <cmake build type>
  cmake -S "$DEP/src" -B "$1" -G Ninja -DCMAKE_BUILD_TYPE="$3" -DBUILD_SHARED_LIBS=OFF \
    -DMUJOCO_BUILD_EXAMPLES=OFF -DMUJOCO_BUILD_TESTS=OFF -DMUJOCO_BUILD_SIMULATE=OFF \
    -DMUJOCO_BUILD_STUDIO=OFF -DMUJOCO_TEST_PYTHON_UTIL=OFF -DMUJOCO_WITH_USD=OFF \
    -DMUJOCO_HARDEN=OFF \
    -DCMAKE_C_FLAGS="$2" -DCMAKE_CXX_FLAGS="$2" "${fc[@]}"
  cmake --build "$1" -j"$MAYHEM_JOBS"
}
libs_of() { find "$1" -name '*.a' | sort; }

# --- 1) normal-flags build for the functional oracle (no sanitizer, no -gdwarf-3)
build_mujoco "$B/test" "$COVERAGE_FLAGS" Release
mapfile -t TLIBS < <(libs_of "$B/test")
$CXX -O1 $COVERAGE_FLAGS -I"$DEP/src/include" "$SRC/mayhem/mjtest.cc" \
  -Wl,--start-group "${TLIBS[@]}" -Wl,--end-group -L"$B/test/lib" -lmujoco -Wl,-rpath,"$B/test/lib" -lpthread -lm -ldl -o "$B/mjtest"

# --- 2) sanitized + SanCov build for fuzzing
# Under ASan MuJoCo's include/mujoco/mjsan.h uses `asm` (not a keyword in its strict -std=c11) and trips
# clang's -Wgcc-compat under -Werror: -Dasm=__asm__ and -Wno-gcc-compat for the MuJoCo compile only
# (no sanitizer check is relaxed).
FUZZFLAGS="$SANITIZER_FLAGS $DEBUG_FLAGS -fsanitize=fuzzer-no-link"
# CMake Debug build type (MuJoCo re-selects Release for an empty one) + explicit -O1: no -DNDEBUG, so asserts stay live.
MJFLAGS="$FUZZFLAGS -O1 -Dasm=__asm__ -Wno-gcc-compat"
build_mujoco "$B/fuzz" "$MJFLAGS" Debug
if grep -q -e "-DNDEBUG" "$B/fuzz/build.ninja"; then echo "NDEBUG in fuzz build" >&2; grep -B12 -m2 -e "-DNDEBUG" "$B/fuzz/build.ninja" | cut -c1-300 >&2; exit 1; fi
mapfile -t FLIBS < <(libs_of "$B/fuzz")
$CXX $SANITIZER_FLAGS $DEBUG_FLAGS -c "$SRC/mayhem/lsan_off.cc" -o "$B/lsan_off.o"
$CC $SANITIZER_FLAGS $DEBUG_FLAGS -c "$STANDALONE_FUZZ_MAIN" -o "$B/standalone_main.o"
$CXX $FUZZFLAGS $DEBUG_FLAGS -c -I"$DEP/src/include" "$SRC/mayhem/fuzz_mjcf.cc" -o "$B/fuzz_mjcf.o"
$CXX $FUZZFLAGS $LIB_FUZZING_ENGINE "$B/fuzz_mjcf.o" "$B/lsan_off.o" \
  -Wl,--start-group "${FLIBS[@]}" -Wl,--end-group -L"$B/fuzz/lib" -lmujoco -Wl,-rpath,"$B/fuzz/lib" -lpthread -lm -ldl -o "$SRC/fuzz_mjcf"
$CXX $FUZZFLAGS "$B/fuzz_mjcf.o" "$B/lsan_off.o" "$B/standalone_main.o" \
  -Wl,--start-group "${FLIBS[@]}" -Wl,--end-group -L"$B/fuzz/lib" -lmujoco -Wl,-rpath,"$B/fuzz/lib" -lpthread -lm -ldl -o "$SRC/fuzz_mjcf-standalone"
