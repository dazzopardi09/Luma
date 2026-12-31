# Contributing to Luma

Start with a small change and describe the TV screen and remote sequence it affects. Include the expected behaviour and what you tested. Use synthetic fixtures. Keep actual viewing history, device identifiers, tokens, network details, personal signing settings, third-party media and private captures out of contributions.

The project uses [PolyForm Noncommercial 1.0.0](LICENSE.md) for original work. Only contribute work you have the right to share under those terms. Contributors keep their rights. Commercial use of contributions may need separate permission from the relevant rights holders. See [third-party terms](THIRD_PARTY.md) before changing a dependency or distributing builds.

## Local checks

Use full Xcode with the tvOS platform. The project uses the selected Xcode or an explicit DEVELOPER_DIR. The first build needs internet access. All commands below start at the repository root.

| Command | What it checks |
| --- | --- |
| `bash build.sh tv` | Build the native tvOS target without signing and validate the compiled icon. The result is under .build/Products/Debug-appletvos. |
| `bash Tests/run.sh` | Updater and renewal tests plus Swift suites covering episodes, navigation, watch status, poster repair and sports. |
| `bash Tests/run.sh --media` | Add the macOS 15+ Apple silicon harness and synthetic caption, seek, audio timing and local HLS tests. Requires ffmpeg and ffprobe on PATH with libx264 support. |
| `bash Tests/playback.sh` | Check subtitle cues, audio gaps, partial reads and stall recovery with a muted Mac player. Requires Apple silicon, macOS 15+, ffprobe and FFmpeg with libx264 and libx265. Allow a few minutes. |
| `bash build.sh host` | Build the Mac-only test executable at .build/tests/mux. |
| `python3 -IB Tests/UpdateCheck.py` | Release hashes, source changes, stale requests, cancellation and install authorisation. |
| `python3 -IB Tests/RenewalCheck.py` | Offline renewal, cancellation, profile, signing and device checks with simulated system calls. |
| `python3 -B Tests/source.py` | Check tracked paths, project settings, the licence, artwork and required files before sharing. |

Tests/check.sh is an optional comparison for specific user-supplied multi-track media. It expects MOVIE and STICK paths and the track layouts and durations in Tests/mux.py. It is outside the synthetic test suite. No films are provided.

## Project layout

- App contains the tvOS interface, Plex client, playback coordination and settings. Core contains the Objective-C media pipeline.
- The **Prepare media libraries** phase runs before compilation. It needs network access on a fresh checkout and writes under Vendor and .build, so Xcode script sandboxing is off for this project. Inspect the scripts before running them.
- The project ships the original layered icon in Branding/Assets.car. The editable generator is Branding/Icon.swift. Run `bash Branding/rebuild.sh` only if changing the artwork. Rebuilding it requires a working tvOS asset runtime in Xcode.
- For optional Trakt integration, register your own application at [Trakt](https://developer.trakt.tv/apps). Set only its public client ID in the local LUMA_TRAKT_CLIENT_ID build setting. Leave this value empty in commits. Never embed client secrets or personal tokens. Check Trakt's access rules before offering this to other users.

Keep signing and provisioning changes out of pull requests. Inspect `git diff --cached` and run the source check before pushing. If you change the artwork or published dependencies, review the new files and update the corresponding checksums deliberately.


## Preparing a release

The public update feed is `Updates.json` on main. Never replace an already announced app build under the same number. Prepare a new build number in both Xcode configurations. Use the stock project without a local team or Trakt ID. Run `python3 -IB Scripts/update_luma.py --release "First change" "Second change"` with one to three short notes of up to 88 characters each. Include the generated file in the same commit as the corresponding source. Run the tests and review the staged file hashes. When a release changes the build recipe, helper or file layout, include manual Xcode and helper setup steps in the release notes.
