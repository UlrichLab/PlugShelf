# What is new in PlugShelf

Every version with its changes, newest first. The app shows the same text: after an update, and before one under
**What’s new**.

## 0.19.0 – 2026-12-31

### Chains
- **Builder:** the tab **Chain** is now the place to build a rack yourself. **Init** empties it, and the narrow strip with the plus adds a plugin, one after another. Your plugins stand there by category, and **Analog style** shows only models of known hardware.
- **Choose the macros yourself:** after a plugin is chosen, all its parameters are listed in groups such as bands, dynamics or level. The ones you click become macros of the rack, in that order, up to 16. **Choose macros** on a card changes them later.
- **Choose them in the picture:** above the list stands the plugin’s picture, and its knobs can be clicked. Point at a knob and the list shows what it is called, point at a name and the picture shows where it is. PlugShelf finds the places by turning the parameters once in the background. The outline follows the knob itself, and the number of its macro stands on it. Several at one place, such as the point of an EQ band or the parts of a drum machine that share their knobs, open a small menu. Where no knob is found, the picture stands there and you choose in the list.
- **Main controls first:** the largest knobs in the plugin’s picture stand at the top of the list, all other parameters below in their groups.
- **Rename by double-click:** the macros and the rack itself. The names stand in the rack in Live too. An empty name brings the first one back.
- A band that is switched off in an equalizer is switched on when you choose one of its parameters, so that the macro is heard.
- **Random chain** is still there and fills the Builder by chance. **Builder** below the list takes the shown chain over, and a rack you are building waits there while you look through the list.
- **List and Builder over Live’s browser:** the same two tabs stand there too, and the Builder with its pictures, knobs and macros fits into the narrow view. **Open in the Builder** in the menu of a chain takes it over without opening the window.
- Fixed: with a rack of your own waiting in the Builder, opening another chain there brought up your rack instead.

### Setup
- **Auto Gain comes with the update:** PlugShelf now sets up its small Auto Gain plugin when it starts, not only with the first rack. Restart Live once, then every new rack has it. If you have moved it to the Trash in Setup, it stays away until you load a rack with Auto Gain.
- **Get to know the plugins:** opens every VST3 plugin once in the background and notes its parameters, what they say about its job, and where they are in its picture. It starts by itself after an installation or an update, can be stopped, and goes on where it was. Plugins that surely work come first, and while Live is running it takes only one at a time. All of it stays on your Mac.
- **Skipped plugins:** one that does not open is skipped and noted. At the end PlugShelf names them and offers to try them once more while you are there to answer their messages. What still does not open is left alone until it is updated.
- **UAD plugins without their hardware** are not opened in the background: each of them would bring up the message that UAD plug-ins are disabled. They wait until an Apollo or UAD-2 is connected, and Setup says how many. The native UADx plugins are not affected.
- Fixed: pictures taken behind a locked screen came out empty and were marked as failed. PlugShelf now waits until it is unlocked.

### Analysis
- Fixed: the Live Analyzer’s own window could hang over the edge of the screen, so that the track list at its bottom was cut off. It now opens whole on the screen.

## 0.18.0 – 2026-12-31

### Library
- **Live’s Collections** stand in the sidebar with their names, colours and contents, also over Live’s browser. A click loads plugins, racks, presets and Max devices.
- **Sort into Live’s Collections from PlugShelf:** drag a tile onto one, or right-click › **Live Collections**. Live shows it a few seconds later, and what you sort in Live shows up here. This works for plugins and for Max devices in the User Library.
- **What a plugin really does** stands on its tile and in its details: limiter, gate, compressor, grain delay … Under an open category the sidebar lists these functions, and the search finds them.
- PlugShelf knows more than 500 plugins by name, also when the name says nothing. For others it looks at the plugin’s own knobs, when you open its details. **Function** in the details lets you set it yourself, and that always counts first.
- **Drag a plugin into the right category** in the sidebar, if it stands in the wrong one. PlugShelf then asks what it does, so that the chains know it too.
- **Drag a plugin onto a track in Live (beta)**, straight from its tile, for VST3 plugins and Max devices. Should Live not take one, a click loads it as before.
- **Delete a plugin** from the menu with the three dots: one format or all of them. The files go to the Trash after two confirmations.
- The buttons on a tile now stand at the top right, where they no longer cover the picture and the name.
- CLAP no longer shows up as a format to load, because Live cannot use it. The files still stand in a plugin’s details and under **Delete**.
- **Most used first** is the new order of the library. It counts what Live counts, together with what PlugShelf loads. You can still sort by name; PlugShelf remembers it.
- Fixed: without a complete plugin list from Live, many plugins stood under **Other** or in the wrong category, and one maker had several names.
- **Tile size over Live’s browser:** a slider below the tiles makes the pictures larger or smaller there too. It has its own setting, apart from the one of the window, and an enlarged tile still grows by the same factor.

