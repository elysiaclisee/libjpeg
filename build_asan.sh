#!/usr/bin/env bash
set -euo pipefail

echo "=========================================="
echo "Compiling libjpeg-turbo with AddressSanitizer (ASan)"
echo "=========================================="

compile_version() {
    local src_dir="$1"
    local build_dir="${src_dir}/build-asan"

    echo "[*] Configuring and building ${src_dir} -> ${build_dir}..."
    rm -rf "${build_dir}"
    mkdir -p "${build_dir}"
    cd "${build_dir}"

    # Use GCC with ASan + UBSan flags at -O1 (avoids Clang WSL2 ASLR flake and -O3 folding)
    # -DWITH_SIMD=0 forces execution through pure C paths so sanitizers can track memory accesses.
    local san_flags="-fsanitize=address,undefined -fno-sanitize-recover=all -g -O1 -fno-omit-frame-pointer"
    cmake -G "Unix Makefiles" \
        -DCMAKE_BUILD_TYPE=RelWithDebInfo \
        -DCMAKE_C_COMPILER=gcc \
        -DCMAKE_C_FLAGS="${san_flags}" \
        -DCMAKE_C_FLAGS_RELWITHDEBINFO="${san_flags}" \
        -DCMAKE_EXE_LINKER_FLAGS="-fsanitize=address,undefined" \
        -DENABLE_SHARED=OFF \
        -DENABLE_STATIC=ON \
        -DWITH_SIMD=0 \
        "${src_dir}"

    make -j"$(nproc)"

    # Create aliases / symlinks if targets are named cjpeg-static / djpeg-static
    if [ -f "cjpeg-static" ] && [ ! -f "cjpeg" ]; then
        ln -sf cjpeg-static cjpeg
    fi
    if [ -f "djpeg-static" ] && [ ! -f "djpeg" ]; then
        ln -sf djpeg-static djpeg
    fi

    echo "[+] Done building cjpeg and djpeg for ${src_dir}"
    ls -l "${build_dir}/cjpeg"* "${build_dir}/djpeg"*
}

compile_version "/workspace/libjpeg-turbo-2.0.90"
compile_version "/workspace/libjpeg-turbo-2.1.0"

echo "=========================================="
echo "AddressSanitizer build completed successfully!"
echo "=========================================="
