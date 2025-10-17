#!/usr/bin/env bash
# Licensed to the Apache Software Foundation (ASF) under one
# or more contributor license agreements.  See the NOTICE file
# distributed with this work for additional information
# regarding copyright ownership.  The ASF licenses this file
# to you under the Apache License, Version 2.0 (the
# "License"); you may not use this file except in compliance
# with the License.  You may obtain a copy of the License at
#
#   http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing,
# software distributed under the License is distributed on an
# "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY
# KIND, either express or implied.  See the License for the
# specific language governing permissions and limitations
# under the License.

ROOT=$(dirname "$0")
ROOT=$(
    cd "$ROOT"
    pwd
)
MACHINE_TYPE=$(uname -m)

export TENANN_HOME=${ROOT}

if [ -z $BUILD_TYPE ]; then
    export BUILD_TYPE=Release
fi

set -eo pipefail
. ${TENANN_HOME}/env.sh

TENANN_OUTPUT=${TENANN_HOME}/output
rm -rf ${TENANN_OUTPUT}/tmp
mkdir -p ${TENANN_OUTPUT}/tmp

# Function to find GCC runtime libraries
find_gcc_lib() {
    local libname=$1
    local libfile=""

    # Method 1: Use gcc/gfortran to find the library
    # For libgfortran, try gfortran first
    if [[ "$libname" == "libgfortran.a" ]] && command -v gfortran >/dev/null 2>&1; then
        libfile=$(gfortran -print-file-name=${libname})
        if [ -f "$libfile" ] && [ "$libfile" != "$libname" ]; then
            echo "$libfile"
            return 0
        fi
    fi

    # Try the compiler specified by CC environment variable or gcc
    if command -v ${CC:-gcc} >/dev/null 2>&1; then
        libfile=$(${CC:-gcc} -print-file-name=${libname})
        if [ -f "$libfile" ] && [ "$libfile" != "$libname" ]; then
            echo "$libfile"
            return 0
        fi
    fi

    # Method 2: Search in standard GCC locations
    for gcc_ver in 13 12 11 10 9 8 7; do
        for libdir in /usr/lib/gcc/x86_64-linux-gnu/${gcc_ver} \
                      /usr/lib/gcc/aarch64-linux-gnu/${gcc_ver} \
                      /usr/lib64/gcc/x86_64-linux-gnu/${gcc_ver} \
                      /opt/gcc/usr/lib64; do
            if [ -f "${libdir}/${libname}" ]; then
                echo "${libdir}/${libname}"
                return 0
            fi
        done
    done

    # Method 3: Search in common system locations
    for libdir in /usr/local/lib /usr/lib64 /usr/lib/x86_64-linux-gnu /usr/lib; do
        if [ -f "${libdir}/${libname}" ]; then
            echo "${libdir}/${libname}"
            return 0
        fi
    done

    echo "Error: Cannot find ${libname}" >&2
    return 1
}

# Copy all third-party libraries to the output directory
LIBQUADMATH=$(find_gcc_lib libquadmath.a 2>/dev/null)
LIBGFORTRAN=$(find_gcc_lib libgfortran.a 2>/dev/null)
LIBGOMP=$(find_gcc_lib libgomp.a 2>/dev/null)

if [ -z "$LIBQUADMATH" ]; then
    echo "Error: Failed to locate libquadmath.a"
    echo "Hint: Install libgcc-N-dev package (e.g., apt install libgcc-13-dev)"
    exit 1
fi

if [ -z "$LIBGFORTRAN" ]; then
    echo "Warning: Failed to locate libgfortran.a"
    echo "Hint: Install gfortran package (e.g., apt install gfortran)"
    echo "Continuing without libgfortran.a..."
else
    echo "Using libgfortran: $LIBGFORTRAN"
    cp "$LIBGFORTRAN" ${TENANN_OUTPUT}/tmp
fi

if [ -z "$LIBGOMP" ]; then
    echo "Warning: Failed to locate libgomp.a (OpenMP support)"
    echo "Hint: Install libgomp (e.g., apt install libgomp1)"
    echo "Continuing without libgomp.a..."
else
    echo "Using libgomp: $LIBGOMP"
    cp "$LIBGOMP" ${TENANN_OUTPUT}/tmp
fi

echo "Using libquadmath: $LIBQUADMATH"
cp "$LIBQUADMATH" ${TENANN_OUTPUT}/tmp
cp ${TENANN_THIRDPARTY}/installed/lib/libopenblas-r0.3.25.a ${TENANN_OUTPUT}/tmp
cp ${TENANN_THIRDPARTY}/installed/lib/libfaiss.a ${TENANN_OUTPUT}/tmp
cp ${TENANN_THIRDPARTY}/installed/lib/libfaiss_avx2.a ${TENANN_OUTPUT}/tmp
cp ${TENANN_OUTPUT}/lib/libtenann.a ${TENANN_OUTPUT}/tmp
cp ${TENANN_OUTPUT}/lib/libtenann_avx2.a ${TENANN_OUTPUT}/tmp

# Merge all static libraries into one
cd ${TENANN_OUTPUT}/tmp

# Build MRI script dynamically based on available libraries
cat >libtenann-bundle.mri <<EOF
create libtenann-bundle.a
addlib libtenann.a
addlib libfaiss.a
addlib libopenblas-r0.3.25.a
EOF

[ -f "${TENANN_OUTPUT}/tmp/libgomp.a" ] && echo "addlib libgomp.a" >>libtenann-bundle.mri
[ -f "${TENANN_OUTPUT}/tmp/libgfortran.a" ] && echo "addlib libgfortran.a" >>libtenann-bundle.mri

cat >>libtenann-bundle.mri <<EOF
addlib libquadmath.a
save
end
EOF

ar -M <libtenann-bundle.mri
cp ${TENANN_OUTPUT}/tmp/libtenann-bundle.a ${TENANN_OUTPUT}/lib

# Merge all static libraries into one (AVX2 version)
cd ${TENANN_OUTPUT}/tmp

# Build MRI script dynamically based on available libraries
cat >libtenann-bundle-avx2.mri <<EOF
create libtenann-bundle-avx2.a
addlib libtenann_avx2.a
addlib libfaiss_avx2.a
addlib libopenblas-r0.3.25.a
EOF

[ -f "${TENANN_OUTPUT}/tmp/libgomp.a" ] && echo "addlib libgomp.a" >>libtenann-bundle-avx2.mri
[ -f "${TENANN_OUTPUT}/tmp/libgfortran.a" ] && echo "addlib libgfortran.a" >>libtenann-bundle-avx2.mri

cat >>libtenann-bundle-avx2.mri <<EOF
addlib libquadmath.a
save
end
EOF

ar -M <libtenann-bundle-avx2.mri
cp ${TENANN_OUTPUT}/tmp/libtenann-bundle-avx2.a ${TENANN_OUTPUT}/lib

# Clean temporary directory
rm -rf ${TENANN_OUTPUT}/tmp