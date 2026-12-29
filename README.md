# Luma for Apple TV

Browse your Plex library, pick up the next episode and find where to watch a film with the Siri Remote. Luma runs on Apple TV and talks directly to your home Plex server. The Mac can sleep once installed if it doesn't host Plex or your media.

**Build 67 · Private testing · tvOS 18 or later**

## How do I put it on my TV?

[![Install Luma on Apple TV. Open the setup video.](docs/Luma-Setup.jpg)](docs/Luma-Setup.mp4)

**[Watch the setup video (1 min 41 s)](docs/Luma-Setup.mp4)** · [Chapters and tips](docs/VIDEO.md) · [English captions](docs/Luma-Setup.srt)

If GitHub shows a file page, click **Download raw file** and open the MP4 in QuickTime Player.

| What you have | Where to start |
| --- | --- |
| A Mac and an AI coding assistant that can run commands | [Copy the installation prompt](AI-INSTALL.md) |
| A Mac and no coding experience | [Follow the click-by-click instructions](INSTALL.md) |
| An Apple TV without a Mac | A GitHub account alone can't install Luma. [How a future TestFlight invitation would work](INSTALL.md#without-a-mac) |

This repository is private. Accept the owner's invitation on GitHub with your own account first. The current build uses Xcode. It has no App Store listing or active TestFlight invitation.

**Prefer to skip the weekly Run?** After your first Xcode install, double-click `Renew Luma.command` in the Luma folder on your Mac. Choose **1 · Enable or update**, select the TV and confirm. [Automatic renewal](INSTALL.md#automatic-renewal) uses your own Xcode signing account. Give the Mac and TV time together on the network with Luma closed before the seven-day expiry.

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

Luma's original code and artwork are source-available under [PolyForm Noncommercial 1.0.0](LICENSE.md). You can use, modify and share them for permitted noncommercial purposes under those terms. [Third-party components](THIRD_PARTY.md) retain their own licences.

For a paid product, resale or another commercial use outside those terms, contact the repository owner before proceeding. Open an issue requesting a private conversation and keep financial details out of the issue. Commercial terms, including any agreed share of profits, require a separate written agreement. No percentage is set here.

Luma is an independent project. Apple, Plex and the providers listed in the app do not sponsor it.
