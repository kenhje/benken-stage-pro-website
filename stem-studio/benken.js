const encoder = new TextEncoder();
export const benkenAudioLimit = 256 * 1024 * 1024;

export function makeBenkenSong(title, duration, files, format) {
  const assets = [];
  const tracks = [];
  const type = format === "mp3" ? "audio/mpeg" : "audio/wav";
  let total = 0;
  for (const {name, fileName, buffer} of files) {
    const id = crypto.randomUUID();
    const size = buffer.byteLength;
    total += size;
    assets.push({id, name: fileName, type, size});
    tracks.push({
      id, assetId: id, name, fileName, fileBytes: size,
      stereo: true, gain: 1, pan: 0, output: 1, mute: false, solo: false, muteGroups: [],
    });
  }
  if (total > benkenAudioLimit) throw new Error("Choose MP3 for a BenKen project over 256 MiB.");
  const metadata = encoder.encode(JSON.stringify({
    format: "BenKen Stage Pro", version: 6, appVersion: "Stem Pro", scope: "song",
    state: {songs: [{title, text: "", artist: "", duration, playback: {masterGain: 1, tracks}}],
      sets: {}, set: "", idx: 0, opts: {}},
    assets,
  }));
  // BenKen version 6 stores the manifest length followed by the audio in manifest order.
  const header = new Uint8Array(12);
  header.set(encoder.encode("BKSP0001"));
  new DataView(header.buffer).setUint32(8, metadata.length, true);
  return new Blob([header, metadata, ...files.map(file => file.buffer)], {type: "application/x-benken-project"});
}
