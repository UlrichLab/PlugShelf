# PlugShelf - the commands the app sends to Live. Re-read on {"op": "reload"}.
#
#   {"op": "ping"}
#   {"op": "load", "name": "Pro-Q 3", "format": "VST3", "vendor": "FabFilter"}
#   {"op": "rack", "items": [{"name": ..., "format": ..., "vendor": ...}, ...]}
#   {"op": "load_preset", "folder": "PlugShelf", "name": "Vocal Chain"}   a rack PlugShelf saved
#   {"op": "load_user", "folder": "Kontakt Presets", "name": "X.vstpreset"}  any file in the User Library
#   {"op": "load_core", "root": "drums", "name": "Percussion Core Kit"}  a preset from Live's own library
#   {"op": "load_collection", "collection": "Mix", "n": 2, "name": "X.adg"}   anything in one of the seven Collections
#   {"op": "kontakt_block", "tracks": ["KP · Lib - Instr", ...]}  MIDI tracks with Kontakt 8, for the preset builder
#   {"op": "kontakt_clear", "prefix": "KP · "}   deletes those tracks again
#   {"op": "browser", "show": true}                                      is Live's browser open; opens it on request
#   {"op": "inspect"}                                                    what is on the selected track
#   {"op": "track_list", "from": 0}                                      every track that has sound, a page at a time
#   {"op": "track_senders"}                                              the tracks with "PlugShelf Track" on them
#   {"op": "track_gains"}                                                what fader, mute and groups leave of them
#   {"op": "track_add", "id": ...}, then "track_settle"; "track_remove"  puts it at the end of a track, takes it off again
#   {"op": "track_clear"}                                                takes it off all tracks
#   {"op": "test_track", "action": "create" | "delete", ...}             scratch track for testing

import time

VERSION = "18"


def wake(folder):
    """Live has just started: open PlugShelf in the background, if the user wants that (the file is written by PlugShelf's Setup)."""
    import os
    import shlex
    import socket
    try:
        with open(os.path.join(folder, "start-with-live"), encoding="utf-8") as f:
            app = f.read().strip()
    except OSError:
        return False
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.settimeout(0.2)
    try:
        s.connect(("127.0.0.1", 47900))
        return False                                  # it runs already
    except OSError:
        pass
    finally:
        s.close()
    which = "-a " + shlex.quote(app) if app and os.path.isdir(app) else "-b local.plugshelf.app"
    os.system("/usr/bin/open -g %s --args --with-live >/dev/null 2>&1 &" % which)
    return True

# Folder names Live uses for each plugin format in its browser.
FORMAT_FOLDERS = {
    "VST3": ("vst3",),
    "VST": ("vst", "vst2", "vst plug-ins"),
    "AU": ("audio units", "audiounits", "au", "components"),
    "CLAP": ("clap",),
}


def _nfc(s):
    import unicodedata
    try:
        return unicodedata.normalize("NFC", s or "")
    except Exception:
        return s or ""


def _norm(s):
    return "".join(ch for ch in s.lower() if ch.isalnum())


