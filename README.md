# PlugShelf

PlugShelf is a macOS plugin manager and chain builder for Ableton Live. It shows every installed plugin with its
picture and a short explanation, loads it onto Live's selected track with a click, and builds complete effect,
mastering and instrument chains as Ableton racks with named macros.

**In short**

- See all plugins at a glance, with pictures, categories, descriptions and typical settings.
- Pick from more than 700 chains. PlugShelf fills them with the plugins *you* own and loads them into Live as a rack.
- Find out what wastes space on the Mac: duplicates, plugins that no longer run, UAD demos without a licence.

**[What is new in each version](CHANGELOG.md)** · **[Download](../../releases/latest)**

<p>
  <a href="docs/screenshots/library.webp"><img src="docs/screenshots/library.webp" width="32%" alt="Plugin library with pictures"></a>
  <a href="docs/screenshots/details.webp"><img src="docs/screenshots/details.webp" width="32%" alt="Plugin details with description and typical settings"></a>
  <a href="docs/screenshots/stock.webp"><img src="docs/screenshots/stock.webp" width="32%" alt="Ableton Live stock devices"></a>
</p>
<p>
  <a href="docs/screenshots/chains.webp"><img src="docs/screenshots/chains.webp" width="32%" alt="Chain builder with a famous chain"></a>
  <a href="docs/screenshots/macros.webp"><img src="docs/screenshots/macros.webp" width="32%" alt="The plugins of a chain and the macros of its rack"></a>
  <a href="docs/screenshots/health.webp"><img src="docs/screenshots/health.webp" width="32%" alt="Health overview with clean-up"></a>
</p>

## Download and install (for users)

**You do not need Swift, Xcode, Python, Node.js, Homebrew, or any other developer tool.**

### Requirements

| Required | Details |
| --- | --- |
| macOS | macOS 13 Ventura or later |
| Mac | Apple Silicon and Intel are supported |
| Ableton Live | Required for loading plugins and racks into a track; the library and chain browser can open without Live |
| Audio plugins | PlugShelf manages plugins already installed on the Mac; it does not include commercial plugins |

### Install the ready-to-run app

1. Open the [latest release](../../releases/latest) and download **`PlugShelf-…-mac.zip`** under **Assets**.
   Do **not** use GitHub's **Code → Download ZIP** button; that downloads source code for developers.
2. Double-click the downloaded ZIP file.
3. Drag **PlugShelf.app** into the **Applications** folder.
4. Open PlugShelf.

PlugShelf is not yet notarized by Apple, so macOS requires one manual confirmation on first launch:

- **macOS 15 Sequoia or later:** click **Done**, then open **System Settings → Privacy & Security**, scroll
  down, click **Open Anyway** next to PlugShelf, and confirm.
- **macOS 13–14:** Control-click or right-click PlugShelf in Applications, choose **Open**, then **Open** again.

If macOS reports that the app is damaged, open Terminal and run this once:

```bash
xattr -dr com.apple.quarantine /Applications/PlugShelf.app
```

### Connect Ableton Live

1. Open PlugShelf and go to **Setup → Install script**.
2. Restart Live once.
3. In Live, open **Settings → Link, Tempo & MIDI** and select **PlugShelf** as a Control Surface.
   Leave Input and Output set to **None**.
4. Return to PlugShelf and choose **Test connection**. The indicator should turn green.

The small Python control-surface script runs inside Ableton Live's own environment. Users do not install or
configure Python themselves.

## Features

### Library

- **All plugins in one place** – finds installed VST3, AU, VST2, CLAP and AAX plugins and shows one tile per plugin,
  however many formats it has. Search by name, maker or category; filter by format, type or collection.
- **Load into Live** – a click (or a double-click, if you prefer) puts the plugin on the selected track. PlugShelf
  picks a format that runs on your Mac and that Live accepts: VST3 first, no Intel-only plugins on Apple Silicon,
  nothing that Live's own scan rejected.
- **Pictures** – opens each plugin briefly in the background and takes a picture of its window. A plugin that crashes
  there does not take PlugShelf with it.
- **About** – what a plugin does, what stands out and typical starting settings. Plugins modelled on classic hardware
  (1176, LA-2A, Pultec, Fairchild …) also show the original's data and every other plugin you own of the same unit.
- **Your own order** – favourites, collections, own categories, notes, hidden plugins, and racks of several plugins
  that load with one click.
- **Live's own devices** – under *Stock Plugins*, or mixed into the library. *Snap* takes their pictures in an empty set.
- **Racks in your User Library** – listed with their devices and macro assignments.

### Chains

- **More than 700 templates** in 16 genres and 17 categories: vocals, drums, bass, percussion, sends, mix bus,
  mastering, sound design, experimental and more. Each explains what every module is for and how to set it.
- **Genre first** – choose a genre, then what the chain is for. Chains that fit any style are under *All-round*.
- **Two views** – *Chain* shows one chain with its plugins and macros; *List* shows all of them, sorted by what they are
  made for (lead vocal, kick, mix bus …), with the plugins each one would load on your Mac.
