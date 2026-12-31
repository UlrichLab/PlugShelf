# PlugShelf

PlugShelf is a macOS plugin manager and chain builder for Ableton Live. It shows every installed plugin with its
picture and a short explanation, loads it onto Live's selected track with a click, and builds complete effect,
mastering and instrument chains as Ableton racks with named macros.

**In short**

- See all plugins at a glance, with pictures, categories, descriptions and typical settings.
- Pick from more than 800 chains. PlugShelf fills them with the plugins *you* own and loads them into Live as a rack.
- See and hear where sounds live, train your ears, and let PlugShelf listen to a song: loudness, balance, dynamics, stereo,
  key and tempo, with a rack made from what it finds.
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
<p>
  <a href="docs/screenshots/freq-charts.webp"><img src="docs/screenshots/freq-charts.webp" width="32%" alt="Frequency map with kick, bass guitar and male vocal"></a>
  <a href="docs/screenshots/analysis.webp"><img src="docs/screenshots/analysis.webp" width="32%" alt="Song analysis in three steps, with spectrum and stereo stage"></a>
  <a href="docs/screenshots/balance.webp"><img src="docs/screenshots/balance.webp" width="32%" alt="Balance and dynamics of a song against a style"></a>
</p>

The Live Analyzer, every frequency of Live’s master in real time:

<p>
  <a href="docs/screenshots/live-analyzer.webp"><img src="docs/screenshots/live-analyzer.webp" width="97%" alt="Live Analyzer with spectrum, comparison, stereo width by frequency, levels, polar meter and loudness"></a>
  <a href="docs/screenshots/live-analyzer-tracks.webp"><img src="docs/screenshots/live-analyzer-tracks.webp" width="97%" alt="Kick and bass over each other, with the range where they overlap and the list of tracks"></a>
  <a href="docs/screenshots/live-analyzer-difference.webp"><img src="docs/screenshots/live-analyzer-difference.webp" width="97%" alt="What has changed since a snapshot: the difference in dB at every frequency, with a mark of one’s own"></a>
</p>

The narrow view over Live’s own browser:

<p>
  <a href="docs/screenshots/over-live-library.webp"><img src="docs/screenshots/over-live-library.webp" width="32%" alt="Plugin library over Live’s browser, one tile enlarged"></a>
  <a href="docs/screenshots/over-live-chains.webp"><img src="docs/screenshots/over-live-chains.webp" width="32%" alt="Chains over Live’s browser, one opened with its plugins"></a>
  <a href="docs/screenshots/over-live-analysis.webp"><img src="docs/screenshots/over-live-analysis.webp" width="32%" alt="Song analysis over Live’s browser, what stands out comes first"></a>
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
5. From then on PlugShelf starts together with Live and opens over its browser. **Start PlugShelf together with Live** in
   the same box and **Open over Live’s browser** under *View* switch that off.

The small Python control-surface script runs inside Ableton Live's own environment. Users do not install or
configure Python themselves.

## Features

### Library

- **All plugins in one place** – finds installed VST3, AU, VST2 and AAX plugins and shows one tile per plugin,
  however many formats it has. Search by name, maker or category; filter by format, type or collection.
- **What a plugin does** – every effect shows its function: limiter, gate, compressor, dynamic EQ, grain delay … whatever its
  name is. More than 500 plugins are known; for others PlugShelf reads the plugin's own knobs. You can correct it in the
  details, or drag the tile onto the right category. Library, search and chains all go by it.
- **Knows your plugins** – *Get to know the plugins* in Setup opens each VST3 plugin once in the background and notes its
  parameters, what they say about its job and where they are in its picture. It starts by itself after an installation or an update.
  Plugins that do not open are skipped, and at the end you can try them once more together.
  UAD plugins that need an Apollo or UAD-2 wait until it is connected.
- **Most used first** – the library, the choice of plugins in a chain and the dice put first what you use most. PlugShelf
  takes over Live's own count and adds its own loads. The count survives updates and stays on your Mac.
