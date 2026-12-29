# Install Luma on Apple TV

[Watch the setup video (1 min 41 s)](docs/Luma-Setup.mp4) or [jump to the chapter list](docs/VIDEO.md). The illustrated screens follow the Mac and Plex steps below. Pause the video while Xcode downloads and builds.

**Already have a Mac with a coding assistant?** [Give it this prompt](AI-INSTALL.md) to do the build for you. These instructions work without Terminal or programming experience.

## Without a Mac

This version comes from GitHub. The Apple TV App Store cannot install a GitHub project. There is **no TestFlight beta available yet**. If you only have an Apple TV, wait for the owner to offer a TestFlight invite.

If you later receive an email invitation, install **TestFlight** from the App Store on Apple TV. Open the email on a phone or computer, choose **View in TestFlight**, then use the code under **Redeem** in TestFlight on the TV. Choose Luma and **Install**. A GitHub invitation only gives access to the project. [Apple's tvOS TestFlight instructions](https://testflight.apple.com/) explain both email and public links.

## Before you start

- Use a Mac that can run a full version of Xcode compatible with your Apple TV. The build was checked with Xcode 26.1.1 on Apple silicon. Use a newer compatible Xcode if your TV runs a newer tvOS.
- You need an Apple TV running tvOS 18 or later, its remote, an Apple Account and internet access. Put the Mac, TV and Plex server on the same home network. Avoid guest Wi-Fi.
- For Plex, have a working Plex server and your own Plex sign-in. You can also open a network folder without linking Plex.
- Allow time and disk space for Xcode and Apple's tvOS component. A free Apple Account lets you test on your own device. The free signing profile expires after **seven days**. See [Apple's membership comparison](https://developer.apple.com/support/compare-memberships/).

## 1. Get Xcode ready

1. On the Mac, install [Xcode from Apple](https://apps.apple.com/app/xcode/id497799835). Open it and finish the first-run prompts.
2. In **Xcode → Settings → Components**, install **tvOS** if it is missing. Some versions call this section **Platforms**. Finish any requested tvOS runtime download before proceeding.
3. In **Xcode → Settings → Apple Accounts**, add your own Apple Account. Sign in only in Apple's window.

## 2. Open the project from GitHub

1. Accept the repository invitation. Open [Luma on GitHub](https://github.com/dazzopardi09/Luma) using the invited account.
2. Choose **Code → HTTPS** and press the copy button next to the address.
3. In Xcode choose **Clone Git Repository** on the welcome screen, or **Integrate → Clone**. Paste the address. If prompted, authorise the GitHub account that received the invitation. A GitHub account is separate from an Apple Account.
4. Choose an empty location you can keep and click **Clone**. If the project doesn't open automatically, double-click **Luma.xcodeproj** in the new folder.

If Xcode won't sign in to GitHub, use [GitHub Desktop](https://desktop.github.com/) on the Mac. Sign in with the invited account, choose **File → Clone Repository**, select Luma, then open **Luma.xcodeproj** from the folder it creates.

**Check** — You should see a blue Luma project at the top of Xcode's left sidebar. Only build a copy you trust. When you press Run, Luma's build scripts download and check its media libraries automatically.

## 3. Pair the TV

1. On Apple TV, open **Settings → Remotes and Devices → Remote App and Devices**. Leave this screen open.
2. On the Mac, open **Window → Devices and Simulators** in Xcode. If your Xcode has **Device Hub**, use that instead, then **+ → Pair Nearby Device**.
3. Select your Apple TV. Choose **Pair** if prompted. Type the code shown on the TV directly into Xcode. Wait for the TV to appear as connected. If it's already paired, move on.

## 4. Install

1. In Xcode click the blue **Luma** project, choose **Luma** under **Targets**, then open **Signing & Capabilities**.
2. Leave **Automatically manage signing** on. Under **Team**, select your name. **Personal Team** is the free option. Luma generates the app's identifier from your team. Leave it as it is unless Xcode reports a conflict.
3. In the top toolbar choose **Luma** and your **Apple TV's name** as the destination. A simulator or “Any tvOS Device” won't install to your TV.
4. Click the **▶ Run** triangle. Allow Xcode to register your device if prompted. The first build downloads five libraries and compiles them. Give it several minutes.

**Check** — Luma should open on the TV with **Link Plex**. Seeing “Build Succeeded” on the Mac alone only confirms the build step.

## 5. Link your library

1. Choose **Link Plex**. Visit [plex.tv/link](https://plex.tv/link) on your phone, check the account and enter the code from Luma. If it expires, select **New code**.
2. Allow local network access if asked. In **Confirm your Plex account**, select your server. Prefer a secure connection. If **Trust this local network?** appears, choose **Cancel** unless you understand and accept the warning about unencrypted traffic.
3. In **Set up Luma**, choose **Services and sound**. Choose **Plex only**, or tick the services you use and choose **Next**. If the setup panel didn't appear, open **Settings → Set up Luma** from the sidebar.
4. Choose **TV speakers**, **Soundbar** or **AV receiver**, then **Save and go Home**. This records your setup. Apple TV still handles audio output.
5. For extra sources choose **Save and set up sports** or **Save and set up Shield** instead. Both are optional. Reopen **Settings → Set up Luma** any time to add the other one. Use your main Plex account for these steps.

## 6. Try it with the remote

Open **Movies**, select a poster and choose **Play**. Press **Play/Pause** twice to pause and resume. Press **Back** to leave playback. This can update your Plex history. From the Apple TV Home Screen, reopen Luma and check that your library comes back. You can quit Xcode after installation. Keep the machine hosting Plex and your files awake.

## Renew or update

With a free Apple Account, reopen the same project, select the same Team and TV and press **Run** again when the profile expires. You do not need to clone the project again. Keep the app and bundle identifier in place. Removing the app can lose local settings. For new source versions, use **Integrate → Pull** first. If Xcode reports conflicting local changes, stop and preserve them before updating.

## If you get stuck

| What you see | What to try |
| --- | --- |
| GitHub shows 404 or asks for access | Check the owner invited your exact GitHub username and you accepted the invitation. |
| TV missing | Keep Remote App and Devices open. Check both devices are on the same network, then try pairing again. |
| “tvOS is not installed” or incompatible destination | Finish the tvOS download in Xcode Settings, update Xcode if necessary and select the named TV again. |
| “Signing requires a development team” | Choose your name in Step 4. If Apple says an identifier is already registered to someone else, add a unique suffix once, then keep it for renewals. |
| Download failed | Check access to GitHub and ffmpeg.org and press Run again. If verification fails, stop and report the library name. |
| No Plex server | Check your phone can reach your library at home. Check the selected Plex account and Luma's Local Network permission on Apple TV. Remote-only and relay connections aren't supported here. |
| App stops opening after a week | Repeat the renewal step above. This is separate from your Plex sign-in. |

## Sports and IPTV

1. Open **Set up Luma → Sports & IPTV**. Select only the apps you use. Stan Sport is separate from Stan. You can leave every box empty.
2. Choose **Save sports**. In **Sports**, try a selected app. Luma requests [Kayo’s schedule](https://kayosports.com.au/schedule), [Foxtel’s sport page](https://watch.foxtel.com.au/sport) or Stan Sport. Sign in inside the provider’s app. If the app cannot take the link, try **Open in App Store** where offered, or scan the phone link. App support, subscriptions and sports rights vary.
3. For a guide, open **Manage sports → Connect Plex IPTV**. Choose the DVR and address you recognise. Check the number of sports channels and select **Use this tuner → Save sports**. The check reads Plex listings without playing a channel.
4. Open **Plex Live TV** in Sports. Choose a channel to play it, or hold Select to save it. A live stream uses a tuner connection. **Manage sports → Disconnect Plex IPTV → Save sports** removes it from Luma.

This build reads an existing enabled Dispatcharr HDHomeRun tuner with an XMLTV guide in Plex. Plex must advertise a local IPv4 HTTP address with an explicit port and the /hdhr path. The tuner may run on a different home machine. Only mapped, non-DRM channels whose names match recognised sports networks appear. Check Plex Live TV first if the list is empty. Luma does not ingest raw playlists, store IPTV passwords or create a tuner. App shortcuts do not populate the guide.

## Shield and receiver

Skip this if you only watch on Apple TV. For automatic handoff, both players need their own HDMI inputs on a compatible Denon AVR with network control on port 8080. Keep the devices on the same trusted LAN as Plex and use stable local IP addresses.

1. On the Shield, open Plex on the same profile as Luma. Enable remote control if Plex offers that setting. For unattended wake, Plex must resume that profile without a picker. Only enable automatic sign-in if everyone using the Shield should have that access.
2. Check that Plex on the Shield can already Direct Play your file with HDMI passthrough. Stop playback. Leave Plex open and return to the Apple TV input. If the Shield sleeps when you change inputs, check its HDMI-CEC power settings. Leave Zone 2 off for handoff.
3. Choose **Set up Luma → Shield & receiver**. Enter the Denon and Shield addresses from their network settings. Press Select on each input row to cycle through the inputs. Use the original names, even if you renamed them on the receiver. Choose **Check devices**. It reads status without playing anything or switching inputs.
4. Confirm the Plex profile. Select the playback row to cycle **Ask**, **Automatic** and **Off**. Start with Ask. For automatic wake, follow the pairing step below before saving. Otherwise leave Plex open and idle on the Shield.
5. Choose **Save room**. Play an eligible title from Luma and check the receiver’s input information. To change modes later use **Settings → Second player**. To remove the saved mapping and local wake key choose **Shield & receiver → Forget room**.

Only single-version movies and episodes with a compatible selected lossless track, matching subtitles and a clear language choice qualify. Choose the movie or episode directly in Luma. Autoplay inside an Apple TV playback queue stays on Apple TV. An ambiguous track may require confirmation. An unavailable or busy player can prevent handoff. **Playback Options → Play on** can override the destination for one title. The Shield runs Plex for both video and sound. Luma switches inputs before starting playback and can only verify the active Plex profile after playback starts. If the wrong profile appears, stop on the Shield and switch profiles there. Use its remote during playback. Luma checks Plex Direct Play and attempts to return the receiver after stopping. If a manual input change, profile mismatch or interruption ends monitoring, select the Apple TV input yourself.

### Optional wake and launch

Pair once while Xcode can still reach the Apple TV. Skip this if you prefer to open Plex on the Shield yourself.

1. On the Playback step select **Pair for wake**. Note the Shield address and Luma App ID on screen. Leave this page open.
2. On the Mac, in Finder, right-click the cloned Luma folder and choose **New Terminal at Folder** under Services. Run this command from that folder.

       python3 Scripts/pair_shield.py

3. Type the Shield address, Apple TV name from Xcode and the displayed App ID. When prompted, switch to the Shield input. Enter the six characters shown on the Shield into Terminal. Keep the code private.
4. Return to the Apple TV input and follow the Terminal prompt. In Luma choose **Import pairing** within 15 minutes, then **Save room**. If the screen closed, repeat Check devices and open Pair for wake. The Mac can now sleep unless it hosts your media.
5. With both devices idle, try an eligible film from Luma. Check whether Plex opened on the right profile, the receiver switched and the film resumed correctly. Note the actual input format displayed on the receiver. Direct Play alone cannot prove what came over HDMI.

The helper uses the Mac’s Python 3, OpenSSL and Xcode. It creates a new remote identity in a temporary local folder, passes it to Luma over the paired developer connection and removes the local files on exit. Luma reads and removes the transfer file on import, checks the Shield certificate and saves the wake key in the device-only Keychain when you save the room. No helper keeps running. If pairing fails, leave Plex open or retry pairing with both devices awake.

## Optional features

For combined results choose **Streaming → Search Plex and streaming** or **Search → Include streaming via Plex Discover**. Streaming uses Australian Plex Discover listings and links for the services you choose. Install and sign in to the provider apps separately. Search can include Discover titles outside your subscriptions. Listings are not a complete copy of your personal accounts. The destination app decides how Back returns to Luma.

Trakt is optional and requires a registered public client ID supplied by the builder. This project includes no owner's login, private app registration, receiver pairing, watch history, companion server or signing renewal service. A decoder or a silent audio format check does not enable HDMI bitstream passthrough.

See [Apple's Xcode cloning instructions](https://developer.apple.com/documentation/xcode/configuring-your-xcode-project-to-use-source-control) and [Apple's device pairing guide](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub).
