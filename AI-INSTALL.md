# Have an AI assistant install Luma

Use a **Mac** and a coding assistant that can work with local files and run commands, such as Codex or Claude Code. A chat window on a phone alone can't install a tvOS app.

Turn on your Apple TV and connect it to the same home network as the Mac. Keep the remote nearby. Open the assistant on your Mac, copy the whole block below and paste it as one message.

```text
Help me install Luma on my own Apple TV from the public repository
https://github.com/dazzopardi09/Luma. Use plain language. Do the work you can
on this Mac and stop at each step where I need to approve something myself.

1. Check for a compatible Mac, full Xcode, its tvOS component, network access
   and free disk space. Respect my storage preferences. Show me where the
   project will go. If Xcode or a component is missing, guide me through
   installing it from Apple. Don't buy anything or join a paid programme.
2. Reuse an existing checkout only if it is the right project. Otherwise
   clone https://github.com/dazzopardi09/Luma.git into a new folder over
   HTTPS. Don't replace existing files or change Git credentials.
   Read README.md and INSTALL.md in that checkout before continuing.
3. Check the source and build scripts before running them. The project uses
   fetch.py and Scripts/deps.sh to verify and build five dependencies.
   Run bash build.sh tv for an unsigned preflight. Diagnose failures and show
   me a concise fix. Stop if a checksum fails. Do not weaken verification,
   change security settings or install a service without my approval.
4. Open Luma.xcodeproj in Xcode. Help me select my own Apple Account and Team
   in Signing & Capabilities with automatic signing. Explain the seven-day
   limit if I use Personal Team. Keep the team-based bundle identifier stable.
   I will sign in directly in Xcode and approve any prompts.
5. Walk me through pairing in Settings > Remotes and Devices > Remote App and
   Devices on Apple TV, and the device window in Xcode. I will enter the code
   in Xcode. Confirm the TV name with me. Wait if it is in use. Ask before
   registering the app, signing or installing. Use the Luma scheme and that
   physical TV, then Run. If you cannot use the GUI, tell me each click.
   Never remove or overwrite another person's app.
6. Confirm Luma actually opened on the TV. An unsigned build alone is not
   an install. Guide me through Link Plex, plex.tv/link on my phone, selecting
   my local server, Services and sound, Plex only or my services, choosing my
   speakers, and Save and go Home. Let me enter all codes and passwords in
   the official app or site. Never ask me to paste them or tokens into chat.
7. Offer Sports & IPTV and Shield & receiver from Set up Luma. Select only
   subscriptions I confirm. Use the existing Plex DVR, with no server edits.
   Guide me through Check devices with Plex idle and the Denon on Apple TV.
   Start with Ask. If I want wake, show me how to run the one-time helper
   in INSTALL.md myself. Keep the Shield code and pairing material private.
   Ask before starting a stream, waking a device or changing any input.
8. Ask me to select a test title. Check playback, pause, resume and Back with
   me. Warn me this can update Plex viewing history. Don't edit my library.
   Confirm I can reopen Luma from the TV Home Screen. Explain how to renew
   from the same project.
9. For a free Personal Team, offer automatic renewal as described in INSTALL.md.
   Ask before enabling the per-user login job and saving a private signed copy
   in Application Support. Respect my disk preferences. If I agree, help me
   open Renew Luma.command. Explain option 1 for renewal alone and option 5
   for renewal plus TV updates. With option 5 my Mac checks GitHub every minute
   and builds official app sources when I request an update on the TV. Ask me
   which I want. I will confirm the TV and type YES. Ask before removing an
   existing schedule. Show me Settings → Profile & AI → Software updates.
   Check Status. A scheduled check alone does not prove a later expiry.
   Show me how to turn it off. If I decline, explain manual renewal.
   Tell me what passed and what still needs my input.
   Close temporary windows and processes you opened when they are no longer
   needed. Leave my existing sessions and unsaved work alone.

Keep the work local. Don't push anything, publish a build, change my server,
share logs or use somebody else's signing certificate. If this is not a Mac,
stop and explain the Mac requirement in INSTALL.md.
```

**What you'll do yourself** is sign in to Apple, enter the pairing code on the Mac, then approve Plex on your phone. Your assistant may need you to click **Run**. Keep a note of the project folder and Apple team you used. [The manual guide](INSTALL.md) works if the assistant gets stuck.