- **Live's Collections** – the seven colours of Live's browser with their names and contents. Drag a tile onto one, or use the
  right-click menu, to sort plugins and your Max devices in or out; Live follows within seconds. What is sorted in Live shows up here.
- **Load into Live** – a click (or a double-click, if you prefer) puts the plugin on the selected track. PlugShelf
  picks a format that runs on your Mac and that Live accepts: VST3 first, no Intel-only plugins on Apple Silicon,
  nothing that Live's own scan rejected.
- **Drag into Live (beta)** – drag a tile onto a track. PlugShelf hands Live the plugin as a preset with its starting state (VST3), or the
  Max device itself. A plugin that was never opened by PlugShelf is prepared first; drag it a second time then.
- **Over Live’s browser** – the button *In Live* (or ⌃⌥B) puts a narrow PlugShelf exactly over Live’s own browser. It follows
  Live’s window, stays there when another app is in front, and leaves with it. Library, Chains and Analysis all work in it:
  point at the three dots of a tile or at a chain to read what it does. *Live* hides PlugShelf for a moment, the button at the
  top right brings the normal window back. For the exact place, PlugShelf asks for Accessibility at its first start
  (since macOS 27.3 only for Ableton Live, not for the whole Mac); without that, drag its edges once.
  A slider below the library sets the size of the tiles there.
- **Search strip** – a shortcut (⌃⌥P, can be changed) opens a slim search over Live: type, press Return, and the plugin
  or chain is on the selected track. Setup decides what it offers: plugins, Live’s devices, chains, favourites, a collection …
- **Pictures** – opens each plugin briefly in the background and takes a picture of its window. A plugin that crashes
  there does not take PlugShelf with it.
- **About** – what a plugin does, what stands out and typical starting settings. Plugins modelled on classic hardware
  (1176, LA-2A, Pultec, Fairchild …) also show the original's data and every other plugin you own of the same unit.
- **Your own order** – favourites, collections, own categories, notes, hidden plugins, and racks of several plugins
  that load with one click.
- **Live's own devices** – under *Stock Plugins*, or mixed into the library. *Snap* takes their pictures in an empty set.
- **Max for Live** – your own devices from the User Library and the Packs, with pictures drawn from the device files.
- **Racks in your User Library** – listed with their devices and macro assignments.

### Chains

- **More than 800 templates** in 16 genres and 17 categories: vocals, drums, bass, percussion, sends, mix bus,
  mastering, sound design, experimental and more. Each explains what every module is for and how to set it.
- **Genre, purpose, collection** – three choices that work together, e.g. Techno, Drums and Stock Plugins. Chains without
  a documented style are under *All-round*.
- **Find by description** – type the sound you want in English or German, e.g. “warm lead vocal with tape”. The search
  runs on your Mac.
- **My Chains** – save chains with your plugins, presets and settings, and share them as `.plugshelf` files. Plugins
  missing on the other Mac are replaced by the closest kind.
- **My racks** – every rack in Live's User Library stands in the list too, no matter where it was built, with its devices,
  its macros and the values behind them. What is not in its original position is named, and can be loaded on the free
  macros. The list is read again whenever PlugShelf opens or comes to the front. Your rack files are never changed: a
  changed rack is a copy.
- **Exchange a device** – put another plugin in the place of one in your rack; it takes over the macros and the settings.
  An equalizer hands on gain, frequency and Q, up to four bands and two cuts. Only equalizers that can take all the bands
  are offered, and what one cannot meet exactly is said. Racks saved by Live 13 can be loaded, but not changed yet, and
  Max for Live devices stay as they are.
- **List and chain on one page** – all chains sorted by what they are made for (lead vocal, kick, mix bus …), and below the
  rows the chosen one with its pictures, settings and macros. *Random chain* picks from what the list shows, the dice on a
  tile roll one plugin. Your own racks look and work the same way.