def handle(cs, cmd):
    op = cmd.get("op")
    app = cs.application()
    if op == "ping":
        import os
        return {"ok": True, "pid": os.getpid(), "msg": "Live %d.%d" % (app.get_major_version(), app.get_minor_version()), "version": VERSION}
    if op == "reindex":
        cs.index = None
        return {"ok": True, "msg": "index cleared"}
    track = cs.song().view.selected_track
    if op == "load":
        item = find_plugin(cs, cmd.get("name"), cmd.get("format"), cmd.get("vendor"))
        if item is not None and cmd.get("instrument"):
            track = free_instrument_track(cs, track)
        if item is None:
            return {"ok": False, "msg": "Live does not list %s (%s). Rescan under Settings > Plug-Ins in Live."
                    % (cmd.get("name"), cmd.get("format"))}
        cs.queue.append(item)
        return {"ok": True, "msg": "%s → %s" % (item.name, track.name)}
    if op == "rack":
        items, missing = [], []
        for it in cmd.get("items", []):
            found = find_plugin(cs, it.get("name"), it.get("format"), it.get("vendor"))
            if found is None:
                missing.append(it.get("name") or "?")
            else:
                items.append(found)
        if not items:
            return {"ok": False, "msg": "Live lists none of these plugins: %s" % ", ".join(missing)}
        cs.queue.extend(items)
        msg = "%d Plugins → %s" % (len(items), track.name)
        if missing:
            msg += " (not found: %s)" % ", ".join(missing)
        return {"ok": True, "msg": msg}
    if op == "shot_track":
        return shot_track(cs, cmd)
    if op == "shot_info":
        return shot_info(cs)
    if op == "shot_empty":
        t = cs.song().view.selected_track
        if t.name != SHOT_TRACK:
            return {"ok": False, "msg": "not the capture track"}
        for i in range(len(t.devices) - 1, -1, -1):
            t.delete_device(i)
        return {"ok": True}
    if op == "shot_clear":
        return shot_clear(cs, cmd)
    if op == "list_stock":
        return {"ok": True, "devices": stock_devices(cs)}
    if op == "load_stock":
        item = find_stock(cs, cmd.get("name", ""), cmd.get("kind", "fx"))
        if item is None:
            return {"ok": False, "msg": "Live does not list %s" % cmd.get("name")}
        if cmd.get("kind") == "inst":
            track = free_instrument_track(cs, track)
        cs.queue.append(item)
        return {"ok": True, "msg": "%s → %s" % (item.name, track.name)}
    if op == "load_preset":
        item = find_preset(cs, cmd.get("folder", "PlugShelf"), cmd.get("name", ""))
        if item is None:
            return {"ok": False, "retry": True, "msg": "Live does not show the rack in its browser yet"}
        cs.queue.append(item)
        return {"ok": True, "msg": "%s → %s" % (cmd.get("name"), track.name)}
    if op == "load_core":
        item = find_core_item(cs, cmd.get("root", "drums"), cmd.get("name", ""))
        if item is None:
            return {"ok": False, "msg": "%s is not in Live's library" % cmd.get("name")}
        if cmd.get("instrument"):
            track = free_instrument_track(cs, track)
        cs.queue.append(item)
        return {"ok": True, "msg": "%s → %s" % (item.name, track.name)}
    if op == "find_user":
        item = find_user_item(cs, cmd.get("folder", ""), cmd.get("name", ""))
        if item is None:
            return {"ok": False, "msg": "not found"}
        return {"ok": True, "name": item.name, "uri": getattr(item, "uri", ""), "loadable": item.is_loadable, "device": item.is_device}
    if op == "load_user":
        item = find_user_item(cs, cmd.get("folder", ""), cmd.get("name", ""))
        if item is None:
            return {"ok": False, "msg": "Live does not show %s in the User Library yet" % cmd.get("name")}
        if cmd.get("instrument"):
            track = free_instrument_track(cs, track)
        cs.queue.append(item)
        return {"ok": True, "msg": "%s → %s" % (item.name, track.name)}
    if op == "load_collection":
        item = find_collection_item(cs, cmd.get("collection", ""), int(cmd.get("n", 0)), cmd.get("name", ""))
        if item is None:
            return {"ok": False, "msg": "Live does not show %s in this collection" % cmd.get("name")}
        if cmd.get("instrument"):
            track = free_instrument_track(cs, track)
        cs.queue.append(item)
        return {"ok": True, "msg": "%s → %s" % (item.name, track.name)}
    if op == "kontakt_block":
        return kontakt_block(cs, cmd.get("tracks", []))
    if op == "kontakt_clear":
        return kontakt_clear(cs, cmd.get("prefix", "KP · "))
    if op == "browser":
        if cmd.get("show") and not app.view.is_view_visible("Browser"):
            app.view.show_view("Browser")
        return {"ok": True, "open": bool(app.view.is_view_visible("Browser"))}
    if op == "rescan_browser":
        return {"ok": True, "msg": "ok"}
    if op == "test_track":
        return test_track(cs, cmd)
    if op == "track_list":
        return track_list(cs, int(cmd.get("from", 0)))
    if op == "track_senders":
        return {"ok": True, "tracks": track_senders(cs)}
    if op == "track_gains":
        return {"ok": True, "gains": track_gains(cs)}
    if op == "track_add":
        return track_add(cs, cmd.get("id"))
    if op == "track_settle":
        return track_settle(cs, cmd.get("id"), cmd.get("last", True))
    if op == "track_clear":
        return track_clear(cs, cmd.get("now", False), cmd.get("deep", True))
    if op == "track_remove":
        return track_remove(cs, cmd.get("id"))
    if op == "inspect":
        return {"ok": True, "track": track.name, "devices": [describe(d) for d in track.devices]}
    return {"ok": False, "msg": "Unknown command %s" % op}


