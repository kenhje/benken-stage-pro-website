const crcTable = Uint32Array.from({length: 256}, (_, initial) => {
  let value = initial;
  for (let bit = 0; bit < 8; bit++) value = (value >>> 1) ^ ((value & 1) ? 0xedb88320 : 0);
  return value;
});

function crc32(bytes) {
  let crc = 0xffffffff;
  for (const byte of bytes) crc = (crc >>> 8) ^ crcTable[(crc ^ byte) & 255];
  return (crc ^ 0xffffffff) >>> 0;
}

// ZIP store mode. WAV bytes are reused as Blob parts without recompression.
export function makeArchive(files) {
  const names = new TextEncoder();
  const local = [];
  const central = [];
  let offset = 0;
  let centralSize = 0;

  for (const {name, buffer} of files) {
    const filename = names.encode(name);
    const size = buffer.byteLength;
    const crc = crc32(new Uint8Array(buffer));
    const entry = new DataView(new ArrayBuffer(30));
    entry.setUint32(0, 0x04034b50, true);
    entry.setUint16(4, 20, true);
    entry.setUint16(6, 0x0800, true);
    entry.setUint16(12, 33, true);
    entry.setUint32(14, crc, true);
    entry.setUint32(18, size, true);
    entry.setUint32(22, size, true);
    entry.setUint16(26, filename.length, true);
    local.push(entry.buffer, filename, buffer);

    const directory = new DataView(new ArrayBuffer(46));
    directory.setUint32(0, 0x02014b50, true);
    directory.setUint16(4, 20, true);
    new Uint8Array(directory.buffer).set(new Uint8Array(entry.buffer, 4, 26), 6);
    directory.setUint32(42, offset, true);
    central.push(directory.buffer, filename);
    centralSize += directory.byteLength + filename.length;
    offset += entry.byteLength + filename.length + size;
  }

  const end = new DataView(new ArrayBuffer(22));
  end.setUint32(0, 0x06054b50, true);
  end.setUint16(8, files.length, true);
  end.setUint16(10, files.length, true);
  end.setUint32(12, centralSize, true);
  end.setUint32(16, offset, true);
  return new Blob([...local, ...central, end.buffer], {type: "application/zip"});
}
