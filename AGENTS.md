# Cellbar

A calm menu bar battery for macOS 26 and later. It cannot go on the App Store because it uses private Apple frameworks.

- `project.yml` is the project; `Cellbar.xcodeproj` is generated. Never edit or commit it.
- `tools/make-icon.swift` cuts the app icon from `tools/icon-artwork.png`.
- Done means `./check.sh` passes. Look at it too:
  - `Cellbar --demo NAME [--open power|apps|health|limit] [--settings] [--light|--dark]` shows invented data. Names are in `Sources/Demo.swift`.
  - `--demo battery --cycles 8` prints frame times while rows open and close. `--icons FILE.png` draws every menu bar icon.
  - `-iconStyle grid` starts in another style without saving it, `--menu` opens the right-click menu.
  - `--panel [SECONDS]` opens the real panel without a click. Any click elsewhere closes it, so capture quickly.

## Where numbers come from
- Level, charger, accessories: IOKit power sources (type 4 = accessories, not in the public header).
- Live watts: SMC, read only. `PSTR` Mac, `PDTR` charger in, `B0AC` x `B0AV` battery in both directions. Not `PPBR`: it only sees draining.
- Temperature: SMC `TB0T` to `TB2T`. macOS 27 removed it from IOKit and moved the gauge into `BatteryData`.
- First use: `DateOfFirstUse` in `BatteryData` of `AppleSmartBatteryPack`, seconds since 2001, midnight UTC. Hidden when missing or 0.
- Service recommended: `system_profiler -json SPPowerDataType`, at launch and then at most once a day when the panel opens. The power source list doesn't carry it on macOS 27.
- "Is charging" from macOS can trail the real current by 40 s, so the current counts too. At the limit macOS tops up in bursts (measured: 4 minutes at 19 W, then a wobble of up to 9 W either way), so there it is always "holding", whatever the flag or the current says.
- Time left: charge counted over up to 15 minutes, macOS's estimate for the first 4.
- App use: `proc_pid_rusage` energy, own processes only, no screen or GPU. Always say so.
- macOS ignores its own charge limit now and then to calibrate, yet still reports it as on. Only `chargingState` (18) tells; it can change a minute after plugging in.
- Charge limit and Low Power Mode: `NativePower.m`, private frameworks. After a change, read back what is true.

## Rules
- This repository is public. No personal data, team IDs or real battery history: signing goes in `Local.xcconfig`, screenshots come from `--demo`, downloads from `tools/release.sh`.
- No timers with the panel closed, except Sparkle's daily check, every 5 s when the menu bar shows watts, and up to five one-off looks in the 45 s after plugging in (`PlugInWatch`), because the current starts after macOS's plug-in event.
- Updates: Sparkle in `Updater.swift`, its keys in `Info.plist`, the feed (`appcast.xml`) attached to every GitHub release. Never change `SUPublicEDKey`: installed copies would refuse every later update. Scheduled checks never open a window; the panel shows one line. "Install Update" is the only click (`OneClickDriver`). Before a release, run a copy with its own bundle ID, a lower version and a local feed with `--update`: it has to come back as the new version.
- No SMC writes and no privileged helper.
- Never show a number the hardware didn't give. Say "Not available" or call it an estimate.
- Text sits on the system material; Liquid Glass is for buttons only.
- Menu bar icon: six styles in `BatteryIcon.swift`, every one a set of cells (Bars is the default). Shared rules: flat, no outlines, the number beside the cells, green only while charging (can be switched off), red only when low. Already tried and rejected: a number inside the battery, thin outlines, a bolt crammed beside the number, styles that aren't cells.
- Every text people read goes through `String(localized:)` or a SwiftUI literal, with Polish, German and Spanish in `Sources/Localizable.xcstrings`. Whole sentences only, percentages through `Wording.percent`, Apple's own terms for macOS features. `-AppleLanguages '(pl)'` shows a language.
- The gear opens the Settings page directly, never a menu. Quit and Open at Login must stay on that page and in the right-click menu.

History is in `~/Library/Application Support/Cellbar`.