# ---- Live's plugin browser ----------------------------------------------------------

def build_index(cs):
    out = []

    def walk(item, path, depth):
        if depth > 8:
            return
        for child in item.children:
            if child.is_loadable and not child.is_folder:
                out.append((_norm(child.name), child.name.lower(), [p.lower() for p in path], child))
            if child.is_folder or (not child.is_loadable and len(child.children) > 0):
                walk(child, path + [child.name], depth + 1)

    walk(cs.application().browser.plugins, [], 0)
    cs.index = out


def find_plugin(cs, name, fmt, vendor):
    want = _norm(name or "")
    if not want:
        return None
    folders = FORMAT_FOLDERS.get(fmt or "", ())
    vend = _norm(vendor or "")
    for attempt in range(2):
        fresh = cs.index is None
        if fresh:
            build_index(cs)
        hits = [x for x in cs.index if x[0] == want]
        if not hits:
            hits = [x for x in cs.index if x[0].startswith(want)]
        if hits:
            def rank(x):
                in_format = any(p in folders or p.split(" ")[0] in folders for p in x[2])
                by_vendor = bool(vend) and any(_norm(p) == vend for p in x[2])
                return (0 if in_format else 1, 0 if by_vendor else 1, len(x[0]))
            hits.sort(key=rank)
            return hits[0][3]
        if fresh:
            break
        cs.index = None   # installed since the last look: rebuild once
    return None


# ---- racks saved by PlugShelf in the User Library -------------------------------------

def find_preset(cs, folder, name):
    want = (name or "").lower()
    names = (want, want + ".adg")
    folder = (folder or "").lower()

    def walk(item, depth, inside):
        if depth > 7:
            return None
        for child in item.children:
            n = child.name.lower()
            if inside and child.is_loadable and n in names:
                return child
            if child.is_folder or len(child.children) > 0:
                found = walk(child, depth + 1, inside or n == folder)
                if found is not None:
                    return found
        return None

    return walk(cs.application().browser.user_library, 0, False)


class TrackQueue(list):
    """The tick loader pops one entry at a time; an entry (item, track) selects its track first."""
    def __init__(self, song, items=()):
        list.__init__(self, items)
        self.song = song

    def pop(self, i=0):
        entry = list.pop(self, i)
        if isinstance(entry, tuple):
            item, track = entry
            try:
                self.song.view.selected_track = track
            except Exception:
                pass
            return item
        return entry


def kontakt_block(cs, names):
    """New MIDI tracks at the end of the set, named for the preset builder, each getting Kontakt 8."""
    song = cs.song()
    item = find_plugin(cs, "Kontakt 8", "VST3", "Native Instruments")
    if item is None:
        return {"ok": False, "msg": "Live does not list Kontakt 8 (VST3)"}
    if not isinstance(cs.queue, TrackQueue):
        cs.queue = TrackQueue(song, cs.queue)
    made = 0
    for name in names:
        song.create_midi_track(len(song.tracks))
        track = song.tracks[len(song.tracks) - 1]
        track.name = name
        cs.queue.append((item, track))
        made += 1
    return {"ok": True, "msg": "%d tracks with Kontakt 8" % made, "tracks": made}


