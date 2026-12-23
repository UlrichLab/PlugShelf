# What is new in PlugShelf

Every version with its changes, newest first. The app shows the same text: after an update, and before one under
**What’s new**.

## 0.8.0 – 2026-12-23

### What’s new, in the app
- **After an update a window lists what has changed** – everything since the version you had, also when you skipped a few.
- **What’s new** in the update notice shows the list before you install. Setup opens it any time.

### Chains by genre
- **Genre first, then what the chain is for:** both choices work together, e.g. Techno and Drums. Equal tiles with the number of chains, as in Health.
- **16 genres instead of 6,** among them Rock & Metal, Country & Folk, House & Disco, Drum & Bass, Ambient & Film, Synthwave and Reggae & Dub.
- **Every chain was sorted again.** Chains that fit any style are under *All-round* instead of a genre they do not belong to.

### Mid/side and multiband racks
- **Three new racks for mix bus and mastering:** mid/side EQ, four-band dynamics, width, mono bass and a mono check, all on 16 macros. One of them needs only Live's own devices.
- **Mid/side and band settings now do something.** On the Weiss EQs, Pro-Q, bx_digital V3, Pro-MB and Weiss DS5 the bands a chain names are switched on at the right frequency and on the right channel.

### When a plugin is missing
- **The closest kind takes over:** another FET compressor for an 1176, another passive EQ for a Pultec, another plate for a plate.
- **Clean and mid/side EQs use the newest Pro-Q you have.** Live's EQ Eight steps in for mid/side when nothing else can do it.
- **Plugins that do not open are replaced too,** for example after a crash or without a licence. PlugShelf checks every plugin before it writes the rack, and tells you what it swapped.
- **Does not work here:** mark a plugin yourself, for example when its demo has run out. Chains then use the next choice. *Use again* brings it back.
- **First, second and third choice:** click a plugin in a chain to see the best replacements in order.

### Fixes
- Favourites: an enlarged tile no longer leaves the Favourites view looking empty, and a click on the star no longer rebuilds all tiles.
- Changes made quickly one after the other, or just before quitting, are saved. If saving fails, PlugShelf tries again and says so.
- A plugin that failed once is no longer left out of chains for ever. It is tried again after three days.
- *Show in Finder* no longer appears for Live's own devices, which have no file.
- An unreadable settings file is replaced by the last daily backup instead of starting empty.
- The window loads again by itself if macOS ends the page.
- Setup opens with far less work for the Mac when you have many Kontakt presets.
- The enlarged tile stays inside a narrower window. A click on a tile's button is no longer taken for a drag.
- A search rule that macOS 13.0 to 13.2 cannot read, and that could stop the Chains view there, is gone.
- Plugins that offer Live only MIDI controllers no longer get macros without effect.

## 0.7.0 – 2026-12-23

### More chains
- **175 new chains, 712 in total.** 133 of them follow published interviews and articles about engineers and records, 34 are made only of Live's own devices, 8 start from Ozone 12 presets. Chains that were nearly the same as an existing one were left out.
- **Documented chains name their source.** The newest 71 also say which values come from the interview, whether the order of the plugins is known, and which values are PlugShelf's own.
- 19 older chains corrected after checking them against their sources.

### List view
- **Chains → List** shows every chain in one table: sorted by signal source, with the plugins it would load on your Mac and the details beside it.
- Filter by hardware, origin, genre, *fully covered by your plugins* or *with starting values*; mark favourites and collect chains in your own lists.

### Racks that sound right from the start
- **FabFilter Pro-Q 3, Pro-Q 4 and Pro-MB:** the bands a chain needs are switched on with the right shape and frequency. Before, only knobs such as Output were on macros.
- **EQs that start switched off** (for example UAD Neve 1084 and 88RS) are switched on.
- **Reverbs and echoes without a mix knob** get their effect level on a macro. On a send, only the first reverb or echo is fully wet.
- Starting values are now set correctly on native UADx plugins.

### UAD demos
- If the check finds no UAD hardware, PlugShelf says so and asks you to connect it. Nothing is changed.

## 0.6.0 – 2026-12-16

### Stock Plugins chains
- **25 new chains made only of Live's own devices** – mastering, mix bus, vocals, drums, bass, instruments, sends and effects. They need no extra plugin. Three of them are rebuilt after well-known Ableton racks; the source is named in the chain.
- The devices come from the Live installed on your Mac, so only devices of your Live edition are used.
- Every chain can now hold Live's own devices: click a plugin in a chain to pick one.

### Macros
- **Numbered left to right**, in the order of the plugins – in PlugShelf and in the rack in Live.
- Each plugin card shows its macros larger, with number, colour and the same name as in the rack. A small picture of the rack's macro view sits below the chain.
- **Plugins with separate left and right knobs: one macro now moves both sides.** Knobs set differently on purpose, such as the two times of a delay, stay separate.
- If a described knob has no macro, PlugShelf now says why.

### UAD demos
- **Health → UAD demos** asks UA Connect and the connected UAD hardware which plugins you have no licence for, lists them and moves them to the Trash after two confirmations. Licensed, free, running-demo and unclear plugins stay. *Keep* takes a plugin out of the list for good.

### Design
- Health, Setup and Chains use the full window; Health has one overview instead of several lists. Famous chains show the original signal path. Messages stay longer and are shown in full.

## 0.5.1 – 2026-11-27

### Better macros in chain racks
- **What the description says to set goes on macros first** – high-pass, attack, release, drive, decay, feedback, delay time and so on. PlugShelf now recognises many more of the names makers give these knobs (“Wet/Dry Mix”, “Intensity”, “Repeat Rate”, “Comp Thr” …) and also uses the stepped attack, release and ratio switches of vintage units – never mode switches.
- **At least 8 macros per rack, at least 2 per plugin, 6 for a synth** (Live allows 16 per rack). Checked against all 629 chains: about 11 macros per rack on average; 76 % of the settings the descriptions mention are on a macro – the rest are knobs the chosen plugin does not have.
- **The guide below each chain lists the macros** every plugin gets, and names the described knobs a plugin does not have.

