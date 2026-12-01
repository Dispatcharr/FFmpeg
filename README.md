# Dispatcharr FFmpeg

Redistributable FFmpeg image used by [Dispatcharr](https://github.com/Dispatcharr/Dispatcharr) containers.

| Knob | Value |
|------|--------|
| FFmpeg | 9.1 (pinned in `versions.env`) |
| License flags | `--enable-gpl --enable-version3` |
| TLS | GnuTLS (not OpenSSL) |
| AAC | native `aac` + `libfdk_aac` from **fdk-aac-stripped** |
| NVENC | `nv-codec-headers` **n13.0.19.1** (API 13.0; Pascal / driver 580 OK) |
| Quick Sync | `--enable-libvpl` on amd64 (oneVPL). The arm64 image has no `qsv`: Intel Quick Sync userspace is amd64-only, and arm64 has no Quick Sync engine. VAAPI stays on both architectures. The old `--enable-libmfx` flag is not used. |
| GPU userspace | amd64: full-feature Intel iHD (closed-source EU kernels) + oneVPL stack pinned in `intel-media.env` (currently media-driver / vpl-gpu-rt **26.3.5**), Ubuntu i965, plus AMD radeonsi/r600. arm64: AMD radeonsi/r600 only. NVIDIA's driver stays on the host. Intel pins are a separate file so FFmpeg/codec bumps do not bust the Intel Docker/GHA cache layer. QSV is Gen12+ only (`libmfx-gen`); legacy Media SDK is not shipped. |
| Nonfree | FFmpeg `--enable-nonfree` **not** enabled. Intel iHD full-feature EU kernels are an intentional exception (see `licenses/README.md`). |
| Base OS | Ubuntu 26.04 (`ubuntu:26.04` / resolute) |
| Linkage | libav, x264, x265, libvpx, dav1d, LAME, Opus, and fdk-aac-stripped are compiled into `ffmpeg`. GnuTLS, subtitles, SRT/RIST, libaom, SVT-AV1, VAAPI, Quick Sync, and NVENC stay dynamic. |

Published image: `ghcr.io/dispatcharr/ffmpeg`

## Build locally

```bash
docker build -t ghcr.io/dispatcharr/ffmpeg:local .
docker run --rm ghcr.io/dispatcharr/ffmpeg:local ffmpeg -hide_banner -version
```

## Image layout

- Base: Ubuntu 26.04
- `/usr/local/bin/ffmpeg`, `/usr/local/bin/ffprobe` (libav and the codecs we compile are inside the binary)
- AMD VA drivers (`radeonsi`, `r600`) on both architectures, under `/usr/lib/<triplet>/dri/`
- Intel Quick Sync userspace on amd64 only, built from `intel-media.env`: full-feature `iHD`, `libva`, `libvpl` and `gmmlib` under `/usr/local/lib/<triplet>/`, and `libmfx-gen` (with its `libmfx-gen/` plugin directory) under `/usr/lib/<triplet>/`. The libvpl dispatcher only searches system library directories, so `libmfx-gen` cannot live under `/usr/local`. Pre-Gen12 QSV needs the abandoned Media SDK runtime, which is not included; use VAAPI on those GPUs. Ubuntu `i965` stays on apt, and with it Ubuntu's `libva2`; the loader prefers the `/usr/local` copy and `scripts/check-intel-media-runtime.sh` asserts that at build time.
- Docs: `/usr/local/share/doc/dispatcharr-ffmpeg/` (`CONFIGURATION`, `VERSIONS`, `versions.env`, `SOURCE_REVISION`, `INTEL-MEDIA.txt` and `intel-media-licenses/` on amd64, license texts)

## CI

Workflows:

- `.github/workflows/build.yml` — manual only. Builds the amd64 + arm64 image and publishes it to GHCR. Pushes and pull requests do not run it.
- `.github/workflows/version-bump.yml`: daily, on push to `main`, and manual. Opens one PR per pin when a newer release (or branch tip) appears on the series / ref in `versions.env`: FFmpeg (`FFMPEG_SERIES`), nv-codec-headers (`NV_CODEC_HEADERS_SERIES`), fdk-aac-stripped (`FDK_AAC_STRIPPED_REF`), x264 (`X264_REF`), x265 (`X265_SERIES`), LAME (SourceForge stable), Opus, dav1d, and libvpx. Branches are `chore/<pin>-bump`. Merging one recreates any still-needed bump branches from current `main`. Merging does not build the image.

Tags (after a build). These names point at that build:

- `<version>-nvenc130-<commit>` (e.g. `9.0.1-nvenc130-2b081ea69803`). This tag does not move. It is the same name as the git release, without the leading `v`, so this image and that release are the same build. Each architecture image also gets `<version>-nvenc130-<commit>-amd64` and `<version>-nvenc130-<commit>-arm64`, which do not move. Without those, the next rebuild retags `<version>-nvenc130-amd64` / `<version>-amd64` (and the arm64 pair) and the previous arch images are left untagged.
- `<version>-nvenc130` (e.g. `9.0.1-nvenc130`). This is the pin to use for the current build. The suffix is the NVENC API compiled into the binary (`nv-codec-headers` n13.0.19.1). API 13.0 still runs on Pascal and driver 580. A later 13.1 build of the same FFmpeg version is published as `<version>-nvenc131`, and the `nvenc130` tag stays on the 13.0 image. Rebuilding this FFmpeg version from a new commit moves this tag.
- `<version>` (e.g. `9.0.1`). Same image, without the API in the name. This tag moves if that FFmpeg version is rebuilt.
- `latest`, when the build workflow is run from `main` or `dev`. A build from another branch publishes the version tags and leaves `latest` where it is.

The build also creates git tag `v<version>-nvenc130-<commit>` (for example `v9.0.1-nvenc130-2b081ea69803`) and a GitHub Release. The commit is the first 12 characters of the git commit that built the image. That tag is the source for that build. GitHub attaches an archive of this repository. Upstream tarballs stay at the URLs in `versions.env`.

To publish an image, or to check for dependency bumps:

```bash
gh workflow run build.yml
gh workflow run version-bump.yml
```

## Smoke checks

`scripts/smoke-test.sh` asserts GPL/version3/GnuTLS/libzvbi/libfdk_aac/NVENC/VAAPI are enabled, that FFmpeg `nonfree` / `openssl` / `libmfx` are absent, that libav and the compiled-in codecs (x264, x265, libvpx, dav1d, LAME, Opus, fdk-aac-stripped) are not dynamically linked, that the license/docs under `/usr/local/share/doc/dispatcharr-ffmpeg/` are present, and on amd64 that Quick Sync (`libvpl`, `h264_qsv`), the full-feature `INTEL-MEDIA.txt` pins and the Intel license notices are present. The runtime stage also runs `scripts/check-intel-media-runtime.sh`, which checks that the Intel libraries resolve from `/usr/local`, that nothing is unresolved, and that `libmfx-gen` is where the dispatcher can find it.

## Licensing

See [licenses/README.md](licenses/README.md). FDK support uses the Fedora/freedesktop **stripped** AAC-LC library (`fdk-aac-stripped`) with FFmpeg's configure adjusted so `libfdk_aac` is not treated as nonfree. Full Fraunhofer FDK and `--enable-nonfree` are not used.
