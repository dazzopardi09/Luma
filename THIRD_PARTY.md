# Components and rebuilding

The Git checkout contains Luma sources, project files, documentation, tests and the original Luma icon resource. It does not ship an app, linked media libraries, test films or an Apple SDK. The first build obtains the following archives over HTTPS. [fetch.py](fetch.py) pins their SHA-256 hashes and checks each download before extraction. [Scripts/deps.sh](Scripts/deps.sh) builds the C libraries. The Xcode project and [build.sh](build.sh) specify the link inputs.

| Component | Inputs and upstream terms |
| --- | --- |
| [FFmpeg 8.1.4](https://ffmpeg.org/releases/ffmpeg-8.1.4.tar.xz) | Static libavformat, libavcodec, libavutil and libswresample. The configuration does not enable GPL or nonfree options. See Vendor/ffmpeg/LICENSE.md and COPYING.LGPLv2.1 for the LGPL 2.1 or later build. |
| [libsmb2](https://github.com/sahlberg/libsmb2/tree/aff9fa6ba9f41cfd3c15d184554601ec3f6d8d03) | The client library and headers are LGPL 2.1 or later. See Vendor/smb/COPYING and LICENCE-LGPL-2.1.txt. |
| [AetherEngine](https://github.com/superuser404notfound/AetherEngine/tree/e822abff1bfe833a26e0a6be17697e09f738e012) | Seven spatial audio Swift files, copyright Vincent Herbst. See Vendor/AetherEngine/LICENSE for LGPLv3 and its Apple Store / DRM exception. The exception is specific to this component and preserves source obligations. |
| [LibTrueHD](https://github.com/superuser404notfound/LibTrueHD/tree/73bee84d7ac7b8619db570e36490b92761fe91a6) | Prebuilt Apple decoder slices and headers. The wrapper is MIT, copyright Quick104 and Vincent Herbst. Read Vendor/LibTrueHD/LICENSE, LICENSE-APACHE, NOTICE and the included crate notices for the decoder, dependencies, source revisions and attribution. |
| [libdovi](https://github.com/quietvoid/dovi_tool) | Prebuilt [mpvkit 3.3.2 framework](https://github.com/mpvkit/libdovi-build/releases/tag/3.3.2). Upstream libdovi is MIT. Check the precise build and transitive licence notices before distributing any binary. |
| Apple frameworks | Supplied by Xcode under Apple's terms. |

## Modify and relink locally

1. Run `python3 -B fetch.py` in a fresh checkout. Keep the local source you edit. The fetcher validates new downloads and preserves existing, locally modified sources marked with the same revision.
2. Modify the applicable files in `Vendor/ffmpeg`, `Vendor/smb` or `Vendor/AetherEngine/Sources/AetherEngine/Audio/Spatial`. You can also replace the decoder or framework with a compatible build at the matching platform path in Vendor.
3. Move the generated `.build/appletvos` and `.build/macosx` folders aside if present. In Xcode select **Product → Clean Build Folder**, then rebuild. This recompiles the C archives, compiles the Swift sources and links a fresh executable. Use the same team to run your modified build. The unsigned command-line equivalent is `bash build.sh tv`. For the Mac test harness use `bash build.sh host`.
4. Keep copies of any changes elsewhere before replacing Vendor or switching pinned revisions. To restore pristine sources, move Vendor and .build aside and rebuild from the pinned downloads.

## Before any binary distribution

The [Luma licence](LICENSE.md) covers the original project only. Each dependency retains its own rights and obligations. Review [FFmpeg's checklist](https://ffmpeg.org/legal.html), the [LGPL 2.1](https://www.gnu.org/licenses/old-licenses/lgpl-2.1.html) and [LGPL 3](https://www.gnu.org/licenses/lgpl-3.0.html) and all upstream notices. Plan for the exact corresponding source, modifications, build scripts, notices, relinking materials, applicable installation information and the recipient's rights to modify and debug the libraries. Check the compatibility of the application terms, static linking, distribution channel, codec rights and Apple's signing rules before sharing a binary, including through TestFlight. This source checkout alone does not establish clearance to distribute an app.
