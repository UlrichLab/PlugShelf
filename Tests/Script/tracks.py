"""+ Track on a track in folded groups: opened for loading, folded again afterwards. Run: python3 Tests/Script/tracks.py"""
import os, sys
from types import SimpleNamespace as N
sys.dont_write_bytecode = True
sys.path.insert(0, os.path.join(os.path.dirname(__file__), "../../ableton/PlugShelf"))
import ops


class Track(N):
    @property
    def is_visible(self):
        return self.group_track is None or (not self.group_track.fold_state and self.group_track.is_visible)


class View:
    _t = None
    selected_track = property(lambda s: s._t)

    @selected_track.setter
    def selected_track(self, t):
        assert t.is_visible, "Live does not select what is hidden"
        self._t = t


def track(ptr, group=None, fold=None):
    return Track(_live_ptr=ptr, name=str(ptr), color=0, devices=[], has_audio_output=True, group_track=group, is_grouped=group is not None, fold_state=fold)


outer = track(1, fold=1); inner = track(2, outer, 1); opened = track(3, fold=0); bass = track(4, inner); lead = track(5, opened)
song = N(tracks=[outer, inner, opened, bass, lead], return_tracks=[], view=View()); song.view.selected_track = lead
loaded = []
browser = N(plugins=N(children=[]), hotswap_target=None, load_item=lambda i: loaded.append(song.view.selected_track))
cs = N(song=lambda: song, application=lambda: N(browser=browser))
find_plugin = ops.find_plugin
ops.find_plugin = lambda *a: N(name=ops.SENDER)
for t in (bass, lead):
    assert ops.track_add(cs, str(t._live_ptr))["ok"] and ops.track_settle(cs, str(t._live_ptr))["ok"]
    assert loaded[-1] is t and song.view.selected_track is lead
    assert [outer.fold_state, inner.fold_state, opened.fold_state] == [1, 1, 0]

# ---- a slow Live: asked three times, loaded once; into a rack, and moved out of it; several become one; off again everywhere
class Owner(Track):
    def delete_device(self, i): del self.devices[i]


def device(name, chains=None, ready=True):
    return N(name=name, class_name="PluginDevice" if chains is None else "AudioEffectGroupDevice", class_display_name=name, can_have_chains=chains is not None, chains=chains or [],
             parameters=[N(name=ops.SENDER_KNOB, value=0.0, min=0.0, max=1.0)] if ready else [])


def owner(ptr, *devices):
    return Owner(_live_ptr=ptr, name=str(ptr), color=0, devices=list(devices), has_audio_output=True, group_track=None, is_grouped=False, fold_state=None)


def move(d, to, at):
    for o in (kick, chain):
        for i, x in enumerate(o.devices):
            if x is d: del o.devices[i]
    to.devices.append(d)


chain = owner(20, device("EQ")); kick = owner(21, device("Rack", [chain])); snare = owner(22, device(ops.SENDER), device("Limiter"), device(ops.SENDER)); master = owner(23)
steps = []
song.tracks, song.master_track, song.move_device, song.is_playing = [kick, snare], master, move, True
song.begin_undo_step, song.end_undo_step = lambda: steps.append(1), lambda: steps.append(-1)
song.view._t = snare; loaded.clear(); cs = N(song=lambda: song, application=lambda: N(browser=browser))
assert all(ops.track_add(cs, "21")["ok"] for _ in range(3)) and loaded == [kick]
assert not ops.track_settle(cs, "21", False)["there"] and song.view.selected_track is kick, "not there yet: it stays as it is"
chain.devices += [device(ops.SENDER, ready=False)]
assert not ops.track_settle(cs, "21", False)["there"]
chain.devices[-1] = device(ops.SENDER); chain.devices += [device(ops.SENDER)]
assert ops.track_settle(cs, "21", False)["there"] and song.view.selected_track is snare
assert [d.name for d in kick.devices] == ["Rack", ops.SENDER] and [d.name for d in chain.devices] == ["EQ"]
assert ops.track_add(cs, "21")["ok"] and loaded == [kick], "already there"
chain.devices += [device(ops.SENDER)]
assert ops.track_clear(cs) == {"ok": False, "busy": True} and len(ops._senders_in(kick)) == 2, "never by itself while it plays"
song.is_playing = False
assert ops.track_clear(cs, deep=False)["off"] == 3 and len(ops._senders_in(kick)) == 1; steps.clear()
assert ops.track_clear(cs) == {"ok": True, "off": 1, "left": 0} and steps == [1, -1]
assert [d.name for t in (kick, chain, snare) for d in t.devices] == ["Rack", "EQ", "Limiter"], "nothing but our own"
assert ops.track_clear(cs)["off"] == 0 and steps == [1, -1], "no undo step for nothing"

# ---- the plugin is found without looking through the whole browser, and that happens at most once
def item(name, *children, load=False): return N(name=name, children=list(children), is_loadable=load, is_folder=not load)
built = []; build = ops.build_index
ops.build_index = lambda cs: (built.append(1), build(cs)); ops.find_plugin = find_plugin
ours = item(ops.SENDER, load=True)
for plugins in (item("", item("Audio Units", ours), item("VST3", item("Other", item("X", load=True)), item("PlugShelf", ours))), item("", item("VST3", ours))):
    cs = N(index=None, application=lambda: N(browser=N(plugins=plugins))); assert ops._find_sender(cs) is ours and not built
cs = N(index=None, application=lambda: N(browser=N(plugins=item("", item("VST3", item("Other", item("X", load=True))))))); assert ops._find_sender(cs) is None and len(built) == 1

# the fader part goes on with the first set
song.tracks = [outer, inner, opened, bass, lead]
# ---- what the faders leave
class Fader:
    def __init__(self, text): self.value, self.text = 0.5, text
    def str_for_value(self, v): return self.text


for t, db in ((outer, "-6.0 dB"), (inner, "0.0 dB"), (opened, "0.0 dB"), (bass, "-14.0 dB"), (lead, "-inf dB")):
    t.mixer_device, t.mute = N(volume=Fader(db)), False
cs = N(sender_tracks=[bass, lead, track(9)])          # the last one has been deleted
gains, why = ({r[0]: r[i] for r in ops.track_gains(cs)} for i in (1, 2))
assert abs(gains["4"] - 0.1) < 1e-9 and gains["5"] == 0 and len(gains) == 2, gains
inner.mute = True
assert why == {"4": "", "5": "turned all the way down in Live"}, why
inner.name = "Stems"
assert ops.track_gains(cs)[0] == ["4", 0, "group \u201cStems\u201d is muted in Live"]
inner.mute, bass.muted_via_solo = False, True
assert ops.track_gains(cs)[0] == ["4", 0, "another track is soloed in Live"]
assert ops._row(bass, 7)[4] == ["2", "1"]
# anything in one of Live's Collections: by its name, else by its place; never what cannot be loaded, never the wrong shelf
browser = N(colors=[item("Mix", item("Glue", load=True), item("Folder")), item("Mine", item("Strange.amxd", load=True))])
cs = N(application=lambda: N(browser=browser))
assert ops.find_collection_item(cs, "mine", 1, "Strange.amxd").name == "Strange.amxd"
assert ops.find_collection_item(cs, "renamed", 1, "Glue.adg").name == "Glue"
assert ops.find_collection_item(cs, "Mix", 1, "Folder") is None and ops.find_collection_item(cs, "gone", 0, "Glue.adg") is None
print("Script tests OK")
