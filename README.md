# Luma for Apple TV

Search your Plex library and Australian streaming listings with one remote. Play your own films and shows in Luma, or open a title in the provider’s app where supported.

**Public beta · Build 89 · tvOS 18+**

[See it in action](#watch-luma-in-action) · [Set up with AI](#set-up-luma-with-ai) · [Check your setup](#what-you-need) · [Install Luma](INSTALL.md) · [Set up Shield and Plex](INSTALL.md#shield-and-receiver) · [Get the PDF](docs/guide/Luma-Installation-Guide.pdf)

![Luma Home with six portrait posters, Continue Watching and Recently Added](docs/guide/images/01-home.jpg)

*Illustration with fictional titles and AI-generated artwork.*

## What’s new in build 89

- **See what each suggestion is about.** **More like this** now opens a full screen with artwork, a short summary and a row of posters. Move left or right to browse, then press **OK** to open a title.
- **Fewer false stalls.** When you press OK to resume, Luma checks the player’s position directly if progress updates are late. Buffered playback still resumes in place.
- **Recovery at your last confirmed position.** If Luma can’t confirm progress for eight active seconds after a resume or seek, it tries one fresh stream. If a menu is open, Luma waits for you to return to the timeline. If prompted, press **OK** to reconnect. A prolonged outage can still stop playback.
- **Stay in control.** Press **OK** during reconnection to pause when the picture returns. Press **Up** on the timeline to scrub or **Down** for controls.

## Software updates

Luma checks GitHub when you open it. See what changed and choose **Update now** or **Later** with your remote. You can check again in **Settings → Profile & AI → Software updates**.

[Set up updates on your Mac](INSTALL.md#software-updates) once to use the button. The paired Mac builds and signs the update while Luma stays open. You can switch off automatic checks on the TV.

## Sports recordings

- **[Sports → Recordings](INSTALL.md#record-a-sports-broadcast)** brings recorded matches and episodes together, newest first. You can still browse them after disconnecting the tuner.
- **Separate Plex folders.** Luma prefers **Recordings** for films and **Recordings TV** for episodes. You can change the destination before confirming. Luma remembers each choice separately.

## Also in Luma

- **[Record live sport](INSTALL.md#record-a-sports-broadcast)** from the Plex guide. Schedule a single programme or record from now. Choose a library and allow extra time for a late finish. Plex DVR records even while Apple TV sleeps.
- **Play back saved matches.** Luma now handles H.264 video and AAC audio in MPEG transport stream recordings, including when you resume partway through.
- **[Ask Luma](INSTALL.md#ask-luma)** for something to watch. Type or dictate a request and give feedback on suggestions. Local picks work without an AI account. ChatGPT and Claude are optional.
- **[Set up a second player](INSTALL.md#shield-and-receiver)** with the step-by-step guide to Shield power settings, Plex profiles, HDMI passthrough, receiver inputs and optional wake pairing.

Coming from build 85 or earlier? Pull the latest code and run Luma from Xcode once more with the same Apple team and bundle identifier. Keep the existing app installed to preserve your settings. See [installation and updates](INSTALL.md) for current menu names. The illustrated PDF shows an earlier build.

## Watch Luma in action

These five clips show Luma on Apple TV (build 73).

- [Find which app a film is on (12 s)](docs/media/clips/Luma-01-One-search.mp4)
- [See if a show is free to watch (17 s)](docs/media/clips/Luma-02-Where-to-watch.mp4)
- [Go straight to the episodes (14 s)](docs/media/clips/Luma-03-Episodes.mp4)
- [Check what sport is on now (11 s)](docs/media/clips/Luma-04-Sport.mp4)
- [Choose Apple TV or Shield for playback (13 s)](docs/media/clips/Luma-05-Playback.mp4)

### NVIDIA Shield setup

Pick a title on Apple TV and let Plex on the Shield play both picture and sound. This optional setup needs a [compatible Denon receiver](INSTALL.md#shield-and-receiver).

1. [Prepare the Shield and Plex (53 s)](docs/media/clips/Luma-Shield-preparation.mp4) · [English captions](docs/media/clips/Luma-Shield-preparation.srt)
2. [Connect the Shield and receiver in Luma (19 s)](docs/media/clips/Luma-06-Shield-setup.mp4)
3. [Choose Ask or Automatic for compatible titles (19 s)](docs/media/clips/Luma-07-Automatic-handoff.mp4)
4. [Optional · Pair the Shield so Luma can wake it (18 s)](docs/media/clips/Luma-08-Wake-the-Shield.mp4)

### Full tour

[Watch the explainer (2 min 11 s)](docs/media/Luma-Explainer.mp4) · [English captions](docs/media/Luma-Explainer.srt) · [Credits](docs/media/CREDITS.md)

Music is [“Luminance” by Scott Buckley](https://www.scottbuckley.com.au/library/luminance/), [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), cut to length and mixed under the AI voice from ElevenLabs. The illustrated film shows an earlier layout.

## Set up Luma with AI

On your **Mac**, open a coding assistant that can work with files and run commands, such as Codex or Claude Code. Turn on your Apple TV, connect it to the same home network and keep the remote handy. Copy the whole box below into the assistant.

```text
Please install Luma on my Apple TV. I’m new to Xcode. Do the work you can
on this Mac. When I need to do something, give me one step at a time,
tell me exactly where to click and wait for me.

Use https://github.com/dazzopardi09/Luma.git over HTTPS. Check my Mac,
free space and Xcode first. Show me where you’ll save the project.
Use a new folder unless I already have the right copy. Read AI-INSTALL.md
and INSTALL.md there and follow the installation steps. Check the build
scripts first and stop if a download fails verification.

Confirm which Apple TV is mine. Ask before registering, signing or installing
the app. I’ll enter passwords and codes directly in Apple and Plex.
Never ask for them in chat. Don’t spend money, delete anything, change my
Plex server or enable background tasks without asking.

Check that Luma actually opens on the TV. Help me link my Plex library,
pick the services I use and try pause and resume on a title I choose.
Explain the seven-day limit for free signing. Offer renewal alone or renewal
with TV updates. Ask before installing a helper or enabling a login job.
Finish by telling me what worked and what still needs my input.
```

You’ll handle Apple sign-in, pairing and Plex approval yourself. [See the full assistant instructions](AI-INSTALL.md) or [follow the pictures instead](docs/guide/INSTALL.md).

## What you need

- **Apple TV** running tvOS 18 or later, a Mac with Xcode and an Apple Account. Install from source. There’s no App Store or TestFlight version.
- **Your own Plex Media Server** on your home network for library playback. Keep the server and storage running. Once installed, your Mac can sleep while you watch unless it hosts either one.
- **Your own provider apps and subscriptions** for streaming. Choose only the services you use or select **Plex only**. Luma supplies no films, channels or subscriptions.

## What you can watch

| Pick a title | Where it plays |
| --- | --- |
| **Your Plex library** | Watch in Luma. Browse six posters across, pause on a poster for its summary and choose **Playback Options** for sound and subtitles. |
| **Streaming** | Search Plex and Australian Plex Discover listings together. Choose from 10 services, including 9Now, 10 and Paramount+. Luma can open programme pages directly in 10 and 9Now. Sign in and watch in each provider’s own app. |
| **[Sport and Plex Live TV](INSTALL.md#sports-and-iptv)** | Add shortcuts for Stan Sport, Kayo Sports or Foxtel. A compatible Dispatcharr tuner and guide already set up in Plex let you watch supported sports channels in Luma. |
| **[Optional home theatre setup](INSTALL.md#shield-and-receiver)** | Hand eligible titles to Plex on an NVIDIA Shield via a compatible networked Denon receiver. Choose **Ask** or **Automatic**. |

For a compatible TrueHD Atmos or DTS:X soundtrack, the Shield plays **both picture and sound** over its own HDMI connection. Luma switches inputs and can switch back when playback stops. Apple TV’s HDMI audio behaviour stays the same. [Pair once for wake and launch](INSTALL.md#optional-wake-and-launch) or leave Plex open on the Shield.

## Install on Apple TV

**[Follow the illustrated guide](docs/guide/INSTALL.md)** · [Quick install](INSTALL.md) · [Copy a prompt for your Mac coding assistant](AI-INSTALL.md)

1. In Xcode, choose **Clone Git Repository** and paste `https://github.com/dazzopardi09/Luma.git`.
2. Pair your Apple TV, select your team in **Signing & Capabilities**, choose your TV as the destination and press **Run**.
3. Choose **Link Plex**, approve the code at [plex.tv/link](https://plex.tv/link) and select your local server. Pick **Services and sound** to choose services and speakers.

[Setup walkthrough (1 min 41 s)](docs/Luma-Setup.mp4) · [Chapters and credits](docs/VIDEO.md) · [Captions](docs/Luma-Setup.srt)

The videos and PDF show an earlier layout. Sports now uses the full library width. From build 87, use **OK** to pause or resume and **Up** on the timeline to scrub. See [Using the remote](#using-the-remote). If GitHub opens a file page, choose **Download raw file** to watch the MP4.

**Free signing expires after seven days.** Run again in Xcode or enable the optional [automatic renewal helper](INSTALL.md#automatic-renewal) after your first successful install. It needs your Mac awake and signed in periodically, the TV reachable and Luma closed. Apple may ask you to sign in again.

## Using the remote

- Hold the centre button on a sidebar item to reorder or hide sections. Change services later in **Settings → Set up Luma (under Profile & AI)**.
- Hold a Continue Watching poster and choose **Remove from Continue Watching** to hide it here or remove it for your Plex account. Restricted profiles can only hide it here. The file and watched status stay intact.
- **Delete movie from disk** and **Delete episode from disk** are separate actions where Plex allows deletion. Confirming permanently removes the selected file from the server for everyone.
- During a movie or episode, click **OK** (centre) to pause and click again to resume. **Play/Pause** does the same. The timeline shows **Playing**, **Paused** or **Buffering**.
- Press **Up** on the timeline to scrub, then **OK** to play from the preview or **Back** to cancel. Press **Down** for controls. When a skip prompt is visible, **Up** uses that shortcut.
- Luma can recover after a buffering pause. If sound or subtitles still drift, press Down and choose **More → Resync playback**.

## Help improve Luma

[Report a problem or suggest a feature](https://github.com/dazzopardi09/Luma/issues/new/choose). Include the screen, remote button, expected result, build and tvOS version. Leave out account names, server details, link codes and tokens. [Contributor notes and tests](CONTRIBUTING.md) cover the build and privacy checks.

## Licence and commercial use

The original app code and app artwork are source-available under [PolyForm Noncommercial 1.0.0](LICENSE.md). You can use, modify and share them for permitted noncommercial purposes under those terms. [Third-party components](THIRD_PARTY.md) retain their own licences. The videos, posters and illustrated guide have [separate credits and licence terms](docs/media/CREDITS.md).

For a paid product, resale or another commercial use outside those terms, contact the repository owner before proceeding. Open an issue requesting a private conversation and keep financial details out of the issue. Commercial terms, including any agreed share of profits, require a separate written agreement. No percentage is set here.

Luma is an independent project. Apple, Plex and the providers listed in the app do not sponsor it.