def kontakt_clear(cs, prefix):
    """Deletes the preset builder's tracks (only those whose name starts with the prefix)."""
    song = cs.song()
    gone = 0
    for i in range(len(song.tracks) - 1, -1, -1):
        if song.tracks[i].name.startswith(prefix):
            try:
                song.delete_track(i)
                gone += 1
            except Exception:
                pass   # Live keeps at least one track
    return {"ok": True, "msg": "%d builder tracks removed" % gone, "removed": gone}


# ---- Live's own devices ("stock plugins") ------------------------------------------------

def _stock_roots(cs):
    b = cs.application().browser
    return (("fx", b.audio_effects), ("inst", b.instruments), ("midi", b.midi_effects))


def stock_devices(cs):
    """Live's built-in devices from the browser: [{"name", "kind"}]."""
    out = []
    for kind, root in _stock_roots(cs):
        for c in root.children:
            if c.is_device and c.is_loadable:
                out.append({"name": c.name, "kind": kind})
    return out


def find_stock(cs, name, kind):
    want = _nfc(name).lower()
    for k, root in _stock_roots(cs):
        if kind and k != kind:
            continue
        for c in root.children:
            if c.is_device and c.is_loadable and _nfc(c.name).lower() == want:
                return c
    return None


# ---- pictures of Live's own devices: one scratch track per device -----------------------

SHOT_TRACK = "PS · Capture"


def shot_clear(cs, cmd=None):
    song = cs.song()
    n = 0
    for i in range(len(song.tracks) - 1, -1, -1):
        if song.tracks[i].name == SHOT_TRACK:
            song.delete_track(i)
            n += 1
    app = cs.application()
    if cmd and cmd.get("restore_browser"):
        try:
            app.view.show_view("Browser")
        except Exception:
            pass
    return {"ok": True, "deleted": n}


def shot_info(cs):
    """Once the device has arrived on the capture track, only it stays (template devices go)."""
    t = cs.song().view.selected_track
    if t.name != SHOT_TRACK:
        return {"ok": False, "msg": "not the capture track"}
    base = getattr(cs, "shot_base", 0)
    loaded = len(t.devices) > base and not cs.queue
    if loaded:
        for i in range(len(t.devices) - 2, -1, -1):
            t.delete_device(i)
    return {"ok": True, "loaded": loaded, "devices": [d.name for d in t.devices]}


def shot_track(cs, cmd):
    """A fresh scratch track with only this device on it, selected and shown in the device view."""
    item = find_stock(cs, cmd.get("name", ""), cmd.get("kind", "fx"))
    if item is None:
        return {"ok": False, "msg": "Live does not list %s" % cmd.get("name")}
    shot_clear(cs)
    song = cs.song()
    if cmd.get("kind") in ("inst", "midi"):
        song.create_midi_track(-1)
    else:
        song.create_audio_track(-1)
    t = song.tracks[len(song.tracks) - 1]
    t.name = SHOT_TRACK
    song.view.selected_track = t
    cs.shot_base = len(t.devices)      # devices the track template brings along
    app = cs.application()
    browser_was = False
    try:
        browser_was = app.view.is_view_visible("Browser")
        if cmd.get("hide_browser"):
            app.view.hide_view("Browser")
        app.view.show_view("Detail")
        app.view.show_view("Detail/DeviceChain")
    except Exception:
        pass
    cs.queue.append(item)
    return {"ok": True, "browser": browser_was}


