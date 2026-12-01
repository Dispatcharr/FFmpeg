# syntax=docker/dockerfile:1.7
# Redistributable FFmpeg for Dispatcharr:
#   GPL v3 + version3, GnuTLS, fdk-aac-stripped, NVENC API 13.0, no FFmpeg --enable-nonfree.
# Keep UBUNTU_BASE in sync with versions.env (Ubuntu 26.04 / resolute).
ARG UBUNTU_BASE=ubuntu:26.04

# =============================================================================
# builder
# =============================================================================
FROM ${UBUNTU_BASE} AS builder

ENV DEBIAN_FRONTEND=noninteractive
ENV PREFIX=/usr/local
ENV PKG_CONFIG_PATH=/usr/local/lib/pkgconfig:/usr/local/lib/x86_64-linux-gnu/pkgconfig
ARG TARGETARCH

# Toolchain first. Independent of pin files so apt stays cached across bumps.
RUN set -eux; \
    apt-get update; \
    apt-get install --no-install-recommends -y \
    ca-certificates curl xz-utils \
    build-essential pkg-config nasm clang cmake ninja-build meson git \
    autoconf automake libtool \
    libgnutls28-dev libgmp-dev \
    libxml2-dev \
    libvorbis-dev \
    libaom-dev libsvtav1enc-dev \
    libass-dev libfreetype-dev libfribidi-dev libfontconfig-dev libharfbuzz-dev \
    libzvbi-dev \
    libsoxr-dev libwebp-dev libzimg-dev libbluray-dev \
    libsrt-gnutls-dev librist-dev \
    libdrm-dev libpciaccess-dev \
    ocl-icd-opencl-dev; \
    arch="${TARGETARCH:-}"; \
    if [ -z "$arch" ]; then \
      case "$(uname -m)" in \
        x86_64) arch=amd64 ;; \
        aarch64|arm64) arch=arm64 ;; \
      esac; \
    fi; \
    # amd64 builds libva / libvpl from intel-media.env. arm64 keeps distro libva.
    if [ "$arch" = "arm64" ]; then \
      apt-get install --no-install-recommends -y libva-dev; \
    fi; \
    rm -rf /var/lib/apt/lists/*

# --- Intel full-feature media stack (amd64 only) ---
# Separate pin file so bumping FFmpeg/codecs in versions.env does not bust this
# GHA/Buildx layer. It is rebuilt only when intel-media.env, build-intel-media.sh,
# or the toolchain apt layer above changes.
# Ubuntu 26.04's intel-media-va-driver is still 26.1.2 and breaks Arc hevc_qsv.
COPY intel-media.env /tmp/intel-media.env
COPY scripts/build-intel-media.sh /tmp/build-intel-media.sh
RUN set -eux; \
    chmod +x /tmp/build-intel-media.sh; \
    arch="${TARGETARCH:-}"; \
    if [ -z "$arch" ]; then \
      case "$(uname -m)" in \
        x86_64) arch=amd64 ;; \
        aarch64|arm64) arch=arm64 ;; \
      esac; \
    fi; \
    if [ "$arch" = "amd64" ]; then \
      set -a; . /tmp/intel-media.env; set +a; \
      /tmp/build-intel-media.sh; \
      printf '%s\n' "/usr/local/lib/x86_64-linux-gnu" \
        > /etc/ld.so.conf.d/dispatcharr-intel-media.conf; \
      ldconfig; \
    else \
      mkdir -p /opt/intel-media-runtime/usr/local/lib; \
      touch /opt/intel-media-runtime/usr/local/lib/.keep; \
    fi

# FFmpeg / codec pins. Changes here must not rebuild the Intel layer above.
COPY versions.env /tmp/versions.env
# shellcheck disable=SC1091
RUN set -eux; \
    . /tmp/versions.env; \
    . /tmp/intel-media.env; \
    echo "FFMPEG_VERSION=$FFMPEG_VERSION" > /tmp/build-versions; \
    echo "NV_CODEC_HEADERS_TAG=$NV_CODEC_HEADERS_TAG" >> /tmp/build-versions; \
    echo "FDK_AAC_STRIPPED_COMMIT=$FDK_AAC_STRIPPED_COMMIT" >> /tmp/build-versions; \
    echo "LIBVA_VERSION=$LIBVA_VERSION" >> /tmp/build-versions; \
    echo "INTEL_GMMLIB_VERSION=$INTEL_GMMLIB_VERSION" >> /tmp/build-versions; \
    echo "INTEL_MEDIA_DRIVER_VERSION=$INTEL_MEDIA_DRIVER_VERSION" >> /tmp/build-versions; \
    echo "LIBVPL_VERSION=$LIBVPL_VERSION" >> /tmp/build-versions; \
    echo "VPL_GPU_RT_VERSION=$VPL_GPU_RT_VERSION" >> /tmp/build-versions

# --- nv-codec-headers (pinned 13.0 for Pascal / driver 580) ---
RUN set -eux; . /tmp/versions.env; \
    mkdir -p /tmp/nv-codec-headers; \
    curl -fsSL "$NV_CODEC_HEADERS_URL" \
      | tar -xz --strip-components=1 -C /tmp/nv-codec-headers; \
    make -C /tmp/nv-codec-headers PREFIX="$PREFIX" install; \
    pkg-config --modversion ffnvcodec; \
    rm -rf /tmp/nv-codec-headers

# --- fdk-aac-stripped (AAC-LC only; not full Fraunhofer FDK) ---
RUN set -eux; . /tmp/versions.env; \
    mkdir -p /tmp/fdk-aac-stripped; \
    curl -fsSL "$FDK_AAC_STRIPPED_URL" \
      | tar -xz --strip-components=1 -C /tmp/fdk-aac-stripped; \
    cd /tmp/fdk-aac-stripped; \
    ./autogen.sh; \
    ./configure --prefix="$PREFIX" --enable-static --disable-shared \
      CFLAGS="-O3 -DNDEBUG -fPIC" CXXFLAGS="-O3 -DNDEBUG -fPIC"; \
    make -j"$(nproc)"; \
    make install; \
    mkdir -p /usr/local/share/doc/dispatcharr-ffmpeg; \
    cp NOTICE /usr/local/share/doc/dispatcharr-ffmpeg/fdk-aac-stripped-NOTICE; \
    rm -rf /tmp/fdk-aac-stripped

COPY patches/remove-fdk-aac-from-nonfree.sh /tmp/remove-fdk-aac-from-nonfree.sh
COPY scripts/build-static-codecs.sh /tmp/build-static-codecs.sh
COPY scripts/build.sh /tmp/build.sh
COPY licenses/README.md /tmp/licenses-README.md
RUN chmod +x /tmp/remove-fdk-aac-from-nonfree.sh /tmp/build-static-codecs.sh /tmp/build.sh

# x264, x265, lame, opus, dav1d, libvpx. Built before FFmpeg so only .a exists.
RUN set -eux; set -a; . /tmp/versions.env; set +a; /tmp/build-static-codecs.sh

# --- FFmpeg ---
# set -a exports versions.env into build.sh (CONFIGURATION records those pins).
# TARGETARCH is set by BuildKit (amd64 / arm64). cuda-llvm and libvpl are amd64-only.
# Intel userspace is already in PREFIX from the earlier amd64 stage.
RUN set -eux; set -a; . /tmp/versions.env; set +a; \
    mkdir -p /tmp/ffmpeg; \
    curl -fsSL "$FFMPEG_URL" | tar -xJ --strip-components=1 -C /tmp/ffmpeg; \
    /tmp/remove-fdk-aac-from-nonfree.sh /tmp/ffmpeg/configure; \
    export FFMPEG_SRC=/tmp/ffmpeg TARGETARCH="${TARGETARCH:-}"; \
    /tmp/build.sh; \
    cp /tmp/ffmpeg/COPYING.GPLv3 /usr/local/share/doc/dispatcharr-ffmpeg/; \
    cp /tmp/ffmpeg/COPYING.LGPLv3 /usr/local/share/doc/dispatcharr-ffmpeg/; \
    cp /tmp/licenses-README.md /usr/local/share/doc/dispatcharr-ffmpeg/README.md; \
    cp /tmp/build-versions /usr/local/share/doc/dispatcharr-ffmpeg/VERSIONS; \
    echo "This build links fdk-aac-stripped (${FDK_AAC_STRIPPED_COMMIT}), not full Fraunhofer FDK." \
      > /usr/local/share/doc/dispatcharr-ffmpeg/FDK-AAC-STRIPPED.txt; \
    rm -rf /tmp/ffmpeg

# Source offer: both pin files, plus a combined versions.env for one-file sourcing.
# Local builds that do not pass SOURCE_REVISION record "unknown".
ARG SOURCE_REVISION=unknown
RUN set -eux; \
    cp /tmp/versions.env /usr/local/share/doc/dispatcharr-ffmpeg/versions.env.ffmpeg; \
    cp /tmp/intel-media.env /usr/local/share/doc/dispatcharr-ffmpeg/intel-media.env; \
    { \
      cat /tmp/versions.env; \
      echo; \
      echo "# --- Intel media stack (from intel-media.env) ---"; \
      cat /tmp/intel-media.env; \
    } > /usr/local/share/doc/dispatcharr-ffmpeg/versions.env; \
    printf '%s\n' "$SOURCE_REVISION" > /usr/local/share/doc/dispatcharr-ffmpeg/SOURCE_REVISION

COPY scripts/smoke-test.sh /tmp/smoke-test.sh
RUN chmod +x /tmp/smoke-test.sh && /tmp/smoke-test.sh /usr/local/bin/ffmpeg

# =============================================================================
# runtime: Ubuntu 26.04 + ffmpeg/ffprobe + runtime libs + license docs
# =============================================================================
FROM ${UBUNTU_BASE} AS final

ARG DEBIAN_FRONTEND=noninteractive
ARG TARGETARCH

# Package SONAMEs are for Ubuntu 26.04 (resolute). Re-check when bumping the base.
# mesa-libgallium ships the AMD VA drivers (radeonsi, r600). Ubuntu 26 has no mesa-va-drivers package.
# amd64: i965 stays on Ubuntu; iHD / libvpl / libmfx-gen come from the
# full-feature source build (see INTEL-MEDIA.txt). NVIDIA drivers stay on the host.
RUN set -eux; \
    apt-get update && apt-get install --no-install-recommends -y \
    ca-certificates \
    libgnutls30t64 libgmp10 \
    libxml2-16 \
    libvorbis0a libvorbisenc2 \
    libaom3 libsvtav1enc2 \
    libass9 libfreetype6 libfribidi0 libfontconfig1 libharfbuzz0b \
    libzvbi0t64 \
    libsoxr0 libwebp7 libwebpmux3 libzimg2 libbluray3 \
    libsrt1.5-gnutls librist4 \
    libdrm2 \
    ocl-icd-libopencl1 \
    mesa-libgallium \
    ; \
    arch="${TARGETARCH:-}"; \
    if [ -z "$arch" ]; then \
      case "$(uname -m)" in \
        x86_64) arch=amd64 ;; \
        aarch64|arm64) arch=arm64 ;; \
      esac; \
    fi; \
    if [ "$arch" = "amd64" ]; then \
      apt-get install --no-install-recommends -y i965-va-driver; \
    else \
      apt-get install --no-install-recommends -y libva2 libva-drm2; \
    fi; \
    rm -rf /var/lib/apt/lists/*; \
    if [ "$arch" = "amd64" ]; then triplet=x86_64-linux-gnu; else triplet=aarch64-linux-gnu; fi; \
    test -f "/usr/lib/${triplet}/dri/radeonsi_drv_video.so"; \
    test -f "/usr/lib/${triplet}/dri/r600_drv_video.so"; \
    if [ "$arch" = "amd64" ]; then \
      test -f "/usr/lib/${triplet}/dri/i965_drv_video.so"; \
    fi

# One layer for both binaries. Static archives and headers stay in the builder.
COPY --from=builder /usr/local/bin/ffmpeg /usr/local/bin/ffprobe /usr/local/bin/
# Builder docs first, then write UBUNTU-PACKAGES.txt so a directory COPY cannot replace it.
COPY --from=builder /usr/local/share/doc/dispatcharr-ffmpeg /usr/local/share/doc/dispatcharr-ffmpeg
# Full-feature Intel userspace (amd64), rooted at /: libva, libvpl, gmmlib and iHD
# under /usr/local, libmfx-gen under /usr/lib (the libvpl dispatcher only searches
# system directories). Only a placeholder on arm64.
COPY --from=builder /opt/intel-media-runtime/ /
COPY scripts/check-intel-media-runtime.sh /tmp/check-intel-media-runtime.sh

RUN set -eu; \
    arch="${TARGETARCH:-}"; \
    if [ -z "$arch" ]; then \
      case "$(uname -m)" in \
        x86_64) arch=amd64 ;; \
        aarch64|arm64) arch=arm64 ;; \
      esac; \
    fi; \
    if [ "$arch" = "amd64" ]; then triplet=x86_64-linux-gnu; else triplet=aarch64-linux-gnu; fi; \
    pkgs="libgnutls30t64 libgmp10 libxml2-16 \
        libvorbis0a libvorbisenc2 \
        libaom3 libsvtav1enc2 \
        libass9 libfreetype6 libfribidi0 libfontconfig1 libharfbuzz0b \
        libzvbi0t64 \
        libsoxr0 libwebp7 libwebpmux3 libzimg2 libbluray3 \
        libsrt1.5-gnutls librist4 \
        libdrm2 \
        ocl-icd-libopencl1 \
        mesa-libgallium"; \
    if [ "$arch" = "amd64" ]; then \
      pkgs="$pkgs i965-va-driver"; \
      test -f /usr/local/share/doc/dispatcharr-ffmpeg/INTEL-MEDIA.txt; \
      printf '%s\n' \
        "/usr/local/lib/${triplet}" \
        > /etc/ld.so.conf.d/dispatcharr-intel-media.conf; \
      ldconfig; \
      TRIPLET="$triplet" bash /tmp/check-intel-media-runtime.sh /usr/local/bin/ffmpeg; \
    else \
      pkgs="$pkgs libva2 libva-drm2"; \
    fi; \
    rm -f /tmp/check-intel-media-runtime.sh; \
    dpkg-query -W -f '${Package} ${Version}\n' $pkgs \
        > /usr/local/share/doc/dispatcharr-ffmpeg/UBUNTU-PACKAGES.txt; \
    test -f /usr/local/share/doc/dispatcharr-ffmpeg/VERSIONS; \
    test -f /usr/local/share/doc/dispatcharr-ffmpeg/versions.env; \
    test -f /usr/local/share/doc/dispatcharr-ffmpeg/SOURCE_REVISION; \
    printf 'LANG=C.UTF-8\nLC_ALL=C.UTF-8\n' > /etc/locale.conf; \
    ln -sfr /etc/locale.conf /etc/default/locale; \
    ffmpeg -hide_banner -version

# Keep PATH obvious for derived images (DispatcharrBase).
# C.UTF-8: language-neutral UTF-8 for all consumers of this Ubuntu rootfs
# (avoids plain C / SQL_ASCII defaults in Postgres and other tools).
# Write /etc/locale.conf, not a regular /etc/default/locale file: derived
# images that install systemd force-replace /etc/default/locale with a
# symlink to ../locale.conf, which would drop a legacy regular file.
# Keep the compatibility symlink for pam_env (su - reads that path).
# ENV covers processes that inherit the container environment; locale.conf
# covers login shells and survives later locales/systemd configures.
# The NVIDIA container runtime reads NVIDIA_DRIVER_CAPABILITIES when the
# container starts. "video" is what bind-mounts libnvidia-encode.so.1 and
# libnvcuvid.so.1 from the host. Without it the default is compute,utility,
# which is enough for nvidia-smi and not enough for NVENC.
# LIBVA_DRIVERS_PATH: our full-feature iHD (amd64) first, then Ubuntu dri
# (i965 / radeonsi / r600). Both triplets are listed so one ENV works on
# amd64 and arm64; missing directories are ignored by libva.
# LD_LIBRARY_PATH is unset on purpose: ldconfig above registers
# /usr/local/lib/<triplet> for the Intel stack on amd64.
ENV PATH="/usr/local/bin:${PATH}" \
    LANG=C.UTF-8 \
    LC_ALL=C.UTF-8 \
    NVIDIA_DRIVER_CAPABILITIES="compute,video,utility" \
    NVIDIA_VISIBLE_DEVICES="all" \
    LIBVA_DRIVERS_PATH="/usr/local/lib/x86_64-linux-gnu/dri:/usr/local/lib/aarch64-linux-gnu/dri:/usr/lib/x86_64-linux-gnu/dri:/usr/lib/aarch64-linux-gnu/dri"

LABEL org.opencontainers.image.title="ffmpeg" \
      org.opencontainers.image.description="Redistributable FFmpeg image for Dispatcharr. GPL v3, GnuTLS, NVENC API 13.0, no FFmpeg --enable-nonfree (Intel iHD is full-feature)." \
      org.opencontainers.image.source="https://github.com/Dispatcharr/FFmpeg" \
      org.opencontainers.image.licenses="GPL-3.0-or-later"
