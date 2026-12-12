# Dockerfile for libjpeg-turbo vulnerability research & ASan testing
FROM ubuntu:22.04

ENV DEBIAN_FRONTEND=noninteractive

# Install core build dependencies, compilers, sanitizers, and utilities
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    autoconf \
    automake \
    libtool \
    pkg-config \
    clang \
    llvm \
    cmake \
    nasm \
    git \
    wget \
    curl \
    ca-certificates \
    valgrind \
    gdb \
    cppcheck \
    python3 \
    python3-pip \
    unzip \
    afl++ \
    && rm -rf /var/lib/apt/lists/*

# Install ESBMC v8.8 (Bounded Model Checker)
RUN wget -q https://github.com/esbmc/esbmc/releases/download/v8.8/esbmc-linux.zip -O /tmp/esbmc.zip \
    && unzip -q /tmp/esbmc.zip -d /opt/esbmc \
    && ln -sf "$(find /opt/esbmc -type f -name esbmc | head -n1)" /usr/local/bin/esbmc \
    && chmod +x /usr/local/bin/esbmc \
    && rm -f /tmp/esbmc.zip

# Build and install Radamsa
RUN git clone --depth 1 https://gitlab.com/akihe/radamsa.git /tmp/radamsa \
    && cd /tmp/radamsa \
    && make \
    && make install \
    && rm -rf /tmp/radamsa || true

# Set up working directory
WORKDIR /workspace

# Copy local source code and configs
COPY . /workspace/

# Copy and ensure build script is executable
RUN chmod +x /workspace/build_asan.sh

# Run compilation for both versions with AddressSanitizer (ASan)
RUN /workspace/build_asan.sh

# Create directories for fuzzing seeds and crash artifacts
RUN mkdir -p /workspace/seeds /workspace/crashes

CMD ["/bin/bash"]
