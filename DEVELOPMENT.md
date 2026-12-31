# PlugShelf development

This document is for contributors and release maintainers. If you only want to use PlugShelf, download the
ready-to-run app as described in the [README](README.md#download-and-install-for-users).

## Prerequisites

- macOS 13 or later
- Xcode Command Line Tools or Xcode with Swift 5.9 or later
- `zsh`, `codesign`, `iconutil`, and `ditto` from macOS

Python, Node.js, npm, and Homebrew are not used by the build.

## Build the app

```bash
./scripts/build.sh
ditto --noextattr build/PlugShelf.app /Applications/PlugShelf.app
```

`build.sh` produces a universal Apple Silicon and Intel application at `build/PlugShelf.app`. It is signed
with the project’s certificate “PlugShelf” if the keychain has it, else with an Apple Development or Developer ID
certificate, else ad hoc.

To run only the local server and open the page in a normal browser during development:

```bash
swift build -c release
.build/release/PlugShelf --headless
```

The page is served on `http://127.0.0.1:47900/`, or the next free port up to 47919.

## Verify a finished app or release ZIP

Run the verification script against either an app bundle or a release archive:

```bash
./scripts/verify-release.sh build/PlugShelf.app
./scripts/verify-release.sh PlugShelf-0.9.0-mac.zip
```

The script verifies the bundle signature, both processor slices, the minimum macOS version, required resources,
and linked libraries. It then launches the finished binary with an isolated home directory and an empty `PATH`,
and checks the web interface and API. This proves that the packaged app does not invoke Swift, Python, Node.js,
Homebrew, or other developer commands at startup.

This smoke test is not a substitute for testing Gatekeeper on a clean Mac or the full integration with supported
Ableton Live versions and third-party plugins.

## Publish a release

1. Raise `VERSION` in `scripts/build.sh`.
2. Add a section `## <version> – <date>` at the top of `CHANGELOG.md` that says what is new.
3. Commit and push.
4. Run `./scripts/release.sh --dry-run`, read the notes it prints, then run `./scripts/release.sh`.

`release.sh` takes the release notes from `CHANGELOG.md` and stops if the version has no section there. It signs with
the project’s certificate “PlugShelf” (`PROJECT_ID` in `build.sh`), verifies the ZIP and publishes it. Installed copies only see a published release with a `-mac.zip`
file; a push alone does not notify anyone.

## Runtime dependency model

- The finished executable uses frameworks and Swift runtime libraries supplied by macOS 13 or later.
- Static web assets and the Ableton control-surface script are copied into the app bundle.
- The `.py` files under `ableton/` run inside Ableton Live's bundled Python environment; PlugShelf never invokes a
  system `python` command.
- The application does not require a package manager or a network service to start.

## Source layout

| Part | Files |
| --- | --- |
| App, window, local HTTP server, API | `Sources/PlugShelf/main.swift`, `HTTPServer.swift`, `API.swift` |
| Scanner, names, categories, Live plugin database | `Scanner.swift`, `Classify.swift`, `LiveDB.swift` |
| Live connection and user data | `Ableton.swift`, `Store.swift` |
| Plugin pictures and parameters | `Thumbs.swift`, `Capture.swift`, `Params.swift` |
| Rack macros, starting values, `.adg` writer | `Racks.swift`, `RackWriter.swift`, `RackTemplates.swift`, `StockDevices.swift`; reading racks and exchanging devices: `RackFile.swift`, `EQBands.swift` |
| UAD licence check and demo clean-up | `UADCheck.swift` |
| Kontakt libraries, presets, preset builder | `Kontakt.swift`, `KontaktBuilder.swift`, `web/kontakt.js` |
| iPad / iPhone remote (pairing, second server) | `Remote.swift`, `web/remote/` |
| Stock devices, their pictures, rack details | `StockShots.swift`, `RackInfo.swift`, `web/stock.js`, `web/userracks.js` |
| Plugin descriptions and categories | `web/plugin-info*.js`, `web/categories.js` |
| App updates, maker links, version scan | `Updater.swift`, `Makers.swift`, `VersionCheck.swift` |
| VST3 and VST2 mini host | `Sources/CPlugHost/` |
| User interface | `web/` |
| Chain roles, categories, and templates | `web/chain-*.js`, `web/chains.js` |
| Chains found by description, saved chains, parallel paths | `web/chain-find.js`, `web/mychains.js`, `web/chain-parallel.js`, `web/chain-paths.js` |
| Auto Gain (two small VST3 effects) | `AutoGain.swift`, `OwnPlugin.swift`, `Sources/Level/`, `scripts/build-level.sh` |
| Search strip over Live | `Strip.swift`, `web/strip.js` |
| Narrow view over Live’s browser, its Accessibility window | `Dock.swift`, `TrustGuide.swift`, `web/dock.js`, `dock-chains.js`, `dock-analysis.js` |
| What a chain is for: its line and its main use (every new chain needs an entry) | `web/chain-aim.js`, `web/chain-uses.js` |
| Freq Charts: frequency data, map, quiz, sounds | `web/analysis-data.js`, `analysis.js`, `analysis-sound.js`, `analysis-worker.js`, `web/sounds/` |
| Analysis: measuring (loudness, spectrum, stage, key, tempo, sources) | `Measure.swift`, `Stage.swift`, `Tonal.swift`, `Listen.swift` |
| Live Analyzer: filters on the graphics chip, sound from Live, picture, buttons and window, place in the page | `Strand.swift`, `FilterBank.swift`, `Loudness.swift`, `Wire.swift`, `Analyzer.swift`, `AnalyzerView.swift`, `AnalyzerWindow.swift`, `web/analyzer.js` |
| Live Analyzer, single tracks: plugin (`level.c` built with `-DTRACK`), shared memory, engine, list; tests play the real plugin | `Sources/Level/`, `Sources/CTracks/`, `Tracks.swift`, `OwnPlugin.swift`, `AnalyzerList.swift`, `ableton/PlugShelf/ops.py`, `Tests/TrackProbe/` |
| Analysis: page, live picture, goals and rack, references, YouTube | `web/analysis-song.js`, `analysis-live.js`, `analysis-goal.js`, `analysis-refs.js`, `analysis-video.js` |
| Genre of every chain | `web/chain-genres.js` |
| Replacements for missing plugins, by kind | `web/chain-standins.js` |
| Bands opened in EQs and multiband plugins | `RackBands.swift` |
| What’s new window (text from `CHANGELOG.md`) | `web/news.js` |
| Ableton Live control surface | `ableton/PlugShelf/` |
| Build and verification tools | `scripts/` |

## Signing and distribution

Releases carry a self-signed certificate that names only “PlugShelf”. macOS ties permissions such as Accessibility to it, so
they survive an update; with an ad-hoc signature every version is a new app to macOS. The private key lies only in the
maintainer’s keychain and never belongs in the repository.

Such a build runs after the user approves it in macOS Privacy & Security, but a public release should
ideally be signed with a **Developer ID Application** certificate and notarized by Apple. Notarization removes the
manual first-launch workaround and gives users a normal Gatekeeper experience.

`build.sh` stages the app outside the repository because cloud-synced folders can add Finder metadata that causes
`codesign` verification to fail.
