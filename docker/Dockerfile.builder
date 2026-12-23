FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
    ca-certificates \
    curl \
    git \
    build-essential \
    gcc-aarch64-linux-gnu \
    binutils-aarch64-linux-gnu \
    bc \
    bison \
    flex \
    libssl-dev \
    libelf-dev \
    libncurses-dev \
    kmod \
    cpio \
    device-tree-compiler \
    python3 \
    python3-minimal \
    mkbootimg \
    android-sdk-libsparse-utils \
    qemu-user-static \
    binfmt-support \
    libarchive-tools \
    e2fsprogs \
    dosfstools \
    mtools \
    zip \
    unzip \
    file \
    patch \
    zstd \
    xz-utils \
    gzip \
    shellcheck \
    && rm -rf /var/lib/apt/lists/*

COPY docker/entrypoint.sh /usr/local/bin/entrypoint.sh
RUN chmod +x /usr/local/bin/entrypoint.sh

WORKDIR /workspace
ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["bash"]