### Chains
- **Plugins are offered by what they do:** a limiter is no longer suggested as a compressor, and a gate or de-esser stays with its kind.
- **Your most used plugins come first** when you exchange one, and the dice pick them more often.
- **What the dice take:** all plugins, your favourites, the most used or the rarely used ones. The switch stands beside **Roll plugins**.
- The search in that window finds functions too, such as **limiter**.
- **Filters open side by side:** sources, hardware, origin and genre now show their choices in groups across the width, instead of one long list to scroll. Hardware is sorted into compressors, preamps, EQs, tape, reverb and software.

### Analysis
- **3D view of the Live Analyzer:** the switch **2D / 3D** in the middle of the buttons puts every track, snapshot and the master on a plane of its own, one behind the other. Drag beside the curves to turn and tilt the picture, down to a look from underneath, click it and use the wheel to move the planes apart or closer, on a trackpad two fingers up and down for that and sideways to turn, double-click to go back to the standard view. Marks, Pick, Energy, Hold and Compare work there too.
- **Two kinds of zoom:** with the mouse in the spectrum, **Frequency zoom** below the curves shows a narrower range, in 2D and 3D. In 3D, **Picture** in the corner makes everything larger, as do two fingers moved apart; drag a curve to move the enlarged picture. **Depth** beside it sets the distance of the planes. 2D and 3D each keep their own view when you switch between them.
- **How to read it:** the ⓘ button at the right end of the Live Analyzer’s buttons explains every part: a small drawing with a legend says what every line, area and colour stands for, followed by how to read it and what it is good for.
- Fixed: in a narrow window the last buttons of the Live Analyzer were cut off. What has no room now stands in the **•••** menu.

### Health
- **Standalone:** a new tile lists the plugins that are on your Mac as a program of their own too, with their size. Each app can be moved to the Trash on its own, after two confirmations. PlugShelf tells you if a plugin lies inside its app.

### Setup
- **Allow it once, not after every update:** PlugShelf now has a signature of its own that stays the same, so macOS keeps your permissions. This version asks one last time. If PlugShelf is already on in the list under **Accessibility**, remove it there with **−** first.

## 0.17.1 – 2026-12-30

### Analysis
- **PlugShelf Track cleans up after itself:** a minute after you leave the Live Analyzer it is taken off all tracks, as soon as Live stands still, and also when PlugShelf quits. A set that was saved with it is cleaned the same way after it is opened. With **Keep listening in other tabs** it stays. **Take PlugShelf Track off all tracks** in the menu of **+ Track** does it at once, also in racks and where there are several on one track.
- A track that cannot be heard says why in the list, such as **Bass · group “Stems” is muted in Live**. Until now it just had no curve.
- Fixed: the curve of a white or grey track looked like the one of the master.
- Fixed: while Live was busy loading, another click on **+ Track** could put the plugin on a track several times.
- Fixed: the plugin could end up inside a rack, where PlugShelf did not see it.
- Fixed: Live’s picture could stand still for seconds with **+ Track**, because PlugShelf looked through Live’s whole plugin browser.

### Health
- **Intel only**, **AAX unused** and **Unusable** ask twice before they delete, like the other lists.

## 0.17.0 – 2026-12-29

### Chains
- **List and chain on one page:** the sources on the left, filters and rows on top, and the chosen chain below them with its pictures, settings, macros and dice. The tiles are smaller, so that both fit. The list is the first tab and opens when you click Chains; the tab **Chain** beside it shows one chain alone and larger.
- **The line between list and chain can be dragged** up and down, and the sources on the left can be hidden (button beside the tabs, ⌘⇧S). They are a menu then.
- **Your own racks look like every other chain:** the same tiles with pictures, the macros below, and a click on a plugin exchanges it for one that can take over its settings.
- **Your racks stand in the list with their own names**, and beside them the devices they hold.
- **Dice for your own racks:** one plugin or all of them. An equalizer only gives way to one that reaches all of its bands.
- **Random chain** picks from what the list shows: choose a source or a filter first, then roll.
- **Changed settings of a rack go on free macros from the start**, in a copy. The checkbox below the macros switches it off.
- Fixed: a rack showed its changed settings, but was loaded without macros for them.
- Fixed: PlugShelf’s own Auto Gain stood in your racks as a plugin that is not installed.
- Fixed: tape echoes were offered as saturation and as tape machines.

### Library
- **Max for Live** has its own entry in the sidebar: your devices from the User Library and the Packs, with a click into Live. Of several versions of a device the newest one counts.
- **Pictures of Max for Live devices**, there and in your own racks. PlugShelf draws them from the device files, Live is not needed. Devices that draw their face with a script keep a tile with their name.

### Health
- **Delete a single plugin:** every row of a list has its own button. The file goes to the Trash after two confirmations; they say which other formats stay and which plugins share the file.
- Fixed: the delete buttons for Intel-only, duplicate and unusable plugins did nothing.