- **Find and collect** – filter the list by hardware, origin, genre, *fully covered by your plugins* or *with starting
  values*, mark favourites and put chains into your own lists.
- **Famous Chains** – more than 200 chains after well-known records, engineers and mastering rooms, with the original
  signal path and the source. The list marks how well each one is documented. Hardware is matched to an emulation you own.
- **Stand-ins by kind** – if a plugin is missing, the closest kind takes over: another FET compressor for an 1176, another
  plate for a plate. The same happens when a plugin crashes or has no licence. Click a plugin in a chain to see first,
  second and third choice, or to mark one that does not work on your Mac.
- **Mid/side and multiband racks** – three racks for mix bus and mastering with mid/side EQ, four-band dynamics, width,
  mono bass and a mono check. One uses only Live's own devices.
- **Instrument Chains** – a synth with a fitting preset, followed by the effects that sound is usually run through.
- **Stock Plugins** – 60 chains made only of Live's own devices. They need no extra plugin; nothing from Live is
  included in PlugShelf, the devices come from the Live on your Mac.
- **UAD Chains** – including the channel-strip presets of your own UA Console, if it is installed.
- **Try things out** – *New chain* rolls another template, *Roll plugins* swaps the plugins for others of the same
  kind. Lock what should stay, pick a plugin by hand, add modules, or go back.
- **Maker presets** – for a number of plugins (Arturia, Soundtoys, Eventide, Kontakt libraries, `.vstpreset` files)
  a chain can start from one of the maker's presets.

### Racks and macros

- **Load in Live / Save as Ableton rack** – turns the chain into a real Ableton rack (`.adg`) in your User Library, with
  starting values already set.
- **Macros with a plan** – the knobs the description talks about come first, numbered left to right in the order of the
  plugins. PlugShelf shows the same numbers and names as the rack in Live.
- **Left and right together** – where a plugin has separate knobs for both sides, one macro moves both.

Racks hold VST3 plugins and Live's own devices. A few plugins have hardly any knobs, so they get fewer macros.

### Health

- **Overview** – how many plugins of each format there are, how much space they use, and what Live has not scanned yet.
- **Clean up** – VST2 and AU copies of plugins that are also installed as VST3, AAX without Pro Tools, Intel-only and
  unusable plugins. Files only ever go to the Trash, after a confirmation that lists them.
- **UAD demos** – UAD updates install the whole catalogue again. PlugShelf asks UA Connect and the connected UAD
  hardware what you have a licence for, and offers only the rest. Licensed, free and unclear plugins stay, as do running
  demos; **Keep** takes a plugin off the list for good. UA Connect must be open and, for DSP plugins, the UAD
  hardware connected. The copies in the UAD Console app are a separate tick box.

### Kontakt

- **Libraries and presets** – your Kontakt libraries with their artwork, by sound category and vendor. Presets (`.vstpreset`)
  and Instrument Racks from a folder named `Kontakt Presets` load onto a new MIDI track with one click.
- **Preset builder** – helps to make a preset for every library that has none, in blocks of 15 tracks.

### iPad and iPhone

- **Remote** – browse the library, Kontakt and the basic, famous and UAD chains on an iPad or iPhone in the same Wi-Fi
  and load them into Live. Off by default and paired with a 6-digit code; *Add to Home Screen* opens it like an app.
  The newer chains (instrument, stock, sound design …) are only in the Mac app so far.

### Updates

- **PlugShelf itself** – checks GitHub when it starts. If there is a new version you see a notice with **What’s new** and
  **Install & restart**; favourites, notes and pictures stay. The check can be switched off in Setup.
- **What’s new** – after an update a window lists everything that has changed since the version you had before.
- **Your plugins** – Setup lists the installed versions by maker, with a link to each maker's updater or website. *Scan*
  looks for newer versions where makers publish them (FabFilter, Soundtoys, Sugar Bytes, Xfer).

### Bitwig Studio

An experimental script for Bitwig is in [`bitwig/`](bitwig/README.md). It is separate from the app and not yet tested in
Bitwig itself.

## Your data

Favourites, notes and pictures stay on your Mac, in `~/Library/Application Support/PlugShelf/`.

## For developers

Building from source requires the Swift toolchain. Normal users do not build the app and can ignore all source
folders in this repository.

See **[DEVELOPMENT.md](DEVELOPMENT.md)** for prerequisites, build commands, release verification, signing, and
the source layout.

| Repository path | Audience | Purpose |
| --- | --- | --- |
| `Sources/`, `Package.swift` | Developers | Swift and C application source |
| `web/` | Developers | Web interface bundled into the finished app |
| `ableton/` | Developers | Control-surface source bundled into the app and installed from **Setup** |
| `scripts/` | Developers/release maintainers | Build and release-verification tools |
| `docs/` | Documentation | Screenshots and other documentation assets |

## Not in yet

Global hotkeys and mouse ring, compact side strip, MIDI library, insights, and Stream Deck support.