- **Builder** – the tab beside the list, for a rack of your own. *Init* starts empty. The strip with the plus opens your
  plugins by category, with a switch for models of analog hardware. Then all parameters of the chosen plugin are listed in
  groups, the plugin's largest knobs first, and the ones you click become macros of the rack, up to 16. For most plugins
  they can be clicked in the plugin's picture as well. A double-click renames a macro or the rack. *Random chain* still fills it by chance, and *Builder*
  below the list takes the shown chain over to go on with. It works over Live's browser too.
- **By name or by purpose** – one switch turns the chain list around: what a chain does to the sound comes first, sorted by its main use: clean
  up, level, punch, glue, tone, warmth, dirt, space, width, pitch, loudness, sound design.
- **Find and collect** – filter the list by hardware, origin, genre, *fully covered by your plugins* or *with starting
  values*, mark favourites and put chains into your own lists.
- **Famous Chains** – more than 200 chains after well-known records, engineers and mastering rooms, with the original
  signal path and the source. The list marks how well each one is documented. Hardware is matched to an emulation you own.
- **Stand-ins by kind** – if a plugin is missing, the closest kind takes over: another FET compressor for an 1176, another
  plate for a plate. The same happens when a plugin crashes or has no licence. Click a plugin in a chain to see first,
  second and third choice, or to mark one that does not work on your Mac.
- **Mid/side and multiband racks** – three racks for mix bus and mastering with mid/side EQ, four-band dynamics, width,
  mono bass and a mono check. One uses only Live's own devices.
- **With Instrument** – a synth with a fitting preset, followed by the effects that sound is usually run through.
- **Stock Plugins** – 60 chains made only of Live's own devices. They need no extra plugin; nothing from Live is
  included in PlugShelf, the devices come from the Live on your Mac.
- **UAD Chains** – including the channel-strip presets of your own UA Console, if it is installed.
- **Try things out** – *Random chain* rolls another template, *Roll plugins* swaps the plugins for others of the same
  kind. A switch lets the dice
  take only favourites, the most used or the rarely used plugins. Lock what should stay, pick a plugin by hand, add modules, or go back.
- **Maker presets** – for a number of plugins (Arturia, Soundtoys, Eventide, Kontakt libraries, `.vstpreset` files)
  a chain can start from one of the maker's presets.

### Racks and macros

- **Load in Live / Save as Ableton rack** – turns the chain into a real Ableton rack (`.adg`) in your User Library, with
  starting values already set.
- **Macros with a plan** – the knobs the description talks about come first, numbered left to right in the order of the
  plugins. PlugShelf shows the same numbers and names as the rack in Live.
- **Paths side by side** – parallel compression and parallel buses as real parallel chains in the rack, each path with
  its level on a macro.
- **Auto Gain** – keeps the rack as loud as what goes in, in real time while you turn knobs, without latency and with its
  own macro to switch it on and off. PlugShelf brings a small VST3 plugin for this and
  sets it up at its start; restart Live once afterwards. It can be removed in Setup.
- **Left and right together** – where a plugin has separate knobs for both sides, one macro moves both.

Racks hold VST3 plugins and Live's own devices. A few plugins have hardly any knobs, so they get fewer macros.

### Health

- **Overview** – how many plugins of each format there are, how much space they use, and what Live has not scanned yet.
- **Clean up** – VST2 and AU copies of plugins that are also installed as VST3, AAX without Pro Tools, Intel-only and
  unusable plugins, all of a kind or one at a time. Files only ever go to the Trash, after a confirmation that lists them.
- **Standalone** – which plugins are also installed as a program of their own, how big these apps are, and a way to move single
  ones to the Trash.
- **UAD demos** – UAD updates install the whole catalogue again. PlugShelf asks UA Connect and the connected UAD
  hardware what you have a licence for, and offers only the rest. Licensed, free and unclear plugins stay, as do running
  demos; **Keep** takes a plugin off the list for good. UA Connect must be open and, for DSP plugins, the UAD
  hardware connected. The copies in the UAD Console app are a separate tick box.

### Kontakt

- **Libraries and presets** – your Kontakt libraries with their artwork, by sound category and vendor. Presets (`.vstpreset`)
  and Instrument Racks from a folder named `Kontakt Presets` load onto a new MIDI track with one click.
