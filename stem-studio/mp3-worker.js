importScripts("./runtime/lame.min.js");

self.addEventListener("message", ({data}) => {
  try {
    const samples = new Int16Array(data, 44);
    const encoder = new self.lamejs.Mp3Encoder(2, 44100, 192);
    const blocks = [];
    for (let offset = 0; offset < samples.length; offset += 2304) {
      const size = Math.min(1152, (samples.length - offset) / 2);
      const left = new Int16Array(size);
      const right = new Int16Array(size);
      for (let frame = 0; frame < size; frame++) {
        left[frame] = samples[offset + frame * 2];
        right[frame] = samples[offset + frame * 2 + 1];
      }
      blocks.push(encoder.encodeBuffer(left, right));
    }
    blocks.push(encoder.flush());
    const count = blocks.reduce((total, part) => total + part.byteLength, 0);
    const bytes = new Uint8Array(count);
    let start = 0;
    for (const block of blocks) {
      bytes.set(block, start);
      start += block.byteLength;
    }
    postMessage({ buffer: bytes.buffer }, [bytes.buffer]);
  } catch {
    postMessage({ error: true });
  }
});
