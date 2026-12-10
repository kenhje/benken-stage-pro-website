import { makeArchive } from "./zip.js";
import { benkenAudioLimit, makeBenkenSong } from "./benken.js";

const fileInput = document.querySelector("#audio");
const form = document.querySelector("#separate");
const submit = document.querySelector("#split");
const cancel = document.querySelector("#cancel");
const status = document.querySelector("#status");
const progress = document.querySelector("#progress");
const output = document.querySelector("#results");
const trackList = document.querySelector("#tracks");
const downloadAll = document.querySelector("#download-all");
const downloadBenken = document.querySelector("#download-benken");
const benkenStatus = document.querySelector("#benken-status");
const formatPicker = document.querySelector(".studio-formats");
const formatStatus = document.querySelector("#format-status");
const fileLimit = 160_000_000;
const timeLimit = 5 * 60;
const trackNames = { vocals: "Vocals", drums: "Drums", bass: "Bass", guitar: "Guitar", piano: "Piano", other: "Other" };

let worker;
let operation;
let tracks = [];
let mp3Worker;
const archives = new Map();
let songName = "";
let songDuration = 0;
let preview;

function update(message, amount = null) {
  if (status.textContent !== message) status.textContent = message;
  if (amount === null) progress.removeAttribute("value");
  else progress.value = Math.max(0, Math.min(1, amount));
}

function setBusy(busy) {
  form.setAttribute("aria-busy", String(busy));
  fileInput.disabled = busy;
  submit.disabled = busy || !fileInput.files.length;
  cancel.hidden = progress.hidden = !busy;
}

function clearTracks() {
  preview?.pause();
  preview = null;
  mp3Worker?.terminate();
  mp3Worker = null;
  for (const track of tracks) {
    for (const {url} of Object.values(track.files)) URL.revokeObjectURL(url);
  }
  for (const url of archives.values()) URL.revokeObjectURL(url);
  archives.clear();
  formatStatus.textContent = "";
  tracks = [];
  trackList.replaceChildren();
  output.hidden = true;
}

function renderTracks(results) {
  const ordered = Object.keys(trackNames);
  results.sort((a, b) => ordered.indexOf(a.name) - ordered.indexOf(b.name));
  for (const result of results) {
    const wav = {buffer: result.buffer, url: URL.createObjectURL(new Blob([result.buffer], {type: "audio/wav"}))};
    const row = document.createElement("li");
    const name = document.createElement("strong");
    name.textContent = trackNames[result.name];
    const audio = document.createElement("audio");
    audio.controls = true;
    audio.preload = "none";
    audio.src = wav.url;
    audio.setAttribute("aria-label", `Preview ${name.textContent}`);
    audio.addEventListener("play", () => {
      if (preview !== audio) preview?.pause();
      preview = audio;
    });
    const link = document.createElement("a");
    link.className = "studio-secondary";
    tracks.push({ name: name.textContent, files: { wav }, link });
    row.append(name, audio, link);
    trackList.append(row);
  }
  output.hidden = false;
  updateDownloads();
  if (downloadFormat() === "mp3") prepareMP3();
  output.querySelector("h2").focus();
}

function makeWorker() {
  const next = new Worker(new URL("./worker.js", import.meta.url), {type: "module"});
  next.addEventListener("message", ({data}) => {
    if (worker !== next || !operation) return;
    if (data.type === "progress") {
      update(data.message, data.progress);
      return;
    }
    operation = null;
    setBusy(false);
    if (data.type === "ready") {
      next.terminate();
      worker = null;
      update("Six tracks are ready.");
      renderTracks(data.results);
    } else {
      update(data.message);
    }
  });
  next.addEventListener("error", () => {
    if (worker !== next || !operation) return;
    operation = null;
    worker = null;
    next.terminate();
    setBusy(false);
    update("The audio engine could not start. Reload the page or try a current browser.");
  });
  return next;
}

fileInput.addEventListener("change", () => {
  clearTracks();
  submit.disabled = !fileInput.files.length;
  update("");
});

