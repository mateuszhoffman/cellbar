<p align="center"><img src="docs/icon.png" width="128" alt="Cellbar icon: five battery cells, three of them full"></p>
<h1 align="center">Cellbar</h1>
<p align="center">A calm battery for the Mac menu bar. It takes the place of Apple's icon and tells you where the watts go.</p>

<p align="center">
  <a href="https://github.com/mateuszhoffman/cellbar/releases/latest"><img src="https://img.shields.io/github/v/release/mateuszhoffman/cellbar?label=download&color=2ea44f" alt="Latest release"></a>
  <a href="https://github.com/mateuszhoffman/cellbar/actions/workflows/check.yml"><img src="https://github.com/mateuszhoffman/cellbar/actions/workflows/check.yml/badge.svg" alt="Checks"></a>
  <img src="https://img.shields.io/badge/macOS-26%2B-111111?logo=apple" alt="macOS 26 or later">
  <img src="https://img.shields.io/badge/Swift-6-F05138?logo=swift&logoColor=white" alt="Swift 6">
  <a href="LICENSE"><img src="https://img.shields.io/github/license/mateuszhoffman/cellbar" alt="MIT licence"></a>
</p>

![Three Cellbar panels: power while charging, on battery, and the apps using most energy](docs/panels.png)

## What it shows

- Level and time left, worked out from the last 15 minutes of real use. For the first few minutes it uses macOS's own estimate and says so.
- Live power: watts from the charger, watts the Mac is using, and watts going in or out of the battery.
- The apps using the most processor energy.
- Battery health, with its trend since you installed Cellbar, the month the battery was first used and a sentence on what it means. If macOS recommends service, Cellbar says so.
- AirPods, keyboards, mice and other accessories that report a battery.
- macOS's charge limit, plus a one-click top up to 100%.

It speaks English, Polish, German and Spanish, following the language of your Mac.

If the hardware doesn't report a number, Cellbar says "Not available". Estimates are labelled as estimates.

![Battery health, charge limit and settings](docs/details.png)

## Six menu bar icons

All of them are made of cells that empty as the battery does. Pick one in Settings, or right-click the icon. Beside it you can show the percentage, time left, live watts or nothing at all.

![Bars, Pack, Slant, Dots, Grid and Stack at different charge levels](docs/icons.png)

Green means charging and red means 20% or less. A dim bolt means plugged in but not charging, for example when the battery is resting at its limit.

## Install

You need a Mac with Apple silicon and macOS 26 or later.

1. Download the `.dmg` from the [latest release](https://github.com/mateuszhoffman/cellbar/releases/latest) and drag Cellbar to Applications.
2. Open it. macOS will block it the first time, because the app is not notarized by Apple.
3. Go to System Settings > Privacy & Security, scroll down and click **Open Anyway**.
4. To hide Apple's battery, right-click Cellbar and choose **Hide Apple's Battery Icon…**

If you'd rather not trust a download that Apple hasn't checked, build it yourself. It takes a few commands.

### Build from source

You need Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```bash
brew install xcodegen
git clone https://github.com/mateuszhoffman/cellbar.git
cd cellbar
./check.sh
open build/Build/Products/Release/Cellbar.app
```

No Apple developer account is needed.

### Updates

Cellbar offers to check for updates once a day, or use **Check for Updates** in Settings. A new version waits as one line in the panel until you want it. Updates are signed, and Cellbar refuses one that has been changed. Versions before 0.11 can't update themselves, so download those again once.

### Uninstall

Turn off Open at Login, quit Cellbar and move it to the Trash. Its history is in `~/Library/Application Support/Cellbar`.

## Known limits

- Cellbar has only been run on one Mac so far: a MacBook Pro with M5 Max on macOS 27.3. Reports from other models are welcome.
- The controls that change the charge limit and Low Power Mode use private Apple frameworks. Reading the current state works. Changing it has not been tested yet, and a macOS update could break either one.
- The charge limit is macOS's own, so it offers 80% to 100% and nothing lower.
- App energy covers the processor only. The screen, graphics and system processes are not in those numbers.
- It can't go on the App Store, because of the private frameworks.

## Privacy

Battery history stays on your Mac. There are no analytics or accounts. The only thing Cellbar uses the network for is updates: it asks before the first automatic check, then downloads a small file from GitHub once a day. You can turn that off in Settings. It needs no administrator password and installs no helper.

## How it works

It is a Swift app with AppKit for the menu bar and SwiftUI for the panel. Power readings come from IOKit and, read only, from the Mac's system controller (SMC). It updates when macOS reports a change, and looks again a few times in the first 45 seconds after you plug in. Otherwise no timer reads the battery while the panel is closed, unless you choose to show watts in the menu bar.

[AGENTS.md](AGENTS.md) lists the source of every number, and [CONTRIBUTING.md](CONTRIBUTING.md) explains how to run each screen with demo data.

## Credits

Updates run on [Sparkle](https://sparkle-project.org). The app icon artwork was made with GPT Image, and the code was written with Claude Code. The screenshots use invented data.

[MIT licence](LICENSE)
