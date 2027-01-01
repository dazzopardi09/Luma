# Install Luma on Apple TV

[Watch the setup video (1 min 41 s)](docs/Luma-Setup.mp4) or [jump to the chapter list](docs/VIDEO.md). The illustrated screens follow the Mac and Plex steps below. Pause the video while Xcode downloads and builds.

**Already have a Mac with a coding assistant?** [Give it this prompt](AI-INSTALL.md) to do the build for you. These instructions work without Terminal or programming experience.

## Without a Mac

You need a Mac with Xcode to install this beta. There’s no App Store or TestFlight version. The Mac can sleep after installation unless it hosts your files or Plex. Optional automatic renewal needs the Mac periodically.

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

1. Open [Luma on GitHub](https://github.com/dazzopardi09/Luma). Choose **Code → HTTPS** and copy the address.
2. In Xcode choose **Clone Git Repository** on the welcome screen, or **Integrate → Clone**. Paste the address. You can also paste `https://github.com/dazzopardi09/Luma.git` directly.
3. Choose an empty location you can keep and click **Clone**. If the project doesn't open automatically, double-click **Luma.xcodeproj** in the new folder.

If cloning in Xcode fails, open [GitHub Desktop](https://desktop.github.com/), choose **File → Clone Repository → URL**, paste the same HTTPS address and click **Clone**. Open **Luma.xcodeproj** from the new folder.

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
3. In **Set up Luma**, choose **Services and sound**. Choose **Plex only**, or tick the services you use and choose **Next**. If the setup panel didn't appear, open **Settings → Set up Luma** under **Profile & AI** from the sidebar.
4. Choose **TV speakers**, **Soundbar** or **AV receiver**, then **Save and go Home**. This records your setup. Apple TV still handles audio output.
5. For extra sources choose **Save and set up sports** or **Save and set up Shield** instead. Both are optional. Reopen **Settings → Set up Luma** under **Profile & AI** any time to add the other one. Use your main Plex account for these steps.

## 6. Try it with the remote

Open **Movies**, select a poster and choose **Play**. Click the centre button (**OK**) to pause. Click it again to resume. **Play/Pause** works too. If the timeline is visible, press **Back** to hide it. With the controls hidden, press **Back** to leave playback. This can update your Plex history. Return to the Apple TV Home Screen, reopen Luma and check that your library comes back. You can quit Xcode after installation. Keep the machine hosting Plex and your files awake.

If playback stalls on resume, give Luma a moment to reconnect at your last confirmed position. If it asks you to reconnect, press **OK** once. To resynchronise manually, go to **Down → More → Resync playback**. If you were paused, press **OK** to play.

Hold the centre button on a Continue Watching poster to find **Remove from Continue Watching**. You can hide it locally or remove it for your Plex account. Restricted profiles can only hide it locally. This keeps the file and watched status intact.

**Delete movie from disk** and **Delete episode from disk** are separate actions. Confirming permanently removes the selected file for everyone on that Plex server. Choose **Cancel** if you only want to tidy Home.

## Software updates

**Already on build 85 or earlier?** Open your existing Luma project in Xcode. Save any local changes, choose **Integrate → Pull**, then **Run** with the same team, bundle identifier and Apple TV. Leave the old app installed. This brings the update button to your TV. If you just installed build 86 or later, skip this step.

**Set up your Mac once**

1. Quit Luma on Apple TV after checking it opens. In Finder, open the Luma folder you used in Xcode. Double-click **Renew Luma.command**.
2. If you previously enabled renewal alone, choose **4** and confirm to remove that schedule. Open the command again. This leaves the TV app installed.
3. Choose **5 · Enable renewal and TV updates**. Select the paired Apple TV and the signed **Luma.app** you just ran. Check the TV, team, build and expiry before typing **YES**. Allow background activity if macOS asks. One TV can be set up per Mac login.
4. Reopen the command and choose **2 · Status** to confirm TV updates are enabled. You can close Terminal and Xcode. Choose **4** to remove the helper and its saved copies later.

**When there’s an update**

Luma checks the public GitHub release file when you open the main library or return to the app with an unrestricted profile. A failed check won’t interrupt viewing. Choose **Later** to dismiss that build. For a manual check, open **Settings → Profile & AI → Software updates → Check now**. You can turn **Check on launch** off there too.

Choose **Update now** and leave that screen open with your Mac awake, logged in, online and on the same network. The helper normally connects within a minute. The first build can take several minutes. **Cancel** or **Back** stops the request before installation begins. Luma closes during installation. Reopen it from the Apple TV Home Screen and check the build in Settings. Normal viewing works without the helper.

**If it pauses**, check the Mac helper’s Status, your Xcode account, signing expiry and TV pairing. Try again with both devices online. If Luma asks for a new Mac setup, use the Xcode steps above, then disable and re-enable the helper. Changes to the build tools, source file list, project or dependencies may require that manual step.

**What you’re trusting** — Both devices contact the public Luma repository on GitHub. The TV sends no viewing history or account credentials. The optional Mac helper checks the release file every minute while logged in, even if you switch off launch checks on the TV. Only an active request in the paired app can start a build. The Mac compares the release and file hashes, downloads changed app sources into its own copy, and uses its saved tools to build and sign them. This installs code from the official project. Changes you make to your own checkout won’t be carried over. Use manual updates if you maintain a fork. Signing renewal still depends on Apple.

## Automatic renewal

Apple issues free Personal Team profiles for seven days. For this GitHub build you can let your Mac handle renewals. **Set this up once after your first successful Xcode Run.** This is optional and works for one Apple TV per Mac login.

1. Close Luma on the TV. Keep the TV reachable. On your Mac, open the cloned Luma folder in Finder and double-click **Renew Luma.command**. A Terminal window opens. Only run a copy you trust.
2. For renewal alone, type **1** and press Return. Pick your TV by number. If asked, select the signed build you just ran. For custom build folders, drag the signed **Luma.app** from Finder into Terminal when prompted. An unsigned preflight build cannot be used.
3. Check the TV, team, build and expiry. Type **YES** to save that selection and enable hourly checks. If macOS asks about background items, allow the job only if you want it. You can close Terminal and Xcode after setup.
4. To see the last check, expiry and last confirmed renewal, reopen **Renew Luma.command** and choose **2 · Status**. **3 · Check now** runs the same checks and can renew if due. **4 · Disable** removes the schedule, saved app copy and helper. It leaves Luma on the TV.

**When the Mac needs to be on** — During the final three days, give it time awake and logged in with internet access, Xcode signed in and the paired TV reachable on the same network. The check runs at login and hourly while available. It waits while Luma is running. If tvOS keeps Luma suspended, double-press the TV button, highlight Luma and swipe up to close it. No Mac is required for normal playback unless it hosts your media.

Apple can return the same expiry or ask you to sign in again. The helper waits for a later profile and retries. If it cannot reach the TV, it can try again after expiry. The app may stop opening in the meantime. If **Status** shows a stale check, confirm the Mac allows background activity in **System Settings → General → Login Items & Extensions**, then enable again. For account errors, sign back in to Xcode and try **Run**.

<details>
<summary>What this saves and checks</summary>

A per-user schedule in `~/Library/LaunchAgents` runs a copy of the Python helper in `~/Library/Application Support/Luma Renewal`. That private folder also contains the signed build, profile, selected TV information and status. It uses the signing key in your login Keychain. Never share this folder. There is no admin install, password field or cloud renewal service.

For renewal, the helper asks Xcode for an updated profile using a temporary project with your existing app ID. It signs a copy of the saved app. It checks the installed version, location and running processes again before an in-place install, then checks the receipt and installed location. It issues no launch, wake, playback or uninstall commands. Checking and installing are separate operations, so avoid opening Luma during a manual check. Renewal alone never downloads a new version of Luma.

</details>

## Renew or update

For manual renewal or recovery, open the same project, select the same Team and TV and press **Run**. Keep the app and bundle identifier in place to preserve local settings. There is no need to clone again.

For new releases, review the changes, use **Integrate → Pull** and press **Run**. Preserve conflicting local edits before updating. After a manual reinstall, approve the new copy again with **1** for renewal alone or **5** for TV updates and renewal. Disable the previous schedule first if changing modes. The old schedule will pause if the installed version or location changes.

## If you get stuck

| What you see | What to try |
| --- | --- |
| TV missing | Keep Remote App and Devices open. Check both devices are on the same network, then try pairing again. |
| “tvOS is not installed” or incompatible destination | Finish the tvOS download in Xcode Settings, update Xcode if necessary and select the named TV again. |
| “Signing requires a development team” | Choose your name in Step 4. If Apple says an identifier is already registered to someone else, add a unique suffix once, then keep it for renewals. |
| Download failed | Check access to GitHub and ffmpeg.org and press Run again. If verification fails, stop and report the library name. |
| No Plex server | Check your phone can reach your library at home. Check the selected Plex account and Luma's Local Network permission on Apple TV. Remote-only and relay connections aren't supported here. |
| App stops opening after a week | Check renewal status on the Mac. Use **Run** if needed. Your Plex sign-in is separate. |

## Sports and IPTV

1. Open **Set up Luma → Sports & IPTV**. Select only the apps you use. Stan Sport is separate from Stan. You can leave every box empty.
2. Choose **Save sports**. In **Sports**, try a selected app. Luma requests [Kayo’s schedule](https://kayosports.com.au/schedule), [Foxtel’s sport page](https://watch.foxtel.com.au/sport) or Stan Sport. Sign in inside the provider’s app. If the app cannot take the link, try **Open in App Store** where offered, or scan the phone link. App support, subscriptions and sports rights vary.
3. For a guide, open **Manage sports → Connect Plex IPTV**. Choose the DVR and address you recognise. Check the number of sports channels and select **Use this tuner → Save sports**. The check reads Plex listings without playing a channel.
4. Open **Plex Live TV** in Sports. Choose a channel to play it, or hold Select to save it. A live stream uses a tuner connection. **Manage sports → Disconnect Plex IPTV → Save sports** removes it from Luma.

This build reads an existing enabled Dispatcharr HDHomeRun tuner with an XMLTV guide in Plex. Plex must advertise a local IPv4 HTTP address with an explicit port and the /hdhr path. The tuner may run on a different home machine. Only mapped, non-DRM channels whose names match recognised sports networks appear. Check Plex Live TV first if the list is empty. Luma does not ingest raw playlists, store IPTV passwords or create a tuner. App shortcuts do not populate the guide.

### Record a sports broadcast

Recording requires a [Plex Pass and configured DVR](https://support.plex.tv/articles/225877347-live-tv-dvr/), a compatible guide, permission to record and a writable Movies or TV Shows library. Use a channel you have the right to record. Leave the Plex server and tuner running with a free connection and sufficient disk space. The Mac and Apple TV can sleep if they are not hosting the server or tuner.

**Keep recordings separate (optional).** In Plex Web, add a Movies library named **Recordings** and a TV Shows library named **Recordings TV**. Give each its own writable folder outside your existing film and series folders. Plex decides which library type a programme needs. For example, it may treat a match as a movie. Luma combines these two libraries under **Sports → Recordings**. These libraries get their own tabs under Movies and TV Shows. The All tab leaves them out when there are regular libraries of that type. Earlier recordings stay where you saved them.

1. Open **Sports → Plex Live TV** and highlight a channel. Press **Right**, then **Select** on **Record & schedule**. Selecting the channel directly still plays it.
2. Choose **Now**, **Next** or **Browse seven-day guide**. You can schedule only listed broadcasts for which Plex offers a single recording. Already aired footage cannot be recovered.
3. Check **Save to** and **Extra time**. Plex chooses the library type from the guide entry, including Movies for some matches. Luma prefers a matching Recordings library and remembers the last confirmed destination separately for movies and episodes. Select another compatible library or folder if needed. Extra time can add 15, 30 or 60 minutes.
4. Choose **Schedule once** or **Record from now**. Check **Scheduled sport** for the server’s status. If confirmation is missing, check Plex before retrying. Use Plex to manage or cancel a recording.
5. Once Plex finishes processing, open **Sports → Recordings**. From a channel, press **Right**, then **Down** and **Select**. Choose a title to see its playback options. If you saved to a different library, open that library in Luma or Plex instead. **Recently added in** under **Record & schedule** is a shortcut to recent additions in that other library.

A confirmed schedule means Plex accepted the request. A changed guide, tuner conflict, disk space or source failure can affect it. The Stan, Kayo and Foxtel app shortcuts launch their own apps and cannot be recorded here.

## Shield and receiver

This is optional. Choose a film or episode on Apple TV and let Plex on the NVIDIA Shield play **both picture and sound** through its own HDMI connection. Luma switches the receiver input. This leaves Apple TV’s own audio output unchanged.

Start with the Shield awake. Once that works, you can [pair it for automatic wake and launch](#optional-wake-and-launch).

### 1. Connect both players

1. Connect the Apple TV and Shield to **separate HDMI inputs** on a compatible networked Denon receiver. Connect the receiver’s HDMI output to the TV. Note the original input labels for each player, even if you renamed them. See [NVIDIA’s receiver setup](https://www.nvidia.com/en-us/shield/support/shield-tv/).
2. Put both players, the receiver and Plex Media Server on the same trusted home network. Note the Denon address under **Setup → Network → Information** and the Shield address under **Settings → Device Preferences → About → Status**. Use the local IPv4 addresses. Reserving them in your router keeps them from changing.
3. Luma needs Denon network control on port 8080. Keep the receiver on and Zone 2 off. On the [AVR-X3500H](https://manuals.denon.com/AVRX3500H/EU/en/HJWMSYmehwmguq.php), **Setup → Network → Network Control → Always On** also keeps the network available in standby and uses more standby power. Menu names vary by model.

### 2. Prepare the Shield and Plex

[Watch the Shield and Plex settings walkthrough (53 s)](docs/media/clips/Luma-Shield-preparation.mp4) · [English captions](docs/media/clips/Luma-Shield-preparation.srt)

**On the Shield**

1. Switch to the Shield input. Open **Settings → Device Preferences → Display & Sound → Power control**. There can be two **Sleep SHIELD** switches. If the Shield sleeps when you change inputs, turn off the one marked **When TV input changes from SHIELD**. Leave **When TV powers off** as you prefer. [NVIDIA’s power setting](https://nvidia.custhelp.com/app/answers/detail/a_id/4891/kw/display%20manager)
2. Go back to **Display & Sound → Advanced sound settings**. Under **Surround Sound**, open **Select formats** (called **Available formats** on some versions). Start with **Auto** so the Shield uses the formats your receiver reports.

**In the Plex app on the Shield**

1. Update Plex on the Shield through Google Play. Open Plex and check the **account, server and active profile** match Luma. If the account is wrong, sign out of Plex on the Shield only. Choose **Sign In** and check the account on your phone at [plex.tv/link](https://plex.tv/link) before entering the TV code. Pick the correct profile. You don’t need to create or delete a profile.
2. Open the left sidebar, select your profile picture at the top and choose **Settings**. In **Video & Audio**, set **Local Quality** to **Maximum**, turn **Allow Direct Play** on and leave **Force Direct Play** off for the first test.
3. Scroll to the bottom of **Video & Audio**, past the music settings. Open **Passthrough** and choose **HDMI**. On versions with a different layout, look under **Advanced** instead.
4. Return to **Settings → Advanced**. Turn on **Allow Remote Control** if shown. Luma uses [Plex Companion](https://support.plex.tv/articles/201812803-plex-companion-remote-control-issues/) to start playback.
5. If Plex opens straight to the right library, skip this step. If it stops at **Who’s watching?**, select the right profile first. **Settings → My Account → Automatically Sign In** skips the picker and **bypasses that profile’s PIN**. Some versions call it **Experience → Sign in automatically**. Only enable it if everyone using this Shield should have that access. Otherwise open Plex and select your profile manually. [Plex’s Android TV settings](https://support.plex.tv/articles/settings-android-tv/)
6. Play a known compatible title in Plex on the Shield. Select its TrueHD or DTS-HD soundtrack. Check for **Direct Play** on the Plex dashboard and check the receiver’s **input signal** for the actual audio format. Direct Play alone cannot verify HDMI audio. Stop playback, leave Plex open on that profile and switch back to the Apple TV input.

### 3. Set up Luma on Apple TV

[Connect the Shield and receiver (19 s)](docs/media/clips/Luma-06-Shield-setup.mp4) · [Choose Ask or Automatic (19 s)](docs/media/clips/Luma-07-Automatic-handoff.mp4)

1. Use the Plex server owner’s account in Luma. Open **Settings**. Under **Profile & AI**, choose **Set up Luma → Shield & receiver**.
2. Enter the **Denon IP address** and **Shield IP address**. Press Select on **Apple TV input** and **Shield input** to cycle through the original receiver labels. Match each to its HDMI cable.
3. Choose **Check devices**. This reads status without playing anything or switching inputs. When **Playback** appears, select **Plex profile** until it matches the one open on the Shield.
4. Select **Playback** to cycle through **Ask**, **Automatic** and **Off**. Start with **Ask** so you can choose the player for your first test. **Automatic** hands eligible titles over without the usual player prompt. **Off** keeps playback on Apple TV.
5. Choose **Save room**. Leave Plex open on the Shield for this first test. Pairing for wake is a separate, optional step.

### 4. Test a handoff

1. In Luma, choose the same film or episode directly and press Play. With **Ask**, choose **Play on second player**. If **Confirm soundtrack** appears, check the language and track before selecting **Second player**.
2. The receiver should switch to the Shield. Check the title, profile, picture, sound and receiver input signal. Use the Shield remote during playback. Stop the title to let Luma switch back. If monitoring ends early or you change inputs manually, select the Apple TV input yourself.
3. To change the default later, open **Settings → Playback → Second player**. For one title use **Playback Options → Play on**, then **Apply**.

### Optional wake and launch

[Watch the pairing steps (18 s)](docs/media/clips/Luma-08-Wake-the-Shield.mp4). The video shows a Shield that’s already paired. For a new pairing, follow the steps below.

This lets Luma wake the Shield and open Plex. It does not require Android debugging. Have your Mac and the Shield remote handy. Xcode must still be able to reach the Apple TV.

1. Reopen **Shield & receiver**, choose **Check devices**, then **Pair for wake · Optional** on the Playback screen. If you see **Wake paired · Replace**, you already have a pairing. Leave it in place unless you intend to replace it.
2. Leave **Wake the Shield** open. In Finder on the Mac, right-click your downloaded Luma project folder and choose **Services → New Terminal at Folder**. Run this command in that folder.

       python3 Scripts/pair_shield.py

3. In Terminal, enter the Shield address shown in Luma, the Apple TV name shown in Xcode and the **App ID** shown in Luma, in that order.
4. When prompted, switch to the Shield input. Press Return on the Mac once you can see the Shield. Type the six characters shown on the Shield into Terminal and press Return. The characters stay hidden as you type. Keep the code private.
5. Switch back to Luma on Apple TV. Press Return in Terminal to transfer the pairing. In Luma select **Import pairing** within 15 minutes, then **Save room** when you see **Pairing verified**. If the screen closed, repeat **Check devices** and reopen **Pair for wake**.
6. Try the same title again with the Shield in standby. Check that it wakes and Plex opens on the right profile. The Mac can sleep unless it hosts your media.

The helper uses Python 3, OpenSSL and Xcode. It removes its temporary files on exit. Luma checks the Shield certificate and saves the wake key in this Apple TV’s Keychain when you save the room. To remove just the key, choose **Remove wake pairing** after **Check devices**, then **Save room**. **Forget room** removes the input mapping and wake key. Plex stays signed in.

### If the Shield does not play the title

| What happens | What to check |
| --- | --- |
| Check devices stops at the receiver | Check the Denon address, network control, Zone 2 and the original Apple TV input. The receiver must be on that input. |
| Luma cannot find the Shield | Check its address, wake it and leave Plex open and idle on the right profile. Check the sleep and remote control settings above. A busy player can prevent handoff. |
| Plex opens on the wrong profile | Stop playback on the Shield. Luma can verify the active profile only after playback starts. Check the account and automatic sign-in on the Shield, then the saved Plex profile in Luma. |
| Playback stays on Apple TV | Check that **Second player** is enabled. Use a single-version film or episode with one selected, compatible TrueHD, TrueHD Atmos, DTS-HD MA or DTS:X track. Match the selected soundtrack and subtitles in Plex and Luma. An unclear language choice can prevent handoff. Autoplay from the Apple TV queue stays on Apple TV. |
| The receiver shows PCM | Try the same track directly in Plex on the Shield. Check HDMI passthrough, the receiver’s supported formats and whether Plex is converting the audio. |

## Ask Luma

Open **Search → Ask Luma** on the main profile. Enter a mood or a title you liked. You can dictate into the text field with a Siri Remote if dictation is enabled. Use Right on a suggestion to give feedback. Local recommendations work without connecting an AI service.

Under **Settings**, look for **AI providers** in the **Profile & AI** group. Connect either provider, both or neither. Choose **Primary** and optionally **Secondary**. A new setup starts with **Luma only**. Secondary is another choice you can make manually. A failure does not send the request to a different provider.

- **ChatGPT accounts → Continue with ChatGPT** needs an eligible plan. With Luma waiting on the TV, open **Connect ChatGPT.command** in your copy of the project on the paired Mac. Complete the browser approval within five minutes. If you have multiple paired Apple TVs, run the helper from Terminal in the project folder with the --device option followed by the TV name in quotes. Keep credit use off for included plan usage only. After linking, the Mac can sleep.
- **Claude** requires your own Anthropic developer API key for direct picks. API charges may apply. A Claude subscription alone does not cover those calls. Do not enter a password.

For an external pick, Luma sends the chosen provider a standard mood when available, up to six genres and up to eight candidate titles with their years and formats. Your original typed or dictated words stay out of that request. Anyone with access to that Luma profile can use the linked provider. Keep keys, sign-in files and approval codes private. Leave the provider set to **Luma only** for local picks.

## Optional features

For combined results choose **Streaming → Search & services → Search Plex and streaming** or **Search → Include streaming via Plex Discover**. Streaming uses Australian Plex Discover listings and links for the services you choose. You can select 9Now, 10 and Paramount+ alongside the other services. Luma can suggest some installed apps but cannot verify your subscriptions. Install and sign in to the provider apps separately. Search can include Discover titles outside your subscriptions. Listings are not a complete copy of your personal accounts. The destination app decides how Back returns to Luma.

Trakt is optional and requires a registered public client ID supplied by the builder. This project includes no owner's login, private app registration, receiver pairing, watch history, companion server or hosted signing service. A decoder or a silent audio format check does not enable HDMI bitstream passthrough.

See [Apple's Xcode cloning instructions](https://developer.apple.com/documentation/xcode/configuring-your-xcode-project-to-use-source-control) and [Apple's device pairing guide](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub).