### Over Live’s browser
- **PlugShelf starts with Live and opens over its browser** once its script is installed. Opened by hand it goes there too while Live’s browser is to be seen; without Live it opens as the normal window. Both can be switched off in Setup.
- **The chain list with its signal path**, and a random chain: two buttons beside the source.
- **A sidebar for the chains:** the button at the left below the search opens all sources and your own lists.
- **The script in Live is renewed by itself** after an update of PlugShelf; Live does not have to be restarted.
- **A very narrow browser** shows everything smaller instead of cutting buttons off.
- Fixed: back in the normal window, the list kept its narrow rows: a chain unfolded there stood on the page twice, and a Load button stuck out at the right.
- Fixed: opening Setup, or a chain in the window, switched the view over Live off for good.
- Fixed: without the Accessibility permission the width does not follow Live. The hint now comes back after an update, and also when Live has started PlugShelf.

### Analysis
- **The Live Analyzer comes first:** it is the left one of the two views, and the one you see when you open Analysis.
- **Pick a track in the Live Analyzer:** switch on **Pick** and click a curve. It is held as it is at that moment, nearly solid and with a white edge, and shows its strongest frequencies; all tracks stay in their place and go on. The master can be held beside tracks as well. A click beside it lets it go.
- **The red range now shows what the ear loses:** how much of a track’s loudness the others take away, after the published model of partial loudness (Moore, Glasberg and Baer 1997, ANSI S3.4-2007), over the last three seconds. The line below says which track is hidden by which, and where. A group no longer counts against the tracks in it.
- **Tracks are shown as loud as they are heard:** fader, mute and the groups above a track now count, in the curves, the loudness and the comparison. Panning and effects on a group do not count yet.
- **Calmer with many tracks:** from three tracks on, the dashed average is only drawn for the one under the mouse. The master beside tracks is a clearer line, and its field in the list has the colour it has in the picture.
- Fixed: with L/R and M/S the paler second curve covered the colour of the track.
- Fixed: the lines of tracks took on the colour of the track in front of them, and were stronger in the picture than in the list.
- Fixed: **+ Track** also works for tracks in a folded group. The group is opened for the moment of loading and folded again.
- Fixed: in Song Analysis, choosing own song or reference and the source did not work.

## 0.16.1 – 2026-12-29

### Chains
- **Your own racks are in the list:** every rack in Live’s User Library stands under **My racks**, no matter where it was built, with its devices, what lies on its macros and the values behind them. The list is read again whenever PlugShelf opens or comes to the front.
- **Changed settings are offered as macros:** PlugShelf finds what is not in its original position and names the free macros it would go on. **Changed settings on free macros** loads the rack that way, as a copy.
- **Exchange a device in a rack:** the new one takes over the settings and the macros. Your own rack file is never changed. Racks saved by Live 13 can be loaded, but not changed yet.
- **Another equalizer with the same settings:** gain, frequency and Q go to the bands that reach them. Only equalizers that can take all the bands are offered, and what one cannot meet exactly is said, like “300 Hz instead of 311 Hz”. This also holds for the racks from Song Analysis.
- **Rack from a song** leads from the chains to Song Analysis, which builds a rack with its values set.
- Fixed: on the Weiss EQ MP and similar equalizers one channel could stay at the plugin’s own frequency.

### Analysis
- **Live Set in Song Analysis:** together with GroovePilot, PlugShelf reads the tracks and groups of your set and measures the ones you choose, one after the other. Each gets its loudness, what stands out, and where it helps a small rack of Live’s own devices. **Keep as A to compare** shows what a change has done.
- **Sections:** a measured song is divided into intro, break, build-up and drop, with loudness and balance for each. In Live Set the sections come from your clips and locators, and each can be measured on its own.
- **A soloed track is recognized** by its name. What you choose under **What is it?** comes first.
- **The limiter gets as much gain as there is room:** up to the ceiling, and at most 2 dB beyond it. What is still missing is said, instead of asking the limiter for all of it.
- **The new rack for a whole song is shorter:** multiband, bus compressor and mid/side come only when the measurement gives a reason.

### Together with GroovePilot
- **A measured sound in Freq Charts:** GroovePilot can show how a track or the mix is now, and dashed over it what its EQ suggestion would make of it. The ranges it changes are marked. It lies over the map, everything else works as before; **Hide suggestion** takes it away.
- **One track alone in the Live Analyzer:** while GroovePilot listens to a track, the analyzer shows only this one. Afterwards Solo is as it was.
- GroovePilot can read what the Live Analyzer has measured. Only programs on this Mac can ask.

## 0.14.0 – 2026-12-26

