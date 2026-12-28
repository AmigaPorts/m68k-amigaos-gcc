#!/bin/bash

set -e

export TARGET='ppc-warpos'
export CROSS_ROOT="${CROSS_ROOT:-/opt/${TARGET}}"
export SYSROOT="${CROSS_ROOT}/usr"
export CURPATH="${PWD}"
export SUBMODULES="${CURPATH}/dependencies"

# ZLIB
git clone --depth 1 --branch v1.4 https://github.com/madler/zlib.git "${SUBMODULES}/zlib"
test "$(git -C "${SUBMODULES}/zlib" rev-parse HEAD)" = 99623ef7097352da7993ba614161fd6a311e046e
mkdir -p "${SUBMODULES}/zlib/build"
cd "${SUBMODULES}/zlib/build"
cmake .. -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="${SYSROOT}" \
    -DTOOLCHAIN_PATH="${CROSS_ROOT}" -DZLIB_BUILD_TESTING=OFF -DZLIB_BUILD_SHARED=OFF
cmake --build . --config Release --target install -- -j"$(getconf _NPROCESSORS_ONLN)"
cd "${CURPATH}"
