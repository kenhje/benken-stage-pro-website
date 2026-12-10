import * as ort from "./runtime/ort.webgpu.min.mjs";

import { modelBytes } from "./model.js";

const RATE = 44100;
const CHUNK = 343980;
const OVERLAP = Math.floor(CHUNK / 4);
const STEP = CHUNK - OVERLAP;
const NAMES = ["drums", "bass", "other", "vocals", "guitar", "piano"];

ort.env.wasm.numThreads = 1;
ort.env.wasm.wasmPaths = new URL("./runtime/", import.meta.url).href;

let session;
const announce = (message, progress = null) => postMessage({ type: "progress", message, progress });

async function getSession() {
  if (session) return session;
  const model = await modelBytes(announce);
  announce("Preparing the audio model…");
  if (navigator.gpu) {
    try {
      session = await ort.InferenceSession.create(model, {
        executionProviders: ["webgpu", "wasm"], graphOptimizationLevel: "all",
      });
      return session;
    } catch {
      announce("Preparing the standard audio engine…");
    }
  }
  session = await ort.InferenceSession.create(model, {
    executionProviders: ["wasm"], graphOptimizationLevel: "all",
  });
  return session;
}

function makeWav(frames) {
  const data = new ArrayBuffer(44 + frames * 4);
  const header = new DataView(data);
  const word = (start, text) => [...text].forEach((character, index) => header.setUint8(start + index, character.charCodeAt(0)));
  word(0, "RIFF"); word(8, "WAVE"); word(12, "fmt "); word(36, "data");
  header.setUint32(4, data.byteLength - 8, true);
  header.setUint32(16, 16, true);
  header.setUint16(20, 1, true);
  header.setUint16(22, 2, true);
  header.setUint32(24, RATE, true);
  header.setUint32(28, RATE * 4, true);
  header.setUint16(32, 4, true);
  header.setUint16(34, 16, true);
  header.setUint32(40, frames * 4, true);
  return data;
}

async function separate(left, right) {
  const active = await getSession();
  const input = new Float32Array(2 * CHUNK);
  const results = NAMES.map(name => ({ name, buffer: makeWav(left.length) }));
  const wavs = results.map(({buffer}) => new Int16Array(buffer, 44));
  const tail = NAMES.map(() => [new Float32Array(OVERLAP), new Float32Array(OVERLAP)]);
  const segments = Math.max(1, Math.ceil((left.length - CHUNK) / STEP) + 1);
  announce("Separating the tracks…", 0);

  for (let segment = 0; segment < segments; segment++) {
    const start = STEP * segment;
    const frames = Math.min(CHUNK, left.length - start);
    const last = segment === segments - 1;
    const samples = last ? frames : STEP;
    input.fill(0);
    input.set(left.subarray(start, start + frames));
    input.set(right.subarray(start, start + frames), CHUNK);
    const tensor = new ort.Tensor("float32", input, [1, 2, CHUNK]);
    const output = await active.run({ [active.inputNames[0]]: tensor });
    const prediction = output[active.outputNames[0]];
    const pcm = prediction.data;
    try {
      if (pcm.length !== NAMES.length * 2 * CHUNK) {
        throw new Error("The audio model returned an unexpected result.");
      }
      for (let stem = 0; stem < NAMES.length; stem++) {
        for (let channel = 0; channel < 2; channel++) {
          const base = (stem * 2 + channel) * CHUNK;
          const previous = tail[stem][channel];
          for (let frame = 0; frame < samples; frame++) {
            const current = pcm[base + frame];
            const fraction = (frame + 0.5) / OVERLAP;
            const value = segment > 0 && frame < OVERLAP
              ? previous[frame] * (1 - fraction) + current * fraction
              : current;
            wavs[stem][(start + frame) * 2 + channel] = Math.round(Math.min(1, Math.max(-1, value)) * 32767);
          }
          if (!last) previous.set(pcm.subarray(base + STEP, base + CHUNK));
        }
      }
    } finally {
      prediction.dispose();
      tensor.dispose();
    }
    announce("Separating the tracks…", (segment + 1) / segments);
  }
  postMessage({ type: "ready", results }, results.map(result => result.buffer));
}

self.addEventListener("message", async ({data}) => {
  try {
    await separate(data.left, data.right);
  } catch (error) {
    console.error(error);
    postMessage({type: "error", message: error.message?.startsWith("The audio model")
      ? error.message : "This browser could not separate the audio. Try a shorter file or a different browser."});
  }
});