def free_instrument_track(cs, track):
    """An instrument goes onto a MIDI track without one: the selected track if it is free, otherwise a new
    MIDI track right after it (an instrument already on the track is never replaced)."""
    song = cs.song()
    try:
        busy = any(int(d.type) == 1 for d in track.devices)   # 1 = instrument
        if track.has_midi_input and not busy:
            return track
        tracks = list(song.tracks)
        index = tracks.index(track) + 1 if track in tracks else len(tracks)
        song.create_midi_track(index)
        new = song.tracks[index]
        song.view.selected_track = new
        return new
    except Exception as e:
        cs.log_message("PlugShelf: no free track (%s)" % e)
        return track


def find_core_item(cs, root, name):
    """A loadable item in one of Live's browser roots (drums, instruments, audio_effects, …) by name."""
    want = _nfc(name).lower()
    stem = want.rsplit(".", 1)[0] if want.endswith((".adg", ".adv")) else want
    start = getattr(cs.application().browser, root, None)
    if start is None:
        return None

    def walk(item, depth):
        if depth > 6:
            return None
        for child in item.children:
            n = _nfc(child.name).lower()
            if child.is_loadable and n in (want, stem, stem + ".adg"):
                return child
            if child.is_folder or len(child.children) > 0:
                found = walk(child, depth + 1)
                if found is not None:
                    return found
        return None

    return walk(start, 0)


def find_user_item(cs, folder, name):
    """A loadable item in the User Library by file name (Live may show it with or without extension)."""
    # macOS file names use decomposed accents ("e" + "́"), Live's browser the composed form ("é")
    want = _nfc(name).lower()
    stem = want.rsplit(".", 1)[0] if "." in want else want
    folder = _nfc(folder).lower()

    def walk(item, depth, inside):
        if depth > 8:
            return None
        for child in item.children:
            n = _nfc(child.name).lower()
            if inside and child.is_loadable and n in (want, stem):
                return child
            if child.is_folder or len(child.children) > 0:
                found = walk(child, depth + 1, inside or not folder or n == folder)
                if found is not None:
                    return found
        return None

    return walk(cs.application().browser.user_library, 0, not folder)


def find_collection_item(cs, collection, n, name):
    """An item in one of Live's Collections: the one of that name, else the n-th."""
    want = _nfc(name).lower()
    stem = want.rsplit(".", 1)[0] if "." in want else want
    colls = list(cs.application().browser.colors)
    named = [c for c in colls if _nfc(c.name).lower() == _nfc(collection).lower()]
    for coll in named or colls[n - 1:n] if n > 0 else named:
        for child in coll.children:
            if child.is_loadable and _nfc(child.name).lower() in (want, stem):
                return child
    return None


# ---- tracks for the analyzer: "PlugShelf Track", a plugin that passes the sound through and hands the app a copy ------

SENDER = "PlugShelf Track"
SENDER_KNOB = "PlugShelf Number"
SENDER_TOP = 9999
SENDER_WAIT = 25          # seconds Live gets to load it
PAGE = 60          # one answer has to fit into one datagram


def _sound_tracks(cs):
    song = cs.song()
    return [t for t in list(song.tracks) + list(song.return_tracks) if t.has_audio_output]


def _track_id(t):
    return str(t._live_ptr)


def _find_track(cs, ident):
    for t in _sound_tracks(cs):
        if _track_id(t) == ident:
            return t
    return None


def _knob(d):
    for p in d.parameters:
        if p.name == SENDER_KNOB:
            return p
    return None


def _is_sender(d):
    """Only PlugShelf's own plugin, also when the user has renamed it."""
    return d.class_name == "PluginDevice" and SENDER in (d.name, getattr(d, "class_display_name", ""))


def _senders_on(t):
    return [(i, d) for i, d in enumerate(t.devices) if _is_sender(d)]


def _senders_in(owner):
    """Those in racks as well, with the chain they are in: Live loads into a rack when a device in it is selected.
    Not for what is asked every few seconds: a set can hold hundreds of chains."""
    out = []
    for i, d in enumerate(owner.devices):
        if _is_sender(d):
            out.append((owner, i, d))
        elif getattr(d, "can_have_chains", False):
            for c in d.chains:
                out += _senders_in(c)
    return out


