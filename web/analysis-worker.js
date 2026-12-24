'use strict';
/* PlugShelf – calculates the instrument loops of the tab Freq Charts away from the page, so that nothing stutters. */
importScripts('analysis-data.js', 'analysis-sound.js');
onmessage = ({ data: id }) => {
  try { const x = AnSynth(id); postMessage({ id, x }, [x.buffer]); } catch (e) { postMessage({ id, error: String(e) }); }
};
