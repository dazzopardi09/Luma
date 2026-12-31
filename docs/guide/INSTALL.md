# Luma: installation and setup guide

Luma is an independent Apple TV app for the Plex Media Server you already have. This guide takes you from the source code to your first film, and assumes you have never used Xcode or compiled an app.

![Luma's Home screen, with Continue Watching above Recently Added](images/01-home.jpg)

> [!NOTE]
> **Public beta.** You need a Mac and Apple’s free Xcode app to install Luma. There’s no App Store or TestFlight version. Already installed? Go to the [quick start](#quick-start-luma-is-already-installed).

**About the pictures.** The illustrations use a fictional library, account and server. Your titles and the order of detected apps will differ. Mint numbers show you where to look.

**Checked on 30 December 2026** against Luma 1.0 (build 71). The playback controls in section 16 below reflect build 87. The original PDF shows the earlier controls. Menus in other apps can change.

## Contents

- [Quick start: Luma is already installed](#quick-start-luma-is-already-installed)
- [First-play checklist](#first-play-checklist)
1. [What is Luma?](#1-what-is-luma)
2. [Features and current limitations](#2-features-and-current-limitations)
3. [What you need](#3-what-you-need)
4. [Getting Xcode ready](#4-getting-xcode-ready)
5. [Copying Luma from GitHub](#5-copying-luma-from-github)
6. [Pairing the Apple TV over your network](#6-pairing-the-apple-tv-over-your-network)
7. [Choosing your team for signing](#7-choosing-your-team-for-signing)
8. [Installing Luma with Run](#8-installing-luma-with-run)
9. [First launch and linking Plex](#9-first-launch-and-linking-plex)
10. [Choosing your Plex server](#10-choosing-your-plex-server)
11. [Streaming services and sound](#11-streaming-services-and-sound)
12. [Languages and subtitles](#12-languages-and-subtitles)
13. [Sports apps and Plex Live TV](#13-sports-apps-and-plex-live-tv)
14. [Shared folders and the NVIDIA Shield](#14-shared-folders-and-the-nvidia-shield)
15. [Trakt (optional)](#15-trakt-optional)
16. [Siri Remote controls and shortcuts](#16-siri-remote-controls-and-shortcuts)
17. [Renewing and updating Luma](#17-renewing-and-updating-luma)
18. [Troubleshooting and FAQ](#18-troubleshooting-and-faq)

## Quick start: Luma is already installed

Have your phone nearby, and make sure your Plex server is switched on.

1. Open Luma and select **Link Plex**.
2. On your phone, go to [plex.tv/link](https://plex.tv/link). Sign in if asked, then type the code from your TV.
3. Back on the TV, check that the account name is yours and choose your server.
4. The **Set up Luma** panel opens by itself the first time. Select **Services and sound**, tick your streaming services, pick your sound system, then choose **Save and go Home**. You can find the panel again under **Settings → Set up Luma**.
5. Move Left to open the sidebar. Open **Settings → Languages & Subtitles** and check the three choices.
6. On Home, highlight something and press **Play/Pause**.

Chapters 9 to 12 show each of these steps with pictures.

## First-play checklist

- [ ] The server name at the bottom of the sidebar is the right one.
- [ ] Your films and shows appear under Movies and TV Shows.
- [ ] A film starts, and you can hear it.
- [ ] The audio language is the one you expected.
- [ ] Subtitles appear when the audio isn't in your main language, if the file has them.
- [ ] Right skips forward and Left goes back.
- [ ] After you stop partway, the title shows up in Continue Watching.
- [ ] Pressing Play/Pause on that tile picks up where you left off.

## 1. What is Luma?

Luma puts your own films and series next to your streaming services on one Apple TV screen. Your library comes from your Plex Media Server and plays inside Luma. Streaming titles are listed in Luma and open in each service's own app.

It isn't made by Plex, and it doesn't replace your server.

![Your Plex server and your phone both connect to Luma on the Apple TV. The Mac is only used to install and update](images/02-how-it-fits.jpg)

The Mac is only there to install, renew and update the app. It can sleep while you watch, as long as it isn't also running your Plex server, your tuner or anything else you're playing from.

Luma is an independent project. It isn't affiliated with or endorsed by Apple, Plex, Dolby, NVIDIA, Denon, Dispatcharr, Trakt or any streaming service. It isn't on the App Store, so check with the project before you trust a listing that says otherwise.

The project's own code is shared under the [PolyForm Noncommercial License 1.0.0](https://polyformproject.org/licenses/noncommercial/1.0.0). You can use, change and share it for personal and other noncommercial purposes. The media libraries it downloads have their own licences.

## 2. Features and current limitations

**What it does**

| Area | What you get |
|---|---|
| Home | Six portrait posters per row. Pause on a poster for a summary. Move down to the next shelf |
| Movies and TV Shows | Six posters across, summaries when you pause on a poster, an A to Z index, sorting and filters |
| Series | A picture for every episode. Select one and it plays |
| Playback | Scrubbing, audio and subtitle choices, chapters and skip buttons where Plex supplies them |
| Yours | My List, suggestions from your own library, a sidebar you can rearrange |
| Streaming | Netflix, Stan, Prime Video, BINGE, HBO Max, ABC iview, SBS On Demand, 9Now, 10 and Paramount+. Australian listings open in each provider’s own app |
| Search | The search on the Streaming page covers your own libraries and streaming together |
| Where to watch | Each streaming title lists offers from the services you selected, free or with a subscription. Some titles have no listing |
| Shared folders | Play video files from a shared folder on your network, without Plex |
| Sports | Shortcuts to Stan Sport, Kayo Sports and Foxtel, which open in their own apps. Supported sports channels from Plex Live TV play in Luma |
| NVIDIA Shield | Optional. Luma can hand an eligible movie or episode to Plex on a Shield, so your receiver gets the original soundtrack |

![The Movies page. 1 is Sort and filter. 2 is the A to Z index](images/20-library.jpg)

![A series page with an episode highlighted. 1 is the row of actions. 2 is the highlighted episode, and its story is at the top](images/21-episodes.jpg)

**What it doesn't do**

- Luma doesn't change tvOS, and it can't make the Apple TV pass TrueHD Atmos or DTS:X through to a receiver untouched. The [Shield option](#send-a-movie-to-an-nvidia-shield) gets around this by playing the title on a different box.
- It doesn't supply channels, sports passes or streaming subscriptions.
- It doesn't sign in to streaming services for you, and it can't see which plans you pay for.
- It can't read your viewing history from streaming apps.
- It needs your own Plex server, on the same home network. There's no library built in, and it can't connect to a server somewhere else.
- Streaming listings are for Australia only.
- Video previews while scrubbing only appear if your Plex server has already made them. Without them, you may see a chapter picture instead.
- Family profiles hide libraries inside Luma. They aren't a parental control for the Apple TV or for your Plex server.

## 3. What you need

**To use Luma**

| | |
|---|---|
| Apple TV | One running **tvOS 18.0 or later**. Apple released tvOS 18 for Apple TV HD and Apple TV 4K. We haven't tested Luma on every model |
| Plex | A working [Plex Media Server](https://www.plex.tv/media-server-downloads/) with at least one library, and your Plex account |
| Network | The Apple TV and the server must be on the same home network. Luma can't use a remote server |
| Phone or computer | Any web browser, for the sign-in code |

**To install it as well**

| | |
|---|---|
| Source code | [Luma on GitHub](https://github.com/dazzopardi09/Luma). Anyone can clone the public project |
| Mac | One that can run a version of Xcode that suits your Apple TV. The project was checked on a Mac with Apple silicon |
| Xcode | Luma was checked with **Xcode 26.1.1**, which needs macOS Sequoia 15.6 or later. If your TV runs a newer tvOS, use a newer Xcode that supports it. Check [Apple's table](https://developer.apple.com/support/xcode/) |
| Apple Account | A free one works, but its *profile* expires seven days after Apple issues it, so you'll need to renew Luma. See [chapter 7](#7-choosing-your-team-for-signing) |
| Space and time | Several gigabytes for Xcode and tvOS, plus time to download them |

**Optional:** sports apps or a Plex Live TV tuner ([chapter 13](#13-sports-apps-and-plex-live-tv)), a shared folder, or an NVIDIA Shield with a compatible Denon receiver ([chapter 14](#14-shared-folders-and-the-nvidia-shield)), or a Trakt account ([chapter 15](#15-trakt-optional)).

## 4. Getting Xcode ready

Luma comes as *source code*, the text files an app is made from. **Xcode**, Apple's free app-making tool, turns those files into an app and puts it on your TV. You won't have to write any code.

![The five stages: get ready, clone, pair, sign and run](images/03-build-stages.jpg)

1. Install [Xcode from Apple](https://apps.apple.com/app/xcode/id497799835). Open it once and let it finish setting up.
2. Go to **Xcode → Settings → Components**. If **tvOS** isn't installed, get it. Some versions call this page **Platforms**. Wait for the download to finish.
3. Go to **Xcode → Settings → Apple Accounts** and add your own Apple Account. Older versions call it **Accounts**. Only sign in inside Apple's own window.

## 5. Copying Luma from GitHub

GitHub is the website that holds the project. Making a copy on your Mac is called *cloning*. You only do it once. Later, **Integrate → Pull** fetches new versions into the same copy.

![1 is the Code button. 2 copies the address. 3 starts the clone in Xcode. 4 makes the copy](images/26-clone-in-xcode.jpg)

1. Open [github.com/dazzopardi09/Luma](https://github.com/dazzopardi09/Luma) on your Mac.
2. Choose **Code → HTTPS**. Copy the address with the button beside it.
3. In Xcode choose **Clone Git Repository** on the welcome screen, or **Integrate → Clone** in the menu bar.
4. Paste `https://github.com/dazzopardi09/Luma.git` and choose **Next**.
5. Choose an empty folder you can keep. You’ll use this copy for updates.
6. Select **Clone**. You can copy the public project without signing in to GitHub.

The project should open by itself. If it doesn't, find the new folder in Finder and double-click **Luma.xcodeproj**. You're in the right place when a blue **Luma** icon is at the top of Xcode's left sidebar.

**If Xcode can’t clone it,** open [GitHub Desktop](https://desktop.github.com/), choose **File → Clone Repository → URL** and paste the same address. Open **Luma.xcodeproj** from the new folder.

> [!TIP]
> Only build a copy you trust. Get it from the address above, not from a ZIP or a link that somebody sends you.

## 6. Pairing the Apple TV over your network

Pairing lets the Mac send apps to your TV. You don't need a cable.

![On the Apple TV, open Remote App and Devices. On the Mac, choose the Apple TV and Pair, then type the code](images/04-pair-apple-tv.jpg)

1. Put the Mac and the Apple TV on the same home network. Don't use guest Wi-Fi.
2. On the Apple TV, open **Settings → Remotes and Devices → Remote App and Devices**, and leave that page open.
3. On the Mac, choose **Window → Devices and Simulators** in Xcode. If your version has **Device Hub**, open that instead and choose **+ → Pair Nearby Device**.
4. Choose your Apple TV and select **Pair**. Type the code from the TV.

Wait until the TV shows as connected. If it was already paired, move on. Apple has a [pairing guide](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub) with more detail.

## 7. Choosing your team for signing

An Apple TV only runs apps that carry a *signature*, which ties the app to an Apple Account. Xcode makes it for you, together with a *provisioning profile*, a small file from Apple that says which app may run on which TV and until when.

![1 is the project. 2 is the target. 3 is automatic signing. 4 is your team. 5 is your Apple TV. 6 is Run](images/27-signing-and-run.jpg)

1. In Xcode, click the blue **Luma** project at the top of the left sidebar.
2. Under **Targets**, choose **Luma**. Open **Signing & Capabilities**.
3. Leave **Automatically manage signing** ticked.
4. Under **Team**, choose your name. **Personal Team** is the free option.

Luma makes its identifier from your team. Leave it alone unless Xcode says it belongs to someone else. If that happens, add a few letters to the end once, and keep the same one from then on.

**Free or paid?**

| | Free Apple Account | Apple Developer Program |
|---|---|---|
| Cost | Nothing | US$99 a year, or the local price |
| How long Luma keeps opening | A free profile expires **7 days after Apple issues it** | Until the profile's expiry date. Apple says that's typically no more than a year |

Either way, signing runs out. Pressing Run again doesn't always give you a new week, because Apple can hand back the same profile. Check the actual expiry after Run: in Xcode, open **Signing & Capabilities** and select the small **i** beside the provisioning profile, or look at **Current expiry** when you turn on the [renewal helper](#17-renewing-and-updating-luma). The figures come from [Apple's membership page](https://developer.apple.com/support/compare-memberships/) and [account help](https://developer.apple.com/help/account/basics/about-your-developer-account), and they can change. [Chapter 17](#17-renewing-and-updating-luma) covers renewing, including an optional helper that can do it for you.

## 8. Installing Luma with Run

1. At the top of the Xcode window, choose **Luma** and then **your Apple TV's name**. A simulator or "Any tvOS Device" won't put Luma on your TV.
2. Keep the Apple TV awake and select the **Run** triangle.
3. If Xcode asks to register your device, allow it.
4. When Luma opens on the TV, choose **Allow** if tvOS asks about your local network. [Chapter 9](#9-first-launch-and-linking-plex) explains why.

The first Run downloads five media libraries, checks each one and builds them. Give it several minutes. Later runs are quicker.

**It worked when Luma opens on the TV** and shows **Link Plex**. "Build Succeeded" on the Mac only means the first half is done.

You can quit Xcode now. If you're using a free account, set up the [renewal helper](#17-renewing-and-updating-luma) while you're at the Mac.

## 9. First launch and linking Plex

You approve Luma on your phone, so you never type your Plex password on the TV.

> [!WARNING]
> **Allow Local Network access if tvOS asks.** Luma needs it to find your Plex server at home. If you chose Don't Allow, open the Apple TV's own Settings app, go to **General → Privacy & Security**, find **Local Network** and turn Luma on. Apple's guide doesn't describe that page, so its place can differ between tvOS versions.

1. Open Luma and select **Link Plex**.

![The first screen, with Link Plex highlighted](images/05-link-plex.jpg)

![1 is the code on the TV. 2 is plex.tv/link in the phone's browser. 3 is where you type the code](images/06-code-and-phone.jpg)

2. The TV shows a short code. On your phone, open a browser and go to [plex.tv/link](https://plex.tv/link).
3. Sign in to Plex if asked. Type the code from **your** TV and confirm.

The TV moves on by itself. For a fresh code while one is showing, select **New code**. If the code runs out, the TV goes back to the first screen and says "Plex needs a new sign-in". Select **Link Plex** again.

> [!TIP]
> Only type a code that's on your own TV, right now. Never enter one that somebody sends you.

## 10. Choosing your Plex server

![1 is the account name. 2 is the server to choose](images/07-choose-server.jpg)

1. Check the name under **Confirm your Plex account**. If it's wrong, select **Use a different account**.
2. Select your server. Luma saves the sign-in on this Apple TV and opens Home. The first time, the **Set up Luma** panel opens on top. Chapter 11 starts there.

**"Trust this local network?"** This is a different question, and it comes from Luma, not from tvOS. It appears if the secure connection to your server fails, or if your server only offers an unsecured address. Continuing means that other people on your network could see your Plex session and what you play. Choose **Use this trusted network** only at home, on a network you control. Otherwise choose **Cancel** and look at your server's secure connection settings.

## 11. Streaming services and sound

**The first time you link Plex,** Set up Luma opens by itself. Start at step 2.

**To come back later,** move Left from the first column to open the sidebar, then go down to **Settings** and start at step 1.

![The sidebar, with Settings highlighted](images/08-open-settings.jpg)

1. Select **Set up Luma**.

![The Settings menu, with Set up Luma highlighted](images/09-settings-set-up-luma.jpg)

2. Select **Services and sound**.

![The Set up Luma menu, with Services and sound highlighted](images/10-services-and-sound.jpg)

3. Review the ticks. Luma can recognise some installed apps and preselect free services. **Detected** says nothing about a subscription. Choose the services you want and select **Next**, or choose **Plex only**. You can tick apps Luma missed. Set up sport separately in [chapter 13](#13-sports-apps-and-plex-live-tv).

![The Streaming services list, with Next highlighted](images/11-streaming-services.jpg)

4. Choose **TV speakers**, **Soundbar** or **AV receiver**.

![The Sound system menu](images/12-sound-system.jpg)

5. Check the summary and select **Save and go Home**. **Save and set up sports** and **Save and set up Shield** save the same choices, then take you to those optional extras.

![Review setup, with Save and go Home highlighted](images/13-review-setup.jpg)

> [!NOTE]
> **The sound system choice is only a saved preference.** It's there for your setup summary. It doesn't change your receiver, your HDMI output or the sound format. Those are set in the Apple TV's own Settings app.

Ticking a service adds a tab under Streaming. The listings are for Australia. You watch in that service's own app. You'll need the provider's app and any required account or subscription. Some services are free.

### Find something across all your services

1. Move Left to open the sidebar and select **Streaming**. **All** mixes your services together. The other tabs show one service each, plus your Plex Watchlist. Up to six tabs fit on the screen. If you have more, keep moving Right and the row slides along. You see each service's popular titles, not everything it has.
2. To search, select **Search & services** at the top right. A short **Streaming** menu opens. Choose **Search Plex and streaming**, the first row, and type a title. Titles found in your library come first and are marked **Library**. The rest are marked **Discover**. Your search words go to your own server and to Plex Discover, which supplies the streaming listings.

![Search results. 1 is a title in your own library. 2 is a streaming result](images/23-search-results.jpg)

3. Select a streaming title to see **Where to watch**, then choose a service. Where to watch lists offers from the services you selected. Search can still find other Discover titles, so some results have no service to open. The Apple TV opens that service's app. Depending on the app, you may land on the title, a sign-in page or the app's home page.

![Where to watch, listing Stan with a subscription and SBS On Demand for free](images/24-where-to-watch.jpg)

If the direct link fails, you may see a QR code or an option to open the app and search there. Press Back to choose something else.

## 12. Languages and subtitles

Open the sidebar, choose **Settings** and select **Languages & Subtitles**.

![Settings, with Languages and Subtitles highlighted](images/14-settings-languages.jpg)

![The three language choices](images/15-languages-subtitles.jpg)

1. **Main language.** The one you read and speak most easily. Your subtitles use it.
2. **Audio.** *Original language* plays a film as it was made. The other choice prefers a dub in your main language when there is one.
3. **Subtitles.** *When audio differs* shows them only if the audio isn't in your main language. You can also choose *Always* or *Off*.

Luma starts with English, original language and *When audio differs*. A Korean film would play in Korean with English subtitles, if the file has them. A film in English would play without.

Luma reads the language labels in your files. If a label is missing or wrong, choose the track yourself: press **Down** during playback, then select **Audio** or **Subtitles**. A choice for one title beats these defaults.

![The playback controls, with Audio highlighted](images/22-player.jpg)

## 13. Sports apps and Plex Live TV

There are two ways to watch sport, and both are optional. **Kayo Sports**, **Foxtel** and **Stan Sport** open in their own apps, with your own subscription. Luma is only the shortcut. **Plex Live TV** channels play inside Luma, but they need a tuner you've already set up in Plex. Luma doesn't supply channels or subscriptions.

### Add your sports apps

1. Open **Settings → Set up Luma → Sports & IPTV**.
2. Select the apps you use: **Stan Sport**, **Kayo Sports** or **Foxtel**. The picture has all three ticked. Stan Sport is separate from the Stan tab under Streaming.
3. Choose **Save sports**. If you want live channels too, connect your tuner first, as described below.

![1 is the sports apps. 2 connects Plex Live TV](images/29-sports-menu.jpg)

Your choices appear under **My Sports** on the Sports page. Select one and Luma asks the Apple TV to open that app. The sport plays there, not in Luma. You need the app, an account and a plan that includes the sport. If Kayo or Foxtel won't open, Luma offers its App Store page or a code to scan with your phone. For Stan, it shows the code.

### Connect Plex Live TV

This is the most advanced part of the guide. Skip it if you don't already have a tuner in Plex.

![Your channels feed Dispatcharr, which feeds Plex, which feeds Luma. Luma also talks straight to Dispatcharr](images/16-live-tv-chain.jpg)

Build 71 works with one kind of tuner: [Dispatcharr](https://github.com/Dispatcharr/Dispatcharr), separate software that makes your channels look like an HDHomeRun TV tuner. Use only sources you have the right to watch. **Check all of these first:**

- The tuner is added to Plex under **Live TV & DVR**, and it's switched on.
- Plex uses an *XMLTV* guide for it, which is a guide file that Dispatcharr can supply. Plex's own built-in guide won't work here.
- Plex has the tuner's address in this form: `http://TUNER-ADDRESS:PORT/hdhr`. It must be a number address on your home network, with a port, and `/hdhr` at the end.
- That address doesn't change. Your router may call this a *static* or *reserved* address.
- **The Apple TV can reach that address too.** Luma reads the channel list straight from Dispatcharr and checks the stream there. A firewall, a guest network or a separate network for smart devices can block it, even when Plex works.
- Plex shows the tuner as switched on and connected, and its model is **Dispatcharr HDHomeRun**. Other tuners, including a real HDHomeRun, don't work in this build.
- You can play a channel in a Plex app. That's a good sign, but it isn't proof that Luma can play it.

The tuner can be on a different machine from Plex, and it can use any port. Plex's [XMLTV article](https://support.plex.tv/articles/using-an-xmltv-guide/) and the [Dispatcharr documentation](https://dispatcharr.github.io/Dispatcharr-Docs/) cover that side of the setup. Plex lists its guide data and DVR as Plex Pass features.

> [!TIP]
> **Test the direct link.** On a phone or computer on the same network as the Apple TV, open your tuner's address in a browser with `/lineup.json` added to the end. You should see a long list of channel names and numbers. If you don't, fix that before you try Luma.

**Then, in Luma:**

1. Open **Settings → Set up Luma → Sports & IPTV**. From the Sports page, **Manage sports** opens the same menu.
2. Choose **Connect Plex IPTV**. That's Luma's name for the Plex Live TV link.
3. Choose the DVR and address you recognise.
4. Luma counts the sports channels without playing one. If the number looks right, choose **Use this tuner**.

![Luma shows how many sports channels it found](images/30-check-tuner.jpg)

5. Choose **Save sports**. Nothing is kept until you do.

**To remove it,** choose **Manage sports → Disconnect Plex IPTV**, then **Save sports**.

### Watch from the Sports page

![1 is a live channel, with a made-up name. 2 is your sports apps. 3 is Manage sports](images/17-sports.jpg)

Select a channel to watch it in Luma, and press **Back** to return to the guide. Hold the centre button to save a channel. A live channel uses one of your tuner's connections.

**Not every channel appears.** Plex Live TV lists enabled, mapped sports channels that Luma recognises and that have no copy protection. **On now** needs a current programme. When you select a channel, Luma checks that its number and name match in Dispatcharr and that the stream address is supported. If it appears but won't play, see [chapter 18](#18-troubleshooting-and-faq).

Sports is only available in the main profile.

## 14. Shared folders and the NVIDIA Shield

Both of these are optional.

### Play films from a shared folder

Luma can open films straight from a folder that a computer or network drive shares over SMB, the usual way to share files at home. Plex isn't involved, so there are no posters or summaries. Luma lists `.mkv`, `.mp4`, `.m4v` and `.mov` files, and leaves out other file types.

1. Share the folder on your computer or network drive, and note its address, the share name, and a user name and password that can read it.
2. In Luma, open **Settings** and select **Network files and video links**. You can also get there from the first screen with **Open network files**, without linking Plex.
3. Fill in **Server name or local IP**, **Share**, **User name** and **Password**. Add a **Folder** if your films are inside one.
4. **Remember on this Apple TV** starts switched on, so you won't have to type this again. Turn it off if you'd rather, then select **Connect**.
5. Choose a film. Its details open first. Select **Play**, or **Resume** if you've already started it. In a long list, use **Filter this folder**.

![A shared folder in Luma, with a film highlighted](images/25-shared-folder.jpg)

If the folder won't open, check the share name and password. Then check that Luma has [Local Network access](#9-first-launch-and-linking-plex).

### Send a movie to an NVIDIA Shield

**Why bother?** Some discs and files carry their sound as *Dolby TrueHD Atmos* or *DTS:X*. Many receivers can decode these. The Apple TV can play Atmos from other sources, such as streaming apps, but it can't pass these two formats through untouched. An NVIDIA Shield can.

With this set up, you press Play in Luma as usual. Luma switches your receiver to the Shield and asks Plex on the Shield to play the title. **The Shield plays everything, picture and sound, through its own HDMI cable.** Luma hasn't added anything to the Apple TV's own sound output. It has moved the job to a box that can do it.

**What you need**

| | |
|---|---|
| Receiver | A compatible Denon AV receiver with network control on port 8080, and **Zone 2** turned off |
| Cables | The Apple TV and the Shield each plugged into their own HDMI input on the receiver. Use two of these inputs, because Luma can only choose from this list: **CBL/SAT**, **DVD**, **Blu-ray**, **Game**, **Media Player**, **AUX1** or **AUX2** |
| Shield | Plex installed, signed in to the **same profile** you use in Luma, and already able to play your files directly with HDMI passthrough |
| Network | All of them on the same trusted home network as Plex, with addresses that don't change |
| Account | The main Plex account that owns the server |

Get the Shield working by itself first. If Plex on the Shield can't play a TrueHD movie through your receiver, Luma can't fix that.

**Set up the room**

Check the cables first. If a box is plugged into an input that isn't in the list above, such as TV Audio or CD, move its cable now.

1. On the Shield, open Plex on the right profile, stop anything that's playing, and leave Plex open. If Plex has **Settings → Advanced → Allow Remote Control**, turn it on.
2. Switch the receiver back to the Apple TV. In Luma, open **Settings → Set up Luma → Shield & receiver**.
3. Type the two addresses. You'll find them in the network settings of the receiver and the Shield.
4. Select each input line until it shows the right input. Use the receiver's original names, even if you've renamed them. Luma shows **Cable / Satellite** for the CBL/SAT input.
5. Choose **Check devices**. This only reads their status. It doesn't change inputs or play anything.

![1 and 2 are the addresses. 3 and 4 are the inputs. 5 checks the devices](images/31-shield-devices.jpg)

6. Select **Plex profile** until it shows the profile that's open on the Shield.
7. Select **Playback** to choose how it behaves:
   - **Ask** lets you choose each time. Start with this one.
   - **Automatic** sends eligible titles to the Shield by itself.
   - **Off** keeps everything on the Apple TV.
8. If you want Luma to wake the Shield for you, [pair it now](#let-luma-wake-the-shield-optional), before you save. Otherwise choose **Save room** and leave Plex open on the Shield.

![1 is the Plex profile. 2 is Ask, Automatic or Off. 3 is optional. 4 saves the room](images/32-shield-playback.jpg)

You can change the mode later in **Settings → Second player**. **Shield & receiver → Forget room** removes the setup.

**Play something**

Pick an eligible movie or episode and press Play. In Ask mode, choose **Play on second player**. Luma shows "Checking your second player…", and **Back** cancels at this point. If you've paired for wake, you may see "Opening Plex on the Shield…" next. Then come "Switching to the second player…" and "Requesting the title on the second player…". Once the first message changes, Back only stops Luma from switching the receiver back for you later.

Use the **Shield's remote** while it plays.

![Ask mode. 1 sends this movie to the Shield](images/34-ask-each-time.jpg)

When you stop the movie, Luma tries to switch the receiver back to the Apple TV. If you changed the input yourself, or the connection dropped, choose the Apple TV input with your receiver's remote.

To choose for one title only, open **Playback Options** and set **Play on**. Choose **Apply** to save it, then press **Play**. Apply doesn't start the title by itself. **Play on** is only there when the second player is set to Ask or Automatic, and it offers **NVIDIA Shield** only when the title is eligible.

![1 is where this title plays. 2 saves the choice](images/35-play-on.jpg)

**Which titles are eligible?** Movies and episodes with one version of the file, and a TrueHD, TrueHD Atmos, DTS-HD Master Audio or DTS:X soundtrack. The audio and subtitles you choose in Luma must also be the ones selected in Plex for that title. If they differ, it stays on the Apple TV. Plex on the Shield must also be able to play the file directly, without converting it. Everything else stays on the Apple TV. So do episodes that start by themselves from the Apple TV's queue.

**"Confirm soundtrack"** appears when no track in the file is marked as the original, so Luma can't be sure. It only asks if all the audio tracks have the same known language and the selected one could go to the Shield. Choose **Play on this Apple TV**, or **Second player** with the name of the track beside it. If a language label is missing or unknown, Luma doesn't ask. The title then plays on the Apple TV, unless you chose the soundtrack yourself or it is the only one and is marked as the original.

### Let Luma wake the Shield (optional)

Without this, you leave Plex open on the Shield. Once paired, Luma can wake the Shield and open Plex. Do this while your Mac can still reach the Apple TV through Xcode.

1. On the Playback page, choose **Pair for wake**. If you've already saved and left, open **Shield & receiver** and choose **Check devices** to get back there. Leave the pairing page open. It shows the two details you'll need.

![1 is the command and details for your Mac. 2 brings the pairing into Luma](images/33-shield-wake.jpg)

2. On the Mac, right-click your Luma folder in Finder and choose **Services → New Terminal at Folder**. Type this and press Return:

   ```bash
   python3 Scripts/pair_shield.py
   ```

3. Type the Shield's address, your Apple TV's name as Xcode shows it, and the App ID from the TV. Press Return after each one.
4. Switch the receiver to the Shield when asked. **When you see the Shield, press Return on the Mac.** The Shield then shows a code. Type the six characters into Terminal and press Return. Nothing appears as you type, which is normal. Don't share the code.
5. Switch back to the Apple TV, with Luma open, and press Return on the Mac again. In Luma, choose **Import pairing** within 15 minutes, then **Save room**.

For this to work without you, Plex on the Shield must open straight to your profile, with no profile picker. Only set that up if everyone who uses the Shield should have access to that profile.

**If it doesn't work**

| What you see | What to do |
|---|---|
| "Use two different private IPv4 addresses and two different inputs." | Check both addresses, and that the two input lines are different |
| "Check Denon network control, Zone 2 and the Apple TV input." | Turn on network control, turn off Zone 2 and select the Apple TV input |
| "Check the Shield address and Plex remote control…" | Stop playback on the Shield, leave Plex open on your profile and check the address |
| "Cannot list profiles. Use your Plex server owner account." | Sign in to Luma with the account that owns the server |
| "Couldn't verify the pairing…" | Keep both devices awake and run the pairing helper again |
| "Second player unavailable" | Choose **Play on this Apple TV**, then check that the Shield is awake with Plex open |
| "Plex didn't confirm the selected track and position…" | Look at what the Shield is doing before you try again |
| Terminal waits and the Shield shows no code | Press Return on the Mac once you can see the Shield |
| A title never offers the Shield | Check that Second player is on Ask or Automatic, and that the audio and subtitles in Luma match the ones selected in Plex |
| The Shield goes to sleep when the receiver changes input | Check the Shield's HDMI-CEC power settings |
| The wrong profile starts playing | Stop it on the Shield and switch profile there |
| The receiver doesn't show Atmos or DTS:X | Play the same file from Plex on the Shield. If it's the same, check the Shield's sound settings |

## 15. Trakt (optional)

[Trakt](https://trakt.tv/) keeps a record of what you've watched. If you link it, Luma can use that history to improve its suggestions. It only reads. It doesn't post anything to Trakt. Everything else in Luma works without it.

![Set up Luma, with Trakt highlighted](images/18-trakt.jpg)

Luma from GitHub comes without a Trakt app ID, so there's no sign-in button yet. The Trakt page says "This build needs a registered Trakt app ID before you can sign in." and only offers **Done**. Add your own ID first.

### First, add your Client ID on the Mac

1. Sign in at [developer.trakt.tv/apps](https://developer.trakt.tv/apps) and create an app. If it asks for a redirect URI, enter `urn:ietf:wg:oauth:2.0:oob`.
2. Copy the **Client ID**. Leave the *client secret* where it is. It never goes into Luma.
3. In Xcode, select the blue **Luma** project, then **Luma** under Targets, then **Build Settings**. Choose **All**, not Basic. Search for `LUMA_TRAKT_CLIENT_ID`, double-click its value and paste your Client ID.
4. Select **Run** and wait for Luma to open on the TV. If you use the renewal helper, [approve this new copy](#after-you-press-run-again) too.

### Then, sign in on the TV

1. Select **Settings → Set up Luma → Trakt**.
2. Select **Sign in to Trakt**.
3. On your phone, go to the address shown on the TV, sign in to Trakt and type the code.

Don't share your changed project file. When an update changes the same file, you may have to paste the ID in again.

A Trakt app that's still in development only works for its owner and up to 16 people they invite.

**To unlink,** open **Settings → Recommendations → Trakt history** and choose **Disconnect on this Apple TV**. That clears Luma's copy. To withdraw access completely, remove Luma from the connected apps in your Trakt account too.

## 16. Siri Remote controls and shortcuts

![The Siri Remote, with each button's job in Luma](images/19-remote.jpg)

**While browsing**

| Do this | To |
|---|---|
| Press Play/Pause on a tile | Start or resume straight away |
| Press the centre button | Open details, or play the highlighted episode |
| Hold the centre button on a title or episode | Open options for that item |
| Move Left from the first column | Open the sidebar |
| Hold the centre button in the sidebar | Rearrange the sidebar |
| Move Right past the last poster in a row | Jump by letter, when titles are in A to Z order. The Recommended tab has no letters |
| Press Up from the tabs in Movies or TV Shows | Reach Sort & filter. On the Recommended tab, this button is **Pick settings** |
| Press Down on an episode | See options for that episode |
| Press Back | Close a menu or go back a step |
| Press the TV button | Leave Luma. It opens the TV app or the Home Screen, depending on the Apple TV's Settings |

**Manage a title.** Hold the centre button on a poster or episode. **Remove from Continue Watching** offers removal for your Plex account or hiding on this Apple TV. Restricted profiles can only hide locally. Restore hidden titles in Settings.

**Delete movie from disk** or **Delete episode from disk** is permanent for everyone. Check the file name and version. Select **Cancel** to leave it alone. Only confirm if you intend to delete the file from your server.

**While watching**

| Do this | To |
|---|---|
| Press Play/Pause | Pause or play |
| Click Right or Left | Skip forward 30 seconds or back 10 |
| Click the centre button (OK) on the timeline or with the controls hidden | Pause or resume. The timeline shows Playing, Paused or Buffering |
| Press Up on the timeline or choose Seek in the controls | Start scrubbing. Slide sideways or use Left and Right. Press OK or Play/Pause to play from there, or Back to cancel |
| Press Back on the timeline | Hide the timeline. Press Back with the controls hidden to leave playback |
| Press Down | Show audio, subtitles, more and next episode |
| Press Up when a skip button shows | Skip an intro or credits |

You can change the skip lengths, or turn on **Autoplay next episode**, in **Settings → Playback controls**. Autoplay starts off.

**Out of sync after buffering?** Press Down and select **More → Resync playback**. Luma reloads at the current position.

**Rearranging the sidebar.** Press the centre button to pick up a row, move it with Up or Down, then press again to drop it. Play/Pause hides or shows a row. Home always stays visible and Settings stays at the bottom. Press Back to save.

## 17. Renewing and updating Luma

**A free profile expires seven days after Apple issues it.** After that, Luma stops opening until it's renewed. A new Run doesn't always start a new week, so check the actual expiry after Run. Your Plex library and watch history are safe, because they live on your server.

### Let your Mac renew it (optional)

Luma comes with a small helper that can ask Apple for a new seven-day profile and reinstall the same app. It works for one Apple TV for each Mac login. Set it up once, after your first successful Run.

![The renewal helper's menu. 1 turns it on](images/28-renewal-helper.jpg)

1. Close Luma on the TV: press the TV button twice, highlight Luma and swipe up.
2. On the Mac, open your Luma folder in Finder and double-click **Renew Luma.command**. A Terminal window opens.
3. Type `1` and press Return. Pick your TV by its number. If it asks for the signed build, choose the one you just ran.
4. Check the TV, team, build and expiry date. Type `YES` to turn it on.
5. If macOS asks about background items, allow it if you want the checks to run.

You can now close Terminal and Xcode. To look at it later, open **Renew Luma.command** again. **2** shows the status, **3** checks now and **4** turns it off. Turning it off doesn't remove Luma from the TV.

> [!WARNING]
> **Renewal isn't guaranteed.** Apple has to issue the new profile. It can return the same expiry date, or ask you to sign in to Xcode again. The helper keeps trying, but Luma may stop opening in the meantime. If it does, use Run.

**When does the Mac need to be on?** The helper checks every hour, and when you log in. During the **final three days**, give the Mac some time awake and logged in, with internet access, Xcode signed in and the Apple TV reachable on the same network. It waits while Luma is open on the TV. The rest of the time the Mac can sleep, and you don't need it to watch anything unless it hosts your media.

The helper keeps a private copy of your signed app in `~/Library/Application Support/Luma Renewal`. Don't share that folder.

### Renew it yourself

Open the same project in Xcode, check the same team and Apple TV are selected, and select **Run**. Don't delete Luma from the TV first, because that also deletes its settings. Then check the new expiry date.

With a paid account, do this before your profile's expiry date.

### After you press Run again

If you use the renewal helper, it still holds the **old** copy and pauses. Approve the new one after **every** manual Run, whether you renewed, updated or added a Trakt ID, and whenever the helper itself changes:

1. Close Luma on the TV.
2. Open **Renew Luma.command**.
3. Choose **1** (Enable or update), check the details and type `YES`.

### Get a new version

1. Read what changed on the project's GitHub page.
2. In Xcode, choose **Integrate → Pull**. You don't need to clone again. Run without Pull only rebuilds the version you already have.
3. Select **Run**, then go through the [first-play checklist](#first-play-checklist).
4. If you use the renewal helper, [approve the new copy](#after-you-press-run-again).

## 18. Troubleshooting and FAQ

**Building and installing**

| What you see | What to do |
|---|---|
| Xcode can’t clone Luma | Check the HTTPS address in [chapter 5](#5-copying-luma-from-github). Use an empty folder for the first clone |
| "tvOS is not installed", or your TV can't be chosen | Finish the tvOS download in [chapter 4](#4-getting-xcode-ready). If your TV runs a newer tvOS, update Xcode |
| The Apple TV isn't listed on the Mac | Use the same network for both, and keep Remote App and Devices open on the TV |
| "Signing requires a development team" | Choose your name under Team. See [chapter 7](#7-choosing-your-team-for-signing) |
| A download fails during Run | Check your internet connection and select Run again. If it says a file couldn't be verified, stop and tell the project which one |
| Luma worked last week and now won't open | A free profile expires seven days after Apple issues it. See [chapter 17](#17-renewing-and-updating-luma) |
| You pressed Run but the expiry date is the same | Apple returned the same profile. Try Run again closer to the date, and keep your Apple Account signed in to Xcode |
| The renewal helper has paused | You installed a new copy with Run. [Approve it](#after-you-press-run-again) |
| The renewal status shows an old check | Look in **System Settings → General → Login Items & Extensions** and allow the background activity, then choose **1** in the helper again |

**Signing in**

| What you see | What to do |
|---|---|
| "Plex needs a new sign-in. Link this Apple TV again." | The code ran out, or your sign-in ended. Link Plex again for a new code |
| "No local Plex server was found for this account." | Check that Luma has [Local Network access](#9-first-launch-and-linking-plex). Then put the Apple TV and the server on the same home network. Remote servers don't work |
| Your server isn't listed | Check that Luma has Local Network access, as above. Then check that the server is on, and signed in to the same Plex account |
| "Trust this local network?" | Read [chapter 10](#10-choosing-your-plex-server) before you continue |

**Watching**

| What you see | What to do |
|---|---|
| The wrong language plays | Press Down, select Audio and choose a track. The file's language labels may be wrong |
| Trakt only shows "Done" | Your copy has no Client ID yet. See [chapter 15](#15-trakt-optional) |
| No subtitles | Check that the file has them in your main language, then look at [chapter 12](#12-languages-and-subtitles) |
| Sound and picture don't line up | Press Down, then **More → Sync**. Adjust the audio and select Apply |
| No pictures while scrubbing | Your server hasn't made video previews for that file. You may see a chapter picture instead, and scrubbing still works |
| A search result has no service to open | Search finds titles across Plex Discover. Where to watch only lists the services you ticked |
| A streaming title shows a QR code | The TV couldn't open that app. Install it, or scan the code with your phone |

**Sport and live TV**

| What you see | What to do |
|---|---|
| "No compatible tuner found…" | Check the list in [chapter 13](#13-sports-apps-and-plex-live-tv), above all the tuner's address, its model name and the XMLTV guide |
| Channels work in Plex but not in Luma | The Apple TV must reach Dispatcharr directly. Try the `/lineup.json` test in [chapter 13](#connect-plex-live-tv), and check that each channel's name and number match in Plex and Dispatcharr |
| The guide won't load | Select **Refresh guide**, then check the guide in Plex |
| A channel you know works isn't listed | Its name may not match a sports network that Luma recognises |
| "Couldn't open…" a sports app | Install the app and sign in to it, or scan the code with your phone |

### Common questions

**Does my Mac need to stay on?** Not to watch, unless it's also your Plex server, your tuner or where your files live. The renewal helper needs it on for some of the last three days before the profile expires.

**Can Luma change my Plex library?** Yes. Playback updates your progress. Mark watched, Fix Match and Change Poster save changes to Plex. Where Plex allows it, you can permanently delete a file for everyone. **Remove from Continue Watching** leaves the file on disk.

**Does Luma send my streaming passwords anywhere?** It never asks for them. You sign in inside each service's own app.

**Can I share my signed copy with a friend?** Share the [project link](https://github.com/dazzopardi09/Luma) instead. Each person signs their own build for their own devices.

**Can I get Atmos through my receiver?** Not as untouched TrueHD Atmos from the Apple TV itself. With an NVIDIA Shield and a compatible Denon receiver, Luma can hand the movie to the Shield instead. See [chapter 14](#send-a-movie-to-an-nvidia-shield).

---

*Luma is an independent project, not affiliated with or endorsed by Apple, Plex, Dolby, NVIDIA, Denon, Dispatcharr, Trakt or any streaming service. All product names belong to their owners. The pictures in this guide are recreations and illustrations with fictional content, and the artwork was generated with AI for this project.*