- **Preset builder** – helps to make a preset for every library that has none, in blocks of 15 tracks.

### Freq Charts (beta)

See and hear where sounds live between 20 Hz and 20 kHz.

- **Frequency map** – example curves of 27 instruments and voices, one at a time or laid over each other (pop song, rock
  band, techno, orchestra …). *Who is in whose way* names the ranges where two of them collide.
- **One row for each instrument** under the map: where it sounds, where it often makes trouble, and where several cover each
  other. Click a bar to hear it.
- **Eleven named ranges** – rumble, punch, warmth, mud, boxy, nasal, harsh, presence, sibilance, brilliance and air: what
  too much and too little of each sounds like, what helps, and, behind an (i), what each source says in Hz.
- **Hear it** – every range too loud, too quiet or on its own, with an EQ you can drag. Listen with the chosen instruments,
  pink or white noise, or your own file.
- **Real players** – the singers and acoustic instruments are [real recordings](web/sounds/CREDITS.md), the synthesizers
  are calculated. The curves are drawn from mixing literature, which the page names; they are examples, not measurements.
- **Ear training** – a quiz in three levels: find the range that was changed.

### Analysis (beta)

**Live Analyzer** shows every frequency of Live’s master in real time. 1920 filters run on the graphics chip instead of an FFT, so high
sounds appear at once and neighbouring bass notes stay apart. With energy and hold curves, stereo width by frequency, M/S and L/R,
loudness with its spread and a target, true peak, crest factor, correlation, a scope and a polar meter; put a style or one of your references behind it to compare.
**3D** puts every line on a plane of its own, one behind the other, and lets you turn, tilt and spread them with the mouse or a trackpad.
The **ⓘ** button explains how to read each part and what it is good for. **Layout** shows or hides every part, and the gaps between them can be dragged. It lies in the tab or floats over Live in its own
window, and listens while you see it. Needs macOS 14.2.

**Kick and bass over each other** – **+ Track** lays single tracks of Live into the picture, transparent and in their own colours, and
marks in red where one takes loudness away from another, after a published model of hearing. For this PlugShelf puts a small plugin of its own, *PlugShelf Track*, at the end
of the track; the sound goes through unchanged. It is installed with the first track, then Live has to be restarted once. A minute after you leave the analyzer
it is taken off the tracks again, once Live stands still, so that your set stays clean.
In the list below, every track can be shown, looked at alone, moved up or down and smoothed, and shows stereo, mid,
side, left, right, or two of them at once. With **Pick**, a click on a curve holds it as it is, with its strongest frequencies, while everything goes on; the master can be held as well.
Fader, mute and groups count, so every track is shown as loud as it is heard.

**Before and after** – the camera in a line keeps its average and its highest levels as a snapshot, a line of its own that is still
there after a restart. **Diff** in two lines shows how many dB one is louder than the other at every frequency: your mix now and
before, a track and the master, mid and side, or your mix and the style or reference you compare with. A click in the picture
marks the closest peak or dip with its frequency and level. Pinch, or hold ⌘ and scroll, to come closer; **Whole range** leads back.

**Song Analysis** listens to a song once from start to end and shows how it is built. Differences are not mistakes: they can be the
style of the song, and your ears decide.

**What it listens to**

- **Your own song** – from Live, an audio file or an input of the sound card. It gets a goal, findings and a rack.
- **A reference** – someone else's song from YouTube, an audio file or everything the Mac plays. It is not judged: save it as
  a profile and compare your own song with it.
- **Audio files** – drop one on the tab or choose it. It is measured within seconds, or while you hear it.
- **YouTube** – paste a link: the video plays in YouTube's own player and is measured as it is heard, or muted; nothing is
  downloaded. YouTube turns loud songs down, so take the balance from it rather than the loudness. Videos whose owner
  does not allow other players can be played in the browser instead.

**What it shows**