### Analysis
- **Snapshots to compare before and after:** the camera in the line of the master or of a track keeps its Energy and Hold as a line of its own, dashed in the picture, with true peak and integrated loudness. Snapshots can be moved, smoothed and switched to one side like tracks, and they are still there after a restart. They replace the single snapshot under **Compare…**.
- **Difference of two curves:** press **Diff** in two lines, and the picture shows how many dB one is louder than the other at every frequency. One line alone is compared with the style or reference under **Compare…**, or, set to M/S or L/R, its mid with its side or its left with its right.
- **Your own marks:** a click in the picture marks the closest peak, or the closest dip, with frequency and level. The mark follows the curve; another click on it takes it away.
- **Crest factor:** how far the peaks of the last three seconds stand above their RMS, below the levels. The harder a limiter works, the smaller it gets.
- **Zooming only on purpose:** scrolling over the picture no longer changes the range of frequencies. Pinch with two fingers, or hold ⌘ and scroll, to come closer. **Whole range** in the corner of the picture leads back, as a double-click does.
- Fixed: **your own references** behind the curves were drawn wrongly, almost as a flat line. Now they lie where they belong, like the styles.
- Fixed: **a pause stands still.** With tracks in the list, the picture flickered while Live was stopped. Now the meters fall to zero and stay there; what has been measured stays: Energy, Hold, true peak, integrated and range.
- **Mid, side, left or right for every track:** a button in each line of the list says what its curve shows: Stereo, Mid, Side, Left, Right, or M/S and L/R as two curves at once, the second one paler. The buttons above the picture set all curves together.
- **Marked frequencies follow the music:** the dots with numbers now lie on the moving curve and show what stands out at this moment, no longer the average. Under the three dots, **Mark peaks** goes back to the average or switches them off.
- Fixed: **Stereo by frequency** now turns red at every frequency where left and right cancel each other out in mono. Before, that looked like any other wide sound; only a wide bass was red.
- **Overlap** of a track that shows only one side is measured with that side.
- **Overlap and marked frequencies in a pause** are only shown while Energy is on, because they come from that average.

## 0.13.1 – 2026-12-25

### Setup
- **What’s new shows everything:** the button in Setup lists all that has come since the version you had before your last update, not only the newest one. Earlier versions stand open below it, so nothing has to be unfolded.

## 0.13.0 – 2026-12-25

### Analysis
- **Tracks over each other:** **+ Track** under the Live Analyzer lays single tracks of Live, such as kick and bass, transparently over each other, each in its own colour from Live. Where two of them are strong at the same frequency a red line appears, and the range is written below in Hz. Live’s master stays as a thin line.
- **A list under the picture:** the master and your tracks with level and loudness. Show or hide each one, look at one alone, move its curve up or down in the picture, take it off again. **Smooth** makes each curve as calm as you like, up to an octave. Up to eight tracks at once.
- **PlugShelf Track:** a small plugin that comes with the app and is installed with the first track; Live has to be restarted once then. PlugShelf puts it at the end of the track you choose. The sound goes through unchanged and without delay.
- **Loudness at a glance:** momentary, short term, integrated and range as bars with large numbers. Beside the first two stands how often every loudness came up, counted a hundred times a second in steps of a tenth of an LU. Above the target, −14 LUFS at the start, it turns red. The scale fits the music; target and scale are behind the three dots.
- **Finer meters:** the stereo picture has 240 ranges instead of 60, a dashed edge for the average, and names the place and width of a frequency under the mouse. Red there means one thing: a bass that is too wide. Levels show true peak and RMS for each side. Balance joins correlation, both with their number and where they have been in the last three seconds. The scope draws four times as much sound.
- **Polar meter:** how much sound comes from every direction of the stereo picture, from −48 dB in the middle of the circle to 0 dB at its edge. Up is the middle, left and right are the sides, below is what cancels out in mono. A pale line keeps the highest peaks since Clear. Switch it on in **Layout**.
- **Your own layout:** **Layout** shows or hides every part, from the frequencies to the track list. Drag the gaps between the parts to make them wider or narrower, double-click one to put it back. In a narrow view, levels and loudness lie below the curves.
- **Lighter:** numbers, scope and loudness shapes are drawn by the graphics chip as well, and the calculating is left to the efficient cores, so more is left for your instruments. Docked over Live's browser, PlugShelf also needs less while the analyzer is closed.
- **Cleaner curves:** lines are equally thick everywhere, and the dashes of Energy keep their length on steep flanks instead of blurring.
- **It simply listens:** no Start, no Stop. The Live Analyzer runs while you see it and stops when you go to another tab. **Keep listening in other tabs** is behind the three dots.

### Chains
- **With Live 13 running**, chains with Ableton’s own devices can now be built too, as long as Live 12 is installed as well: PlugShelf takes the devices from there.

### Setup
- **Starts with Live:** if you like, Live opens PlugShelf in the background. The switch is in Setup, under Ableton Live. Nothing extra runs for it: the script that is in Live anyway does it.

### Design
- **Over Live’s browser at once:** PlugShelf used to appear up to half a second after ⌥⌘B. Now Live says when its browser opens, so PlugShelf no longer waits for its next look.

## 0.12.0 – 2026-12-25

### Analysis
- **Live Analyzer:** the Analysis tab now has two halves, Song Analysis and Live Analyzer. The new one shows every frequency of Live’s master in real time, in the normal window and over Live’s browser; **Own window** lets it float over Live. It does not use an FFT: 1920 filters, 192 in every octave, run side by side on the graphics chip. High sounds appear at once, and neighbouring bass notes are two peaks.
- **Energy and Hold:** the dashed curve shows where the most sound is over time, the solid one the highest level of every frequency. The frequencies that stand out carry their number.
- **Compare:** put a style, one of your saved references or a snapshot of your own mix behind the curves.
- **Stereo, M/S or L/R**, stereo width by frequency, loudness (integrated, short, momentary, range), true peak, levels, correlation and a scope. Scroll to zoom, drag to move, point to read frequency, note and level.
- **Always on:** an option. The analyzer then listens by itself as long as PlugShelf runs and connects again when Live restarts. Without it, it listens only after **Start**. In a pause it calculates nothing. Needs macOS 14.2.

