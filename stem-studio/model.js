const MODEL = "https://huggingface.co/StemSplitio/htdemucs-6s-onnx/resolve/49df9b6989cf2150840ea65b0bef77a2e471b678/htdemucs_6s_fp16weights.onnx";
const MODEL_BYTES = 136428532;
const cacheKey = new URL("./htdemucs6-browser-v1.cache", import.meta.url).href;

// The original ONNX inverse STFT has float64 constants and casts. This
// MIT-licensed delta converts them to float32 for ONNX Runtime Web's WASM
// kernel. The model weights and the separation graph stay the same.
async function browserModel(model) {
  const response = await fetch(new URL("./model-browser-patch.bin", import.meta.url));
  if (!response.ok || !response.body) throw new Error("The audio model patch could not be loaded.");
  const streamed = response.body.pipeThrough(new DecompressionStream("gzip"));
  const delta = new Uint8Array(await new Response(streamed).arrayBuffer());
  const view = new DataView(delta.buffer);
  const inputSize = view.getUint32(0, true);
  const outputSize = view.getUint32(4, true);
  const edits = view.getUint32(8, true);
  const output = new Uint8Array(outputSize);
  if (model.length !== inputSize) throw new Error("The audio model did not match the expected version.");
  let inputAt = 0;
  let outputAt = 0;
  let index = 12;
  for (let i = 0; i < edits; i++) {
    const start = view.getUint32(index, true);
    const end = view.getUint32(index + 4, true);
    const count = view.getUint32(index + 8, true);
    index += 12;
    if (start < inputAt || end < start || end > inputSize || index + count > delta.length) {
      throw new Error("The audio model patch did not match the expected version.");
    }
    output.set(model.subarray(inputAt, start), outputAt);
    outputAt += start - inputAt;
    output.set(delta.subarray(index, index + count), outputAt);
    outputAt += count;
    inputAt = end;
    index += count;
  }
  if (outputAt + inputSize - inputAt !== outputSize || index !== delta.length) {
    throw new Error("The audio model patch is incomplete.");
  }
  output.set(model.subarray(inputAt), outputAt);
  return output;
}

export async function modelBytes(announce) {
  let cache;
  try { cache = await caches.open("benken-stem-studio-models-v1"); } catch { /* Private mode can disable caching. */ }
  const cached = await cache?.match(cacheKey).catch(() => null);
  if (cached) return new Uint8Array(await cached.arrayBuffer());

  announce("Downloading the audio model (136 MB)…", 0);
  const response = await fetch(MODEL, { credentials: "omit", referrerPolicy: "no-referrer" });
  if (!response.ok || !response.body) {
    throw new Error("The audio model could not be downloaded. Check your connection and try again.");
  }
  const bytes = new Uint8Array(MODEL_BYTES);
  const reader = response.body.getReader();
  let offset = 0;
  for (;;) {
    const { value, done } = await reader.read();
    if (done) break;
    if (offset + value.length > bytes.length) throw new Error("The audio model download was incomplete. Try again.");
    bytes.set(value, offset);
    offset += value.length;
    announce("Downloading the audio model (136 MB)…", offset / MODEL_BYTES);
  }
  if (offset !== bytes.length) throw new Error("The audio model download was incomplete. Try again.");
  announce("Preparing the audio model…");
  const adapted = await browserModel(bytes);
  // Only model weights are cached. User audio is never sent to a server.
  if (cache) await cache.put(cacheKey, new Response(new Blob([adapted]))).catch(() => {});
  return adapted;
}
