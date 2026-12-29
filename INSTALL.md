# Install Luma on Apple TV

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

## Optional comparison with a Shield

Luma installs on the Apple TV. A Shield is optional. To compare audio, play the same Plex title, version and audio track in Luma on Apple TV and in Plex on the Shield. Check the receiver’s input information on each device. Keep the listening level comfortable. A comparison can update watch progress. This project does not include a pre-paired receiver or automatic Shield setup.

## Optional features

Streaming opens the relevant provider app. Install and sign in to that app separately. Availability depends on the title and region. For Sports, Stan Sport requires its add-on. In-app Plex Live TV requires a compatible enabled Dispatcharr HDHomeRun tuner with XMLTV on the Plex server's private IPv4 address and port 9191. No new tuner or IPTV service is installed.

Trakt is optional and requires a registered public client ID supplied by the builder. This project includes no owner's login, private app registration, receiver pairing, watch history, companion server or signing renewal service. A decoder or a silent audio format check does not enable HDMI bitstream passthrough.

See [Apple's Xcode cloning instructions](https://developer.apple.com/documentation/xcode/configuring-your-xcode-project-to-use-source-control) and [Apple's device pairing guide](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub).
