# Contributing

Bug reports from other Macs help most, because Cellbar has only been run on one. Include your Mac model, macOS version and what System Settings > Battery showed at the time.

## Before a pull request

`./check.sh` has to pass. It generates the Xcode project, runs the tests and makes a release build.

Change `project.yml`, never `Cellbar.xcodeproj`: the project file is generated and git ignores it.

## Seeing every state

You don't have to drain your battery to see the low screen. The app can run on invented data:

```bash
app=build/Build/Products/Release/Cellbar.app/Contents/MacOS/Cellbar
$app --demo charging --open power --dark
$app --demo battery --settings --light
$app --icons icons.png
```

The other states are listed in `Sources/Demo.swift`.

## Translations

Every text is in `Sources/Localizable.xcstrings`. Open it in Xcode to correct a translation or add a language. `./check.sh` fails when a text is missing in any language, and a test checks that the longest ones fit the panel. The German and Spanish have not been read by a native speaker yet, so corrections are welcome.

To see a language without changing your Mac, add `-AppleLanguages '(pl)'` to any of the commands above.

## Signing with your own certificate

The default build is signed to run locally. macOS may treat each new build as a different app, so to keep its permissions create `Local.xcconfig` as described in `Config.xcconfig`. Git ignores that file.

## Making a release

Update the version in `project.yml` and the changelog, then run `./tools/release.sh`. The files land in `build/release`. Upload all four to a GitHub release tagged `v` plus the version: installed copies read `appcast.xml` from the latest release, so a release without it breaks updating.

Updates are signed with a private key called `cellbar` in the maintainer's keychain. Only builds signed with it are accepted as updates. The script signs without a certificate on purpose, since an Apple Development signature contains the developer's email address, and it stops if it finds personal data in the app.