def _take_off(found):
    left = 0
    for owner, i, _ in reversed(found):          # from the end, so that the numbers stay right
        try:
            owner.delete_device(i)
        except Exception:                        # a frozen track
            left += 1
    return left


def _row(t, number):
    return [_track_id(t), t.name[:40], int(t.color or 0), number, [_track_id(g) for g in _groups(t)]]


def _groups(t):
    """The groups a track is in, the closest first."""
    out = []
    while getattr(t, "is_grouped", False):
        t = t.group_track
        out.append(t)
    return out


def _fader(t):
    p = t.mixer_device.volume
    db = p.str_for_value(p.value).replace("dB", "").replace(",", ".").replace("\u2212", "-").strip()
    return 0.0 if "inf" in db else 10 ** (float(db) / 20)


def track_gains(cs):
    """What is left of the sound of each track with our plugin behind its fader, its mute button and those of its groups; and why, when nothing is."""
    out = []
    for t in getattr(cs, "sender_tracks", []):
        try:
            g, why = 1.0, ""
            for x in [t] + _groups(t):
                f = 0.0 if x.mute else _fader(x)
                g *= f
                if f == 0 and not why:
                    why = ("" if x is t else "group \u201c%s\u201d is " % x.name[:30]) + ("muted" if x.mute else "turned all the way down") + " in Live"
            if g > 0 and getattr(t, "muted_via_solo", False):
                g, why = 0.0, "another track is soloed in Live"
            out.append([_track_id(t), g, why])
        except Exception:          # deleted in the meantime; the next list is without it
            pass
    return out


def track_list(cs, start):
    tracks = _sound_tracks(cs)
    page = tracks[start:start + PAGE]
    reply = {"ok": True, "tracks": [_row(t, 0) for t in page]}
    if start + PAGE < len(tracks):
        reply["more"] = start + PAGE
    return reply


def track_senders(cs):
    import random
    out, seen = [], set()
    cs.sender_tracks = []
    for t in _sound_tracks(cs):
        for i, d in _senders_on(t)[:1]:
            p = _knob(d)
            if p is None:                     # still loading
                continue
            span = (p.max - p.min) or 1.0
            n = int(round((p.value - p.min) / span * SENDER_TOP))
            if n == 0 or n in seen:           # a copied track brings its number along: it needs one of its own
                n = random.choice([k for k in range(1, SENDER_TOP) if k not in seen])
                p.value = p.min + span * n / SENDER_TOP
            seen.add(n)
            out.append(_row(t, n))
            cs.sender_tracks.append(t)
    return out[:PAGE]


def _unfold(t):
    """Live loads into the selected track, and a track in a folded group cannot be selected. Gives back the groups it has opened."""
    out = [g for g in _groups(t) if g.fold_state]
    for g in reversed(out):          # the outermost first
        g.fold_state = 0
    return out


def _find_sender(cs):
    """Straight to its place. Looking through the whole browser stops Live's picture for seconds where there are many plugins."""
    want, maker = _norm(SENDER), _norm("PlugShelf")
    for fmt in cs.application().browser.plugins.children:
        if fmt.name.lower().split(" ")[0] != "vst3":
            continue
        for x in fmt.children:
            if _norm(x.name) == want and x.is_loadable:
                return x
            if _norm(x.name) == maker:
                for y in x.children:
                    if _norm(y.name) == want and y.is_loadable:
                        return y
    item = find_plugin(cs, SENDER, "VST3", "PlugShelf")
    return item if item is not None and _norm(item.name) == want else None