form.addEventListener("submit", async event => {
  event.preventDefault();
  if (operation || !fileInput.files.length) return;
  const file = fileInput.files[0];
  if (file.size > fileLimit) {
    update("Choose an audio file under 160 MB.");
    return;
  }
  const now = {};
  operation = now;
  clearTracks();
  setBusy(true);
  songName = file.name.replace(/\.[^.]+$/, "").replace(/[<>:"/\\|?*\u0000-\u001f]/g, "_") || "Song";
  update("Reading the audio file…");
  try {
    const AudioDecoder = window.OfflineAudioContext || window.webkitOfflineAudioContext;
    if (!AudioDecoder) throw new Error("This browser cannot read audio files.");
    const decoded = await new AudioDecoder(2, 1, 44100).decodeAudioData(await file.arrayBuffer());
    if (operation !== now) return;
    if (decoded.duration > timeLimit) {
      throw new Error("Choose a song of five minutes or less.");
    }
    songDuration = decoded.duration;
    const left = new Float32Array(decoded.getChannelData(0));
    const right = new Float32Array(decoded.getChannelData(Math.min(1, decoded.numberOfChannels - 1)));
    worker ??= makeWorker();
    worker.postMessage({left, right}, [left.buffer, right.buffer]);
  } catch (error) {
    if (operation !== now) return;
    operation = null;
    setBusy(false);
    update(error.name === "EncodingError" ? "This audio file could not be opened. Try a WAV, MP3 or M4A file." : error.message);
  }
});

cancel.addEventListener("click", () => {
  operation = null;
  worker?.terminate();
  worker = null;
  setBusy(false);
  update("Separation cancelled.");
  submit.focus();
});

function downloadFormat() {
  return formatPicker.querySelector("input:checked").value;
}

function trackFilename(track, format) {
  return `${songName} - ${track.name}.${format}`;
}

function updateDownloads() {
  const format = downloadFormat();
  const label = format.toUpperCase();
  downloadAll.disabled = !tracks.length || tracks.some(track => !track.files[format]);
  downloadAll.textContent = `Download ${label} ZIP`;
  const tooLarge = tracks.reduce((size, track) => size + (track.files[format]?.buffer.byteLength ?? 0), 0) > benkenAudioLimit;
  downloadBenken.disabled = downloadAll.disabled || tooLarge;
  benkenStatus.textContent = tooLarge ? "Choose MP3 to keep the BenKen project under 256 MiB." : "";
  for (const track of tracks) {
    const file = track.files[format];
    const {link} = track;
    link.textContent = `Download ${label}`;
    link.setAttribute("aria-label", `Download ${track.name} as ${label}`);
    link.setAttribute("aria-disabled", String(!file));
    if (file) {
      link.href = file.url;
      link.download = trackFilename(track, format);
    } else {
      link.removeAttribute("href");
      link.removeAttribute("download");
    }
  }
}

function prepareMP3() {
  if (!tracks.length || !tracks.some(track => !track.files.mp3)) return;
  if (downloadFormat() === "mp3") formatStatus.textContent = "Preparing MP3 files…";
  if (mp3Worker) return;
  const next = new Worker(new URL("./mp3-worker.js", import.meta.url));
  mp3Worker = next;
  const pending = tracks.filter(track => !track.files.mp3);
  let index = 0;

  function failed() {
    if (mp3Worker !== next) return;
    next.terminate();
    mp3Worker = null;
    if (downloadFormat() === "mp3") {
      formatPicker.querySelector('input[value="wav"]').checked = true;
      updateDownloads();
      formatStatus.textContent = "MP3 could not be prepared. The WAV files are ready.";
    }
  }

  function encodeNext() {
    const copy = pending[index].files.wav.buffer.slice(0);
    next.postMessage(copy, [copy]);
  }

  next.addEventListener("error", failed);
  next.addEventListener("message", ({data}) => {
    if (mp3Worker !== next) return;
    if (data.error) {
      failed();
      return;
    }
    pending[index].files.mp3 = {
      buffer: data.buffer,
      url: URL.createObjectURL(new Blob([data.buffer], {type: "audio/mpeg"})),
    };
    index++;
    updateDownloads();
    if (index < pending.length) {
      encodeNext();
    } else {
      next.terminate();
      mp3Worker = null;
      formatStatus.textContent = "";
    }
  });
  encodeNext();
}

formatPicker.addEventListener("change", () => {
  formatStatus.textContent = "";
  updateDownloads();
  if (downloadFormat() === "mp3") prepareMP3();
});

downloadAll.addEventListener("click", () => {
  const format = downloadFormat();
  if (!tracks.length || tracks.some(track => !track.files[format])) return;
  if (!archives.has(format)) {
    const files = tracks.map(track => ({name: trackFilename(track, format), buffer: track.files[format].buffer}));
    archives.set(format, URL.createObjectURL(makeArchive(files)));
  }
  downloadFile(archives.get(format), `${songName} - stems-${format}.zip`);
});

downloadBenken.addEventListener("click", () => {
  if (downloadBenken.disabled) return;
  const format = downloadFormat();
  const key = `benken-${format}`;
  if (!archives.has(key)) {
    const files = tracks.map(track => ({
      name: track.name, fileName: trackFilename(track, format), buffer: track.files[format].buffer,
    }));
    archives.set(key, URL.createObjectURL(makeBenkenSong(songName, songDuration, files, format)));
  }
  downloadFile(archives.get(key), `${songName}.benken`);
});

function downloadFile(url, filename) {
  const link = document.createElement("a");
  link.href = url;
  link.download = filename;
  document.body.append(link);
  link.click();
  link.remove();
}