- **Loudness and peaks** – LUFS (integrated, short-term, loudness range) and true peak over the whole song.
- **Spectrum and stereo stage** – a live spectrum in 60 bands, and a stage with left and right, pitch and the last eight
  seconds. The stage shows frequency ranges at their place, not separated instruments; for a single element, solo its track.
- **3D waterfall** – the 60 bands of the spectrum with the last eight seconds behind them, in place of the stage.
- **Balance and dynamics** – the average of every range against what you compare with, and around it a band that shows how
  far each range moves between quiet and loud.
- **Sections** – intro, break, build-up and drop, with loudness and balance for each.
- **Correlation meter** – from −1 to +1, live and for every second, with a note on what gets lost in mono. Seconds
  below zero are marked on the timeline.
- **Key and tempo** – for example G minor, 115 BPM. With 91 tagged songs the key was right in about 6 of 10, and half of the
  misses were near relatives, so an unsure key comes with its alternative. The tempo is nearly always right for music with a
  beat.
- **Click a number** and its line or area lights up, with a sentence that explains it.

**What it is compared with**

- **Style** – radio, pop, hip-hop, techno and house, R&B, soul, jazz, rock, disco or folk. The slope of every style comes from
  a [study of 772 number-one hits](https://joshreiss.github.io/documents/2013/Pestana%20Ma%20Reiss%20-%20AES135.pdf), the
  amount of bass is an estimate.
- **Reference profiles** – save any measurement and show it half transparent behind your own song. The comparison, the tips
  and the rack then go by it.
- **Compressed sound** – YouTube is not judged above 14 kHz, and where a file has clearly lost its highs they are left out too.
  A reference made from such sound is taken loosely there.
- **Goals** – target lines, advice and bounce format for Spotify, Apple Music, YouTube, Instagram & TikTok, SoundCloud,
  TV, club and mastering. Where a service publishes no numbers, the page says so.

**What helps**

- **Findings** – what stands out, strongest first, each with a setting to try, fitting plugins you own and ready-made chains.
- **A rack from the findings** – a new rack with the values set and the important knobs on macros, from Live's devices, UAD
  or the makers you choose. *Rack from a song* in the Chains leads here.

**Together with GroovePilot**, PlugShelf reads the tracks and groups of your set and measures the ones you choose, one after the
other, each with what stands out and, where it helps, a small rack of Live's own devices. GroovePilot can also show a measured
sound and its EQ suggestion in Freq Charts. Only programs on this Mac can ask PlugShelf for its measurements.

Listening to Live, to a video or to the Mac needs macOS 14.2 or later. macOS asks for permission the first time. Only
measurements are kept, and none of them leave the Mac. YouTube is contacted only when you start a video.

### iPad and iPhone

- **Remote** – browse the library, Kontakt and the basic, famous and UAD chains on an iPad or iPhone in the same Wi-Fi
  and load them into Live. Off by default and paired with a 6-digit code; *Add to Home Screen* opens it like an app.
  The newer chains (instrument, stock, sound design …) are only in the Mac app so far.

### Updates

- **PlugShelf itself** – checks GitHub when it starts. If there is a new version you see a notice with **What’s new** and
  **Install & restart**; favourites, notes and pictures stay. The check can be switched off in Setup, where
  your version stands at the top.
- **What’s new** – after an update a window lists everything that has changed since the version you had before.
- **Your plugins** – Setup lists the installed versions by maker, with a link to each maker's updater or website. *Scan*
  looks for newer versions where makers publish them (FabFilter, Soundtoys, Sugar Bytes, Xfer).

### Bitwig Studio

An experimental script for Bitwig is in [`bitwig/`](bitwig/README.md). It is separate from the app and not yet tested in
Bitwig itself.

## Your data

Favourites, notes, pictures and what PlugShelf learns about use stay on your Mac, in `~/Library/Application Support/PlugShelf/`.
An update does not touch them. When you sort something into one of Live's Collections, PlugShelf changes Live's tag file in the
User Library (`Ableton Folder Info`) and keeps a copy of each file as it was, in `live-tags-before`.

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

Mouse ring, MIDI library, insights, and Stream Deck support.