## 0.11.1 – 2026-12-25

### Chains
- **By name or by purpose, now in the normal window too:** the switch stands above the chain list. By purpose, every row starts with what the chain does to the sound, sorted by its main use, from cleaning up and glue to space and loudness. Both views remember the same choice.

## 0.11.0 – 2026-12-25

### Design
- **PlugShelf over Live’s browser:** the button **In Live** at the top puts PlugShelf exactly over Live’s own browser, narrow, with pictures, categories, search, chains and Analysis. It moves and resizes with Live’s window, stays when you change to another app, and goes when Live or its browser is closed. The button at the top right brings the normal window back; ⌃⌥B does both.
- **Live’s own browser is one click away:** **Live** at the top hides PlugShelf when you need samples or clips. The small orange button in the browser’s search line, or ⌃⌥B, brings it back.
- **Live’s colours everywhere:** the normal window, the search inside Live and the narrow view now wear Live’s neutral greys and its orange. Over Live’s browser, buttons, menus and fields also have its flat, square shape.
- With two versions of Live open at the same time, PlugShelf stays with the one that loads the plugins: the one started first.

### Library
- **In the narrow view** a click loads a plugin onto the selected track. With **Double-click to load** switched on, a click enlarges the tile as in the window, and a double-click loads.
- **What a plugin does:** in the narrow view, point at the three dots of a tile to read what it is good for, with typical settings where they are known.

### Chains
- **Made for the narrow view:** a click opens a chain where it stands, with its plugins as pictures and the rack’s macros as knobs. The arrow at the end of a row, or a double-click, loads it.
- **What a chain is for:** the line under the name says what the chain does to the sound. Point at a chain to read its whole text and its plugins in order.
- **By purpose:** a switch under Filter turns the list around. What a chain does stands on top, sorted by its main use, from cleaning up and glue to space and loudness.
- Fixed: **Auto Gain in a downloaded PlugShelf:** the small plugin kept macOS’s “from the internet” mark, which can stop Live from opening it. If Auto Gain never worked for you, click **Update** next to it in Setup or load a rack, then restart Live once.

### Analysis
- **Next to Chains in the narrow view:** two clicks say whose song it is and where it plays, then there is one big Start button. Afterwards everything that stands out is one line, and a click opens what helps.

### Setup
- **View:** a new line chooses between the normal window and the view over Live’s browser, and switches the shortcut on or off.
- **Accessibility:** to match the width of Live’s browser, PlugShelf needs your OK. A small window at the start leads to the right switch and closes by itself. Without it, drag the edges once and PlugShelf remembers them.
- The script for Live has a new version. Update it in Setup.

## 0.10.2 – 2026-12-24

### Chains
- Fixed: **Auto Gain was missing from new racks** on a Mac with two versions of Live, for example Live 12 and the Live 13 beta. PlugShelf looked in the plugin list of the wrong one.
- **Auto Gain works in real time:** the level now follows at once while you turn a cutoff, resonance or drive, or use random. Before, it looked back about four seconds and lagged behind. It turns up by at most 18 dB. To get it, load a rack or click **Update** next to Auto Gain in Setup, then restart Live once. Racks that already have Auto Gain use it too.
- If Live has not found Auto Gain yet, the macro view and the message after loading say so.

### Setup
- **The shortcut for the search inside Ableton Live** (⌃⌥P) now stands in a line of its own at the top of Setup, key by key, and says whether it is active.
- **What the search offers:** a new tile decides what the search inside Live shows: plugins, Live’s own devices, chains, or any mix of them. It can be narrowed to favourites, a collection, instruments or effects, My Chains, a list or an area such as Vocals, and it sets what appears before you type.
- Fixed: after a slow start the shortcut was sometimes not registered, so nothing opened in Live.

## 0.10.1 – 2026-12-24

### Freq Charts
- **The map is flat again:** the 3D layers moved the curves away from the frequency scale. Every curve now sits exactly where it sounds.
- **The grid runs up to the ranges:** lines show where Punch, Warmth, Boxy and the others begin and end. The chosen range is marked all the way down.
- **Clearer rows under the map:** one row for each instrument, the lowest first, with its name in front and words in the bars. Trouble spots are dashed instead of red, and a row of its own shows where instruments cover each other.
- **More to look out for:** 36 more ranges for the instruments and voices, such as rumble, ring, fret and bow noise, damper noise and brass that turns shrill. They come from Sound On Sound, iZotope, Sonarworks, Audient and the guides used before.
- **A calmer lower half:** the instruments stand in six groups right under the map, the texts are larger and shorter. Click a name in the rows, or choose it in its card, to read more about it.
- **Sources behind the (i):** a small window shows which guide names which number.
- Fixed: the name *Brilliance* is no longer cut off in a normal window.

## 0.10.0 – 2026-12-24

