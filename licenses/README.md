# Licenses for Dispatcharr FFmpeg

This image redistributes FFmpeg under **GPL version 3** (`--enable-gpl --enable-version3`).

## Included license texts

Copied into the image at `/usr/local/share/doc/dispatcharr-ffmpeg/`:

- `COPYING.GPLv3` / `COPYING.LGPLv3` from the FFmpeg release tarball
- `fdk-aac-stripped-NOTICE` from the fdk-aac-stripped tarball
- `CONFIGURATION`: exact `./configure` line used for the binary
- `VERSIONS`: FFmpeg version, nv-codec-headers tag, and fdk-aac-stripped commit used for this build
- `versions.env`: combined pin list (FFmpeg/codecs from `versions.env` plus Intel from `intel-media.env`)
- `intel-media.env`: amd64 Intel media stack pins (kept separate in git so Docker layer cache only rebuilds Intel when those pins change)
- `SOURCE_REVISION`: git commit of this repository that built the image. The matching tag is `v` plus `FFMPEG_VERSION`, `IMAGE_TAG_SUFFIX`, and the first 12 characters of that commit (for example `v9.0.1-nvenc130-2b081ea69803`)
- `UBUNTU-PACKAGES.txt`: Ubuntu package names and versions linked into the image
- `INTEL-MEDIA.txt`: amd64-only record of the Intel media stack build (`INTEL_MEDIA_DRIVER_BUILD=full-feature`)
- `intel-media-licenses/<component>/`: amd64-only upstream license and notice files for libva, gmmlib, media-driver, libvpl and vpl-gpu-rt (all MIT, with third-party notices where upstream ships them)
- `FDK-AAC-STRIPPED.txt`: note that AAC uses the stripped AAC-LC fork, not full Fraunhofer FDK

## Source offer

Corresponding source for this build is:

- This repository at the commit in `SOURCE_REVISION`, also published as the git tag named above (Dockerfile, `versions.env`, `intel-media.env`, patches, and scripts)
- The upstream archives named in `versions.env` / `intel-media.env` (FFmpeg, nv-codec-headers, fdk-aac-stripped, the static codec libraries, and on amd64 the Intel media stack)
- The Ubuntu 26.04 source packages named in `UBUNTU-PACKAGES.txt` (same versions as the binary packages in the image; source is the Ubuntu archive for resolute)

Ubuntu packages are not vendored here; use the resolute source packages that match the versions in `UBUNTU-PACKAGES.txt`.

## What we intentionally omit

- FFmpeg `--enable-nonfree` (license-incompatible components such as full Fraunhofer FDK)
- OpenSSL (HTTPS uses GnuTLS)
- Full Fraunhofer FDK AAC (GPL-incompatible with this build)
- Intel Media SDK / `libmfxhw64` (discontinued; Intel documents known unpatched security issues). Quick Sync uses oneVPL (`libvpl`) plus `libmfx-gen` (Gen12+ only). Pre-Gen12 hosts should use VAAPI.
- NVIDIA proprietary drivers. NVENC loads those from the host.

## Intel media-driver exception

FFmpeg itself stays free of `--enable-nonfree`. Separately, amd64 builds `intel/media-driver` with `ENABLE_NONFREE_KERNELS=ON` (full-feature iHD). Debian/Ubuntu call the matching package `intel-media-va-driver-non-free` because the EU codec shaders are closed-source binaries, not because redistribution is forbidden. Intel ships those kernels in the media-driver tree under the same MIT/BSD packaging; RHEL/Fedora/SUSE ship the full-feature build by default.

We enable them so Gen8-Gen9.5 VAAPI keeps GPU VPP (scale/deinterlace) and richer encode paths. That is a freeness exception for Intel GPU userspace only. It does not restore pre-Gen12 QSV (that still needs Media SDK, which we omit).

## Patents

Codec patents (for example H.264 / HEVC / AAC) are separate from copyright licensing. Redistributing this image does not grant patent licenses.
