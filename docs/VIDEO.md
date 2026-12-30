# Install Luma on Apple TV

[Open the setup video](Luma-Setup.mp4) · [English captions](Luma-Setup.srt) · [Full written guide](../INSTALL.md)

This 1 minute 41 second walkthrough shows how to clone the public project and set up Plex. It uses illustrations based on build 67. For the latest screens and services, see the [build 71 guide](guide/INSTALL.md). It uses enlarged illustrations, a sample library and on-screen instructions. The pointer shows where to click on the Mac. Amber highlights on the Siri Remote show which button to press. You can follow it with the sound off.

If you see GitHub’s file page, click **Download raw file**, then open the MP4 in QuickTime Player. Use the chapter menu or drag the playhead to the times below. Pause as you go. The first build can take several minutes.

| Time | Follow along |
| --- | --- |
| 0:00 | Put the Mac, Apple TV and Plex server on the same home network. Install Xcode with tvOS support and add your own Apple Account. |
| 0:19 | Open [Luma on GitHub](https://github.com/dazzopardi09/Luma). Copy the HTTPS address from **Code**. In Xcode choose **Clone Git Repository**. Keep the folder for renewals. |
| 0:35 | On Apple TV, open **Settings → Remotes and Devices → Remote App and Devices**. Enter the TV pairing code in Xcode on your Mac. |
| 0:50 | Choose your team in **Signing & Capabilities**, select your actual TV and click **Run**. Wait for Luma to open. |
| 1:06 | Choose **Link Plex**. On your phone, enter the code from Luma at [plex.tv/link](https://plex.tv/link). The film uses **DEMO** as an example. Choose your own Plex server on the TV. |
| 1:20 | Pick streaming tabs or **Plex only**, then your speakers. Choose **Save and go Home**. Highlight a Plex title, press **Play/Pause** and use **Back** to return. |
| 1:35 | For [automatic renewal](../INSTALL.md#automatic-renewal), open **Renew Luma.command** on your Mac and choose **1**. Confirm your Apple TV and signed build. Keep the Mac logged in and awake periodically with Luma closed. [Manual Run](../INSTALL.md#renew-or-update) remains available. |

You sign in to streaming services in their own apps. For optional equipment, open **Settings → Set up Luma**. See [Sports and IPTV](../INSTALL.md#sports-and-iptv) or [Shield and receiver](../INSTALL.md#shield-and-receiver) for requirements and pairing. If your Xcode menus differ, check [pairing](../INSTALL.md#3-pair-the-tv) and [troubleshooting](../INSTALL.md#if-you-get-stuck).

## Credits

The Luma project supplied the brand, illustrated remote, original instrumental track and fictional library. The artwork was generated for the project. The accounts, linking code and server names in the demo are examples. The repository address is real.

The illustrations use [Lucide](https://lucide.dev) icons and type from Google Fonts. Animation and rendering used GSAP, HyperFrames and FFmpeg. Product names belong to their respective owners. Luma is an independent project.

<details>
<summary>Icon licences</summary>

```text
ISC License

Copyright (c) 2026 Lucide Icons and Contributors

Permission to use, copy, modify, and/or distribute this software for any
purpose with or without fee is hereby granted, provided that the above
copyright notice and this permission notice appear in all copies.

THE SOFTWARE IS PROVIDED "AS IS" AND THE AUTHOR DISCLAIMS ALL WARRANTIES
WITH REGARD TO THIS SOFTWARE INCLUDING ALL IMPLIED WARRANTIES OF
MERCHANTABILITY AND FITNESS. IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR
ANY SPECIAL, DIRECT, INDIRECT, OR CONSEQUENTIAL DAMAGES OR ANY DAMAGES
WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS, WHETHER IN AN
ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION, ARISING OUT OF
OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THIS SOFTWARE.

---

The following Lucide icons are derived from the Feather project:

airplay, alert-circle, alert-octagon, alert-triangle, aperture, arrow-down-circle, arrow-down-left, arrow-down-right, arrow-down, arrow-left-circle, arrow-left, arrow-right-circle, arrow-right, arrow-up-circle, arrow-up-left, arrow-up-right, arrow-up, at-sign, calendar, cast, check, chevron-down, chevron-left, chevron-right, chevron-up, chevrons-down, chevrons-left, chevrons-right, chevrons-up, circle, clipboard, clock, code, columns, command, compass, corner-down-left, corner-down-right, corner-left-down, corner-left-up, corner-right-down, corner-right-up, corner-up-left, corner-up-right, crosshair, database, divide-circle, divide-square, dollar-sign, download, external-link, feather, frown, hash, headphones, help-circle, info, italic, key, layout, life-buoy, link-2, link, loader, lock, log-in, log-out, maximize, meh, minimize, minimize-2, minus-circle, minus-square, minus, monitor, moon, more-horizontal, more-vertical, move, music, navigation-2, navigation, octagon, pause-circle, percent, plus-circle, plus-square, plus, power, radio, rss, search, server, share, shopping-bag, sidebar, smartphone, smile, square, table-2, tablet, target, terminal, trash-2, trash, triangle, tv, type, upload, x-circle, x-octagon, x-square, x, zoom-in, zoom-out

The MIT License (MIT) (for the icons listed above)

Copyright (c) 2013-present Cole Bemis

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

</details>