### Chains
- **97 new chains from interviews with the engineers** who made the records: vocals, drums, bass, guitars, keys, sends, mix bus and mastering, from pop and hip-hop to dub and techno. Each names its source and says which figures come from the interview and where the order was not told.
- **Four famous chains rewritten** after what the engineers said: *Take Care*, *Get Lucky*, *Sorry* and the mastering chain of Luca Pretolesi. *Blonde* is gone: nothing confirmed it, and it was the same as another chain.
- **More figures from the interviews** in about 25 chains that were already there, and one order put right.
- **Closer stand-ins:** plugins you do not own are replaced more precisely, for example gates, bus compressors and active EQs.

### Freq Charts
- **3D layers:** pull the instruments apart in depth, with a slider for how far. They are on from the start; *3D layers* switches back to the flat view. Click a curve to bring it to the front; the mouse shows the same frequency on every layer.

### Analysis
- **Clearer start in three steps:** first choose *My own song* or *A reference*, then where it comes from, then where it should go. Each choice only shows the sources that fit, and the inputs of the sound card have their own list.
- **Drop a song on the tab:** an audio file is measured within seconds, without playing it. A click on the field opens the file window.
- **Mute a YouTube video:** a box keeps it from the speakers while it is measured. It still takes as long as the video.
- **References are no longer judged:** a finished song by someone else gets no loudness target and no advice. Save it as a profile and compare your own song with it.
- **3D waterfall:** the spectrum in 60 bands with the last eight seconds behind it, live and for any second of the finished song. A link above the stereo stage switches to it.
- **Phase problems over time:** the Correlation tile counts the seconds in which left and right work against each other. They are marked violet under the loudness curve, and a click on the tile leads to the lowest one.
- **Clearer dynamics:** the band from quiet to loud moments always fits into the picture, and what the codec cut away is no longer judged.

### Setup
- **Your version at the top:** Setup now shows which version of PlugShelf you have, and whether a newer one is out.

### Stability
- A right-click on the page no longer opens a menu with *Reload* and *Inspect Element*. Copy and paste in text fields still work.

## 0.9.0 – 2026-12-24

### Chains
- **Paths side by side:** racks can now have several chains in parallel, each with its own level on a macro. *+ Path* does this with any chain.
- **20 chains with parallel processing now have real paths,** among them Michael Brauer's four buses, Coldplay, Muse and Vampire Weekend. Three are new: New York Drums, Vocal Layers, and Centre, Width and Space.
- **Find a chain by describing it:** type the sound you want in English or German, e.g. "warm lead vocal with tape" or "fette Techno-Kick ohne Hall". The search runs on your Mac; nothing is sent anywhere.
- **My Chains:** save a chain with your plugins, presets and settings. The knob positions of the rack in Live can be taken over.
- **Share chains as a file:** send a `.plugshelf` file to a friend, open one with a double-click or drop it on the window. Plugins missing there are replaced by the closest kind.
- **Auto Gain:** racks stay as loud as what goes in, so you compare the sound and not the volume. It has its own macro and adds no latency. Mastering chains start with it off, return chains have none, and it can be switched off for all racks.
- PlugShelf installs its small Auto Gain plugin with the first rack. Racks have it after Live has been restarted once.

### Library
- **Search strip over Live:** ⌃⌥P opens a slim search in any app. Type, press Return, and the plugin or chain is on the selected track. The shortcut can be changed or switched off in Setup.

### Setup
- New boxes for the search strip and for the Auto Gain plugin, which can also be moved to the Trash there.

### Freq Charts
- **New tab, still in its beta phase:** see and hear where sounds live.
- **Frequency map:** ranges such as mud, presence and air, with instruments laid over each other. Every range can be heard too loud, too quiet or on its own, with instruments, noise or your own file.
- **Real voices and instruments:** the listening examples are recordings of singers and players; only the synthesizers are calculated.
- **Ear training** in three levels.

### Analysis
- **New tab, still in its beta phase:** let PlugShelf listen to a song and compare it.
- **Song Analysis** from Live, a sound card or an audio file: loudness, true peak, dynamics, presence, stereo and resonances. Only the measurements are kept, never the sound.
- **YouTube:** paste a link, the video plays in the window and is measured from start to end. Nothing is downloaded.
- **Reference profiles:** save any measurement and lay it half transparent behind your own song with one click. Balance, tips and rack then go by it.
- **Style:** choose where the song should go – radio, pop, hip-hop, techno and house, soul, jazz and more – and it is compared with that.
- **Dynamics in the balance:** a band around the curve shows how far every range moves between quiet and loud.
- **Key and tempo** are recognised, for example G minor, 115 BPM. The key is an estimate.
- **Correlation meter** from −1 to +1, live and for every second of the song.
- **Compressed sound** such as YouTube or MP3 is not judged where it has lost its highs, and a reference made from it is taken loosely there.
- **Live picture:** the spectrum in 60 bands on a grid, and a stage that shows each range between left and right with the last eight seconds behind it.
- **Click a number** and its line or area lights up in the picture, with a sentence that explains it.
- **Where is it going?** Choose Spotify, Apple Music, YouTube, Instagram & TikTok, SoundCloud, TV, club or a mastering engineer. Lines and advice follow, with the format to bounce in and the sources.
- **What is weak and what helps:** each finding comes with a setting, fitting plugins and ready-made chains.
- **A rack for your song:** PlugShelf builds a new one from the findings, with the values set and the important knobs on macros. Choose Live's own devices, UAD, another maker or all your plugins.

