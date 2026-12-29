# Luma for Apple TV

Browse your Plex library, pick up the next episode and find where to watch a film with the Siri Remote. Luma runs on Apple TV and talks directly to your home Plex server. The Mac can sleep once installed if it doesn't host Plex or your media.

**Build 69 · Private testing · tvOS 18 or later**

## What’s new in build 69

- **Home** now shows up to six portrait posters per row. Pause on a poster to read a summary. Continue Watching keeps your progress bar and respects the episode spoiler setting.
- **Playback** can resynchronise automatically after a sustained buffering pause. If sound or subtitles still drift, press Down and choose **More → Resync playback** to reload at your current position without changing your timing settings.

We tested recovery with simulated interruptions on a Mac. We’re still checking lip sync and subtitle timing on Apple TV. The videos and illustrated guide show build 67, so Home and the playback menu look a little different.

## Install Luma on your Apple TV

**[Start with the illustrated installation guide](docs/guide/INSTALL.md)** · [Download the PDF](docs/guide/Luma-Installation-Guide.pdf)

Accept your private GitHub invitation first. You’ll need a Mac with Xcode, an Apple Account and an Apple TV running tvOS 18 or later. For library playback, have your Plex server running. This beta installs through Xcode and has no App Store or TestFlight listing.

| If you prefer… | Start here |
| --- | --- |
| A quick walkthrough | [Watch the setup video (1 min 41 s)](docs/Luma-Setup.mp4) · [Chapters and credits](docs/VIDEO.md) · [Captions](docs/Luma-Setup.srt) |
| Help from an AI coding assistant on your Mac | [Copy the installation prompt](AI-INSTALL.md) |
| A shorter checklist | [Quick install and troubleshooting](INSTALL.md) |
| To check your options without a Mac | [How a future TestFlight invitation would work](INSTALL.md#without-a-mac) |

**Prefer to skip the weekly Run?** After your first Xcode install, double-click `Renew Luma.command` in the Luma folder on your Mac. Choose **1 · Enable or update**, select the TV and confirm. [Automatic renewal](INSTALL.md#automatic-renewal) uses your own Xcode signing account. Give the Mac and TV time together on the network with Luma closed before the seven-day expiry.

## Watch Luma in action

[![Watch the Luma explainer](docs/media/Luma-Explainer-Poster.jpg)](docs/media/Luma-Explainer.mp4)

| Video | English captions |
| --- | --- |
| [Full explainer (2 min 11 s)](docs/media/Luma-Explainer.mp4) | [Explainer captions](docs/media/Luma-Explainer.srt) |
| [Short preview (52 s)](docs/media/Luma-Social.mp4) | [Preview captions](docs/media/Luma-Social.srt) |

If GitHub shows a file page, choose **Download raw file** and open the MP4 in QuickTime Player.

Music in both previews is [“Luminance” by Scott Buckley](https://www.scottbuckley.com.au/library/luminance/), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), cut to length and mixed under a voice. The voice is AI-generated with ElevenLabs. The artwork is AI-generated and the screens are recreated with fictional titles. See [credits and licences](docs/media/CREDITS.md) for the videos, posters and guide.

## First evening with Luma

- Choose **Link Plex**, approve the code on your phone and select your local server.
- In **Set up Luma**, pick **Services and sound**. Tick the services you use or choose **Plex only**. Choose your speakers and save.
- Open **Movies** or **TV Shows**. Pause on a poster to read the summary. Use **Playback Options** on a title to change sound or subtitles.
- Hold the centre button on a sidebar item to reorder or hide sections. Return to **Settings → Set up Luma** to change services later.

### Bring your own setup

| Feature | What you can do |
| --- | --- |
| Services and sound | Choose Australian streaming tabs. Search Plex and Discover together. Sign in and watch in the provider’s own app. |
| [Sports & Plex Live TV](INSTALL.md#sports-and-iptv) | With a compatible tuner, browse your Plex Live TV guide and watch live sport directly in Luma. Add shortcuts to Stan Sport, Kayo Sports or Foxtel. |
| [Shield & receiver](INSTALL.md#shield-and-receiver) | Set up a compatible networked Denon and Plex on NVIDIA Shield. Choose Ask or Automatic for eligible TrueHD and DTS-HD movies and episodes, including Atmos and DTS:X. |

The Shield plays the entire title over its HDMI connection. Luma can switch the receiver back when Plex stops. For wake and launch, use the [one-time Mac pairing step](INSTALL.md#optional-wake-and-launch). Without it, leave Plex open on the Shield. Apple TV’s own HDMI audio behaviour stays the same.

These are private beta features. Check [requirements and limitations](INSTALL.md#optional-features) before testing. Luma supplies no subscriptions or channels.

## Help improve Luma

Tell us the screen you were on, the remote button you pressed, what you expected and what happened. Include the build and tvOS version. Leave out account names, home addresses, server details, link codes and tokens. [Contributor notes and tests](CONTRIBUTING.md) cover the build and privacy checks.

## Licence and commercial use

The original app code and app artwork are source-available under [PolyForm Noncommercial 1.0.0](LICENSE.md). You can use, modify and share them for permitted noncommercial purposes under those terms. [Third-party components](THIRD_PARTY.md) retain their own licences. The videos, posters and illustrated guide have [separate credits and licence terms](docs/media/CREDITS.md).

For a paid product, resale or another commercial use outside those terms, contact the repository owner before proceeding. Open an issue requesting a private conversation and keep financial details out of the issue. Commercial terms, including any agreed share of profits, require a separate written agreement. No percentage is set here.

Luma is an independent project. Apple, Plex and the providers listed in the app do not sponsor it.