### Fixes
- Chains only pick VST3 plugins – Live's own devices cannot go into a rack and were left without macros.
- Plugins that crash or refuse to open (licence, invalid signature) are remembered and no longer picked.
- Macro planning runs one request at a time.

## 0.5.0 – 2026-11-27

### New in Chains
- **Instrument Chains (100):** a synth (Arturia V Collection, The Legend HZ, KORG, D16 …) with a preset of the right kind (bass, lead, pad, arp …), followed by the effects that sound is usually run through. Saved as an **Instrument Rack** and loaded onto a MIDI track.
- **Maker presets in the rack:** Arturia, The Legend, Eventide H3000, Soundtoys, Kontakt library presets and `.vstpreset` files (Plugin Alliance, Strymon, Sonnox …). PlugShelf loads each preset into the plugin first and checks that it took. Plugins such as Soundtoys and Eventide do not show the preset name; it appears in the rack's chain name and info text instead. Pick or roll a preset per module.
- **Sound Design (40)**, **Experimental (50)** – every module gets a random maker preset – and **Shakers (12)**: Kontakt with Shimmer Shake Strike 2, or Live's Percussion Core Kit Drum Rack if that library is missing.
- **54 more mastering chains**, mostly UAD (UAD versions are preferred where several plug-ins model the same unit), plus **+29 percussion** (hi-hats, snares, claps), **+25 send effects**, **+20 bass**, **+15 mix bus**.
- The plugin picker lists **plugins of the same kind** first; for EQ slots Pro-Q 4 and the Weiss EQs are always on top.
- Below every chain: **step-by-step settings** for each module and the **original hardware** it was built around.
- "Instruments" is now **"Instrument Effects"**.

### Library
- New categories **Tape & lo-fi**, **Amps & pedals** and **Surround**; plugins that do several jobs (e.g. FATSO: dynamics and saturation) are in all of their categories.
- **About:** more detail for the UAD plug-ins, **tips from tutorials**, and the original hardware a plugin models.

### Live script
Version 11 adds loading presets from Live's own library. PlugShelf shows **Update script** in Setup – click it once.

## 0.4.0 – 2026-11-26

### New
- **About → The original:** plugins that model classic hardware (1176, LA-2A, Pultec EQP-1A, Fairchild 670, SSL G bus compressor, Neve 1073, EMT 140, Space Echo, Dimension D, Minimoog, MS-20 and more) show the original's specs and typical use, plus every other plugin in your library modelled on the same unit – one click opens it.
- Teletronix LA-2A family (LA-2, Gray, Silver, LA-2A): attack/release and typical use.
- **Health:** AU tile and AU list; new **Delete … AUs (VST3 exists already)**; the VST2 button now reads **Delete … VST2 (VST3 exists already)**. Both ask twice before moving files to the Trash.

### Changed
- Health: slimmer tiles in one row, shorter header, no check mark on the tab.
- Plugin pictures: VST3 plugins are activated before their editor opens, so UADx editors are captured sharply.

## 0.3.1 – 2026-11-26

### Changed
- Health: the clean-up buttons now read **Delete …** (unusable, Intel-only, AAX, redundant VST2). They still move plugins to the Trash after a confirmation.

## 0.3.0 – 2026-11-26

### New
- **Stock plugins** – Live's own devices in the library (*Stock Plugins*, or mixed in with *+ Stock Plugins*); *Snap* takes their pictures in an empty Live set.
- **Plugin details** – short descriptions with what stands out and typical settings; notes above the file list.
- **Categories** – a plugin can be in several categories; add your own with **+**.
- **Double-click mode** – a click enlarges the tile and shows details, a double-click loads.
- **User Library racks** in the sidebar, with their devices and macro mappings.
- **Health** – lists per format; move VST2 duplicates, AAX, unusable or Intel-only plugins to the Trash after a confirmation.
- **Plugin versions** (Setup) – installed versions by maker with links to the maker's updater app or website; *Scan* finds newer versions for FabFilter, Soundtoys, Sugar Bytes and Xfer.
- **App updates** – PlugShelf checks GitHub at start and can install a new release and restart.
- Faster scrolling: pictures stored as JPEG (max 1000 px) with small cached tiles; sticky title bar, collapsible sidebar, movable window.

## 0.2.0 – 2026-11-21

### New
- **iPad / iPhone remote** – browse the library and chains on an iPad or iPhone in the same Wi-Fi and load them into Live. Off by default, pairing with a 6-digit code; "Add to Home Screen" opens it like an app.
- **Kontakt Libraries** – every library from Kontakt's database with NI artwork, grouped by sound category, filterable by vendor.
- **Kontakt Presets** – Kontakt `.vstpreset` files and Instrument Racks saved in a `Kontakt Presets` folder; filter All / Presets / Racks. One click puts the instrument on a new MIDI track.
- **Kontakt preset builder** – creates presets for libraries in blocks of MIDI tracks.
- **UA Console presets** as chains under *UAD Chains*.
- The window can be moved by its top bar again; double-click zooms.

## 0.1.0 – 2026-11-20

### First release
- **Plugin library** with pictures, search, favourites and collections; a click loads a plugin onto Live's selected track.
- **Chains** with two randomizers (*New chain*, *Roll plugins*) and the first 100 Famous Chains.
- **Ableton racks** with named macros, saved from a chain or loaded straight into Live.
- Only formats that run on the Mac and that Live accepts are offered.