def track_add(cs, ident):
    song = cs.song()
    t = _find_track(cs, ident)
    if t is None:
        return {"ok": False, "msg": "This track is no longer there"}
    # asked twice while Live was still busy with the first time
    if _senders_in(t) or time.time() - getattr(cs, "sender_asked", {}).get(ident, 0) < SENDER_WAIT:
        return {"ok": True, "msg": "already there"}
    if getattr(t, "is_frozen", False):
        return {"ok": False, "msg": "%s is frozen. Unfreeze it first." % t.name}
    browser = cs.application().browser
    if getattr(browser, "hotswap_target", None) is not None:      # it would replace the device being swapped
        return {"ok": False, "msg": "Live is swapping a device. End that first (Q)."}
    item = _find_sender(cs)
    if item is None:
        return {"ok": False, "missing": True, "msg": "Live has not found PlugShelf Track yet. Restart Live once."}
    cs.sender_back = song.view.selected_track
    cs.sender_folded = getattr(cs, "sender_folded", []) + _unfold(t)
    song.view.selected_track = t
    cs.sender_asked = {ident: time.time()}
    browser.load_item(item)
    return {"ok": True, "msg": t.name}


def track_settle(cs, ident, last=True):
    """Once it is there: one on the track, behind everything else, and the user gets the selected track back. `last`: no longer waiting for it."""
    song = cs.song()
    t = _find_track(cs, ident)
    found = _senders_in(t) if t is not None else []
    there = any(_knob(d) is not None for _, _, d in found)
    if t is not None and not there and not last:
        return {"ok": True, "there": False}
    if found:
        _take_off(found[1:])
        owner, i, d = found[0]
        if owner is not t or i != len(t.devices) - 1:
            song.move_device(d, t, len(t.devices))
    cs.sender_asked = {}
    back = getattr(cs, "sender_back", None)
    cs.sender_back = None
    if back is not None:
        try:
            song.view.selected_track = back
        except Exception:
            pass
    for g in getattr(cs, "sender_folded", []):
        try:
            g.fold_state = 1
        except Exception:
            pass
    cs.sender_folded = []
    return {"ok": True, "there": there}


def track_remove(cs, ident):
    t = _find_track(cs, ident)
    if t is None:
        return {"ok": False, "msg": "This track is no longer there"}
    if _take_off(_senders_in(t)):
        return {"ok": False, "msg": "%s is frozen. Unfreeze it first." % t.name}
    return {"ok": True, "msg": t.name}


def track_clear(cs, now=False, deep=True):
    """Takes it off all tracks, in one step for Undo. By itself only while Live stands still: it could be heard."""
    song = cs.song()
    if song.is_playing and not now:
        return {"ok": False, "busy": True}
    look = _senders_in if deep else lambda t: [(t, i, d) for i, d in _senders_on(t)]
    found = [look(t) for t in list(song.tracks) + list(song.return_tracks) + [song.master_track]]
    n = sum(len(f) for f in found)
    if not n:
        return {"ok": True, "off": 0, "left": 0}
    song.begin_undo_step()
    try:
        left = sum(_take_off(f) for f in found)
    finally:
        song.end_undo_step()
    return {"ok": True, "off": n - left, "left": left}


# ---- for testing: a scratch track, and what is on the selected track ------------------

def test_track(cs, cmd):
    song = cs.song()
    name = cmd.get("name", "PlugShelf Test")
    if cmd.get("action") == "create":
        song.create_audio_track(-1)
        t = song.tracks[len(song.tracks) - 1]
        t.name = name
        song.view.selected_track = t
        return {"ok": True, "index": len(song.tracks) - 1, "msg": t.name}
    if cmd.get("action") == "delete":
        i = int(cmd.get("index", -1))
        if 0 <= i < len(song.tracks) and song.tracks[i].name == name:
            song.delete_track(i)
            return {"ok": True, "msg": "deleted"}
        return {"ok": False, "msg": "track not found"}
    return {"ok": False, "msg": "unknown action"}


def describe(d, depth=0):
    info = {"name": d.name, "class": d.class_name,
            "params": [[p.name, round(p.value, 4), round(p.min, 4), round(p.max, 4)] for p in list(d.parameters)[:24]]}
    if depth < 2 and getattr(d, "can_have_chains", False):
        info["chains"] = [[describe(x, depth + 1) for x in ch.devices] for ch in d.chains]
    return info