## 0.8.0 – 2026-12-24

### Chains
- **Three choices from top to bottom:** the genre, what the chain is for, and the collection. All three work together, e.g. Techno, Drums and Stock Plugins.
- **Every number fits what you have chosen.** Collections are Famous, Stock Plugins, UAD (with your UA Console presets) and your favourites.
- **With Instrument** stands right next to *Everything*: all chains that bring their own synth, organ or shaker instrument.
- **16 genres instead of 6,** among them Rock & Metal, Country & Folk, House & Disco, Drum & Bass, Ambient & Film, Synthwave and Reggae & Dub.
- **A genre needs a reason:** the chain or its source names the style, or the chain was made for one production. All others are under *All-round*.
- **Three new racks for mix bus and mastering:** mid/side EQ, four-band dynamics, width, mono bass and a mono check, all on 16 macros. One of them needs only Live's own devices.
- **Mid/side and band settings now do something.** On the Weiss EQs, Pro-Q, bx_digital V3, Pro-MB and Weiss DS5 the bands a chain names are switched on at the right frequency and on the right channel.
- **When a plugin is missing, the closest kind takes over:** another FET compressor for an 1176, another passive EQ for a Pultec, another plate for a plate.
- **Clean and mid/side EQs use the newest Pro-Q you have.** Live's EQ Eight steps in for mid/side when nothing else can do it.
- **Plugins that do not open are replaced too,** for example after a crash or without a licence. PlugShelf checks every plugin before it writes the rack, and tells you what it swapped.
- **Does not work here:** mark a plugin yourself, for example when its demo has run out. Chains then use the next choice. *Use again* brings it back.
- **First, second and third choice:** click a plugin in a chain to see the best replacements in order.
- Fixed: a plugin that failed once is no longer left out of chains for ever. It is tried again after three days.
- Fixed: plugins that offer Live only MIDI controllers no longer get macros without effect.

### Library
- Fixed: an enlarged tile no longer leaves the Favourites view looking empty, and a click on the star no longer rebuilds all tiles.
- Fixed: *Show in Finder* no longer appears for Live's own devices, which have no file.
- Fixed: a click on a tile's button is no longer taken for a drag.

### Setup
- **What's new** opens this list any time. In the update notice it shows the list before you install.
- Fixed: Setup opens with far less work for the Mac when you have many Kontakt presets.

### Design
- **After an update a window lists what has changed,** sorted by the part of the app – everything since the version you had, also when you skipped a few.
- Fixed: the enlarged tile stays inside a narrower window.

### Stability
- Changes made quickly one after the other, or just before quitting, are saved. If saving fails, PlugShelf tries again and says so.
- An unreadable settings file is replaced by the last daily backup instead of starting empty.
- The window loads again by itself if macOS ends the page.
- A search rule that macOS 13.0 to 13.2 cannot read, and that could stop the Chains view there, is gone.

## 0.7.0 – 2026-12-23

### Chains
- **175 new chains, 712 in total.** 133 of them follow published interviews and articles about engineers and records, 34 are made only of Live's own devices, 8 start from Ozone 12 presets. Chains that were nearly the same as an existing one were left out.
- **Documented chains name their source.** The newest 71 also say which values come from the interview, whether the order of the plugins is known, and which values are PlugShelf's own.
- 19 older chains corrected after checking them against their sources.
- **Chains → List** shows every chain in one table: sorted by signal source, with the plugins it would load on your Mac and the details beside it.
- Filter by hardware, origin, genre, *fully covered by your plugins* or *with starting values*; mark favourites and collect chains in your own lists.
- **FabFilter Pro-Q 3, Pro-Q 4 and Pro-MB:** the bands a chain needs are switched on with the right shape and frequency. Before, only knobs such as Output were on macros.
- **EQs that start switched off** (for example UAD Neve 1084 and 88RS) are switched on.
- **Reverbs and echoes without a mix knob** get their effect level on a macro. On a send, only the first reverb or echo is fully wet.
- Starting values are now set correctly on native UADx plugins.

### Health
- If the check finds no UAD hardware, PlugShelf says so and asks you to connect it. Nothing is changed.

## 0.6.0 – 2026-12-16

### Chains
- **25 new chains made only of Live's own devices** – mastering, mix bus, vocals, drums, bass, instruments, sends and effects. They need no extra plugin. Three of them are rebuilt after well-known Ableton racks; the source is named in the chain.
- The devices come from the Live installed on your Mac, so only devices of your Live edition are used.
- Every chain can now hold Live's own devices: click a plugin in a chain to pick one.
- **Numbered left to right**, in the order of the plugins – in PlugShelf and in the rack in Live.
- Each plugin card shows its macros larger, with number, colour and the same name as in the rack. A small picture of the rack's macro view sits below the chain.
- **Plugins with separate left and right knobs: one macro now moves both sides.** Knobs set differently on purpose, such as the two times of a delay, stay separate.
- If a described knob has no macro, PlugShelf now says why.

