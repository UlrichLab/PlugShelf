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
browser = N(hotswap_target=None, load_item=lambda i: loaded.append(song.view.selected_track))
cs = N(song=lambda: song, application=lambda: N(browser=browser))
ops.find_plugin = lambda *a: N(name=ops.SENDER)
for t in (bass, lead):
    assert ops.track_add(cs, str(t._live_ptr))["ok"] and ops.track_settle(cs, str(t._live_ptr))["ok"]
    assert loaded[-1] is t and song.view.selected_track is lead
    assert [outer.fold_state, inner.fold_state, opened.fold_state] == [1, 1, 0]

# ---- what the faders leave
class Fader:
    def __init__(self, text): self.value, self.text = 0.5, text
    def str_for_value(self, v): return self.text


for t, db in ((outer, "-6.0 dB"), (inner, "0.0 dB"), (opened, "0.0 dB"), (bass, "-14.0 dB"), (lead, "-inf dB")):
    t.mixer_device, t.mute = N(volume=Fader(db)), False
cs.sender_tracks = [bass, lead, track(9)]          # the last one has been deleted
gains = dict(ops.track_gains(cs))
assert abs(gains["4"] - 0.1) < 1e-9 and gains["5"] == 0 and len(gains) == 2, gains
inner.mute = True
assert dict(ops.track_gains(cs))["4"] == 0
assert ops._row(bass, 7)[4] == ["2", "1"]
print("Script tests OK")