### Health
- **Health → UAD demos** asks UA Connect and the connected UAD hardware which plugins you have no licence for, lists them and moves them to the Trash after two confirmations. Licensed, free, running-demo and unclear plugins stay. *Keep* takes a plugin out of the list for good.

### Design
- Health, Setup and Chains use the full window; Health has one overview instead of several lists. Famous chains show the original signal path. Messages stay longer and are shown in full.

## 0.5.1 – 2026-11-27

### Chains
- **What the description says to set goes on macros first** – high-pass, attack, release, drive, decay, feedback, delay time and so on. PlugShelf now recognises many more of the names makers give these knobs (“Wet/Dry Mix”, “Intensity”, “Repeat Rate”, “Comp Thr” …) and also uses the stepped attack, release and ratio switches of vintage units – never mode switches.
- **At least 8 macros per rack, at least 2 per plugin, 6 for a synth** (Live allows 16 per rack). Checked against all 629 chains: about 11 macros per rack on average; 76 % of the settings the descriptions mention are on a macro – the rest are knobs the chosen plugin does not have.
- **The guide below each chain lists the macros** every plugin gets, and names the described knobs a plugin does not have.
- Chains only pick VST3 plugins – Live's own devices cannot go into a rack and were left without macros.
- Plugins that crash or refuse to open (licence, invalid signature) are remembered and no longer picked.
- Macro planning runs one request at a time.

## 0.5.0 – 2026-11-27

### Chains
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

### Setup
- Version 11 adds loading presets from Live's own library. PlugShelf shows **Update script** in Setup – click it once.

## 0.4.0 – 2026-11-26

### Library
- **About → The original:** plugins that model classic hardware (1176, LA-2A, Pultec EQP-1A, Fairchild 670, SSL G bus compressor, Neve 1073, EMT 140, Space Echo, Dimension D, Minimoog, MS-20 and more) show the original's specs and typical use, plus every other plugin in your library modelled on the same unit – one click opens it.
- Teletronix LA-2A family (LA-2, Gray, Silver, LA-2A): attack/release and typical use.
- Plugin pictures: VST3 plugins are activated before their editor opens, so UADx editors are captured sharply.

### Health
- AU tile and AU list; new **Delete … AUs (VST3 exists already)**; the VST2 button now reads **Delete … VST2 (VST3 exists already)**. Both ask twice before moving files to the Trash.
- Slimmer tiles in one row, shorter header, no check mark on the tab.

## 0.3.1 – 2026-11-26

### Health
- The clean-up buttons now read **Delete …** (unusable, Intel-only, AAX, redundant VST2). They still move plugins to the Trash after a confirmation.

## 0.3.0 – 2026-11-26

### Library
- **Stock plugins** – Live's own devices in the library (*Stock Plugins*, or mixed in with *+ Stock Plugins*); *Snap* takes their pictures in an empty Live set.
- **Plugin details** – short descriptions with what stands out and typical settings; notes above the file list.
- **Categories** – a plugin can be in several categories; add your own with **+**.
- **Double-click mode** – a click enlarges the tile and shows details, a double-click loads.
- **User Library racks** in the sidebar, with their devices and macro mappings.

### Health
- Lists per format; move VST2 duplicates, AAX, unusable or Intel-only plugins to the Trash after a confirmation.

### Setup
- **Plugin versions** (Setup) – installed versions by maker with links to the maker's updater app or website; *Scan* finds newer versions for FabFilter, Soundtoys, Sugar Bytes and Xfer.
- **App updates** – PlugShelf checks GitHub at start and can install a new release and restart.

### Design
- Faster scrolling: pictures stored as JPEG (max 1000 px) with small cached tiles; sticky title bar, collapsible sidebar, movable window.

## 0.2.0 – 2026-11-21

### Chains
- **UA Console presets** as chains under *UAD Chains*.

### Kontakt
- **Kontakt Libraries** – every library from Kontakt's database with NI artwork, grouped by sound category, filterable by vendor.
- **Kontakt Presets** – Kontakt `.vstpreset` files and Instrument Racks saved in a `Kontakt Presets` folder; filter All / Presets / Racks. One click puts the instrument on a new MIDI track.
- **Kontakt preset builder** – creates presets for libraries in blocks of MIDI tracks.

### iPad & iPhone
- **iPad / iPhone remote** – browse the library and chains on an iPad or iPhone in the same Wi-Fi and load them into Live. Off by default, pairing with a 6-digit code; "Add to Home Screen" opens it like an app.

### Design
- The window can be moved by its top bar again; double-click zooms.

## 0.1.0 – 2026-11-20

### Library
- **Plugin library** with pictures, search, favourites and collections; a click loads a plugin onto Live's selected track.
- Only formats that run on the Mac and that Live accepts are offered.

### Chains
- **Chains** with two randomizers (*New chain*, *Roll plugins*) and the first 100 Famous Chains.
- **Ableton racks** with named macros, saved from a chain or loaded straight into Live.
