type ZipEntry = { name: string; bytes: Uint8Array };

const crcTable = Uint32Array.from({ length: 256 }, (_, value) => {
  let current = value;
  for (let bit = 0; bit < 8; bit++)
    current = current & 1 ? 0xedb88320 ^ (current >>> 1) : current >>> 1;
  return current >>> 0;
});

function crc32(bytes: Uint8Array) {
  let checksum = 0xffffffff;
  for (const byte of bytes)
    checksum = crcTable[(checksum ^ byte) & 0xff] ^ (checksum >>> 8);
  return (checksum ^ 0xffffffff) >>> 0;
}

/** Creates a bounded ZIP using stored entries; media files are already encoded. */
export function createStoredZip(entries: ZipEntry[], maxBytes: number): Buffer {
  if (
    !Array.isArray(entries) ||
    entries.length < 1 ||
    entries.length > 65535 ||
    !Number.isSafeInteger(maxBytes) ||
    maxBytes < 1 ||
    maxBytes > 524288000
  )
    throw new Error("Invalid export archive");

  const names = new Set<string>();
  const localParts: Buffer[] = [];
  const centralParts: Buffer[] = [];
  let offset = 0;
  let centralSize = 0;
  for (const entry of entries) {
    if (
      !entry ||
      typeof entry.name !== "string" ||
      !/^[A-Za-z0-9._/-]{1,180}$/.test(entry.name) ||
      entry.name.startsWith("/") ||
      entry.name.split("/").some((part) => part === "" || part === "." || part === "..") ||
      names.has(entry.name) ||
      !(entry.bytes instanceof Uint8Array)
    )
      throw new Error("Invalid export entry");
    names.add(entry.name);
    const name = Buffer.from(entry.name, "utf8");
    const bytes = Buffer.from(entry.bytes);
    if (bytes.byteLength > 0xffffffff || offset + bytes.byteLength > maxBytes)
      throw new Error("Export archive exceeds configured limit");
    const checksum = crc32(bytes);

    const local = Buffer.alloc(30 + name.byteLength);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(20, 4);
    local.writeUInt16LE(0x0800, 6);
    local.writeUInt16LE(0, 8);
    local.writeUInt16LE(0, 10);
    local.writeUInt16LE(0x21, 12);
    local.writeUInt32LE(checksum, 14);
    local.writeUInt32LE(bytes.byteLength, 18);
    local.writeUInt32LE(bytes.byteLength, 22);
    local.writeUInt16LE(name.byteLength, 26);
    local.writeUInt16LE(0, 28);
    name.copy(local, 30);
    localParts.push(local, bytes);

    const central = Buffer.alloc(46 + name.byteLength);
    central.writeUInt32LE(0x02014b50, 0);
    central.writeUInt16LE(20, 4);
    central.writeUInt16LE(20, 6);
    central.writeUInt16LE(0x0800, 8);
    central.writeUInt16LE(0, 10);
    central.writeUInt16LE(0, 12);
    central.writeUInt16LE(0x21, 14);
    central.writeUInt32LE(checksum, 16);
    central.writeUInt32LE(bytes.byteLength, 20);
    central.writeUInt32LE(bytes.byteLength, 24);
    central.writeUInt16LE(name.byteLength, 28);
    central.writeUInt16LE(0, 30);
    central.writeUInt16LE(0, 32);
    central.writeUInt16LE(0, 34);
    central.writeUInt16LE(0, 36);
    central.writeUInt32LE(0, 38);
    central.writeUInt32LE(offset, 42);
    name.copy(central, 46);
    centralParts.push(central);
    offset += local.byteLength + bytes.byteLength;
    centralSize += central.byteLength;
  }

  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(0, 4);
  end.writeUInt16LE(0, 6);
  end.writeUInt16LE(entries.length, 8);
  end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(centralSize, 12);
  end.writeUInt32LE(offset, 16);
  end.writeUInt16LE(0, 20);
  const archive = Buffer.concat([...localParts, ...centralParts, end]);
  if (archive.byteLength > maxBytes) throw new Error("Export archive too large");
  return archive;
}


const zipChunkBytes = 64 * 1024;

/** Streams a stored ZIP in bounded chunks without copying entry payloads. */
export function createStoredZipStream(
  entries: ZipEntry[],
  maxBytes: number,
): { stream: ReadableStream<Uint8Array>; byteSize: number } {
  if (
    !Array.isArray(entries) ||
    entries.length < 1 ||
    entries.length > 65535 ||
    !Number.isSafeInteger(maxBytes) ||
    maxBytes < 1 ||
    maxBytes > 524288000
  ) throw new Error("Invalid export archive");

  const names = new Set<string>();
  const localParts: Array<{ header: Buffer; bytes: Uint8Array }> = [];
  const centralParts: Buffer[] = [];
  let offset = 0;
  let centralSize = 0;
  for (const entry of entries) {
    if (
      !entry ||
      typeof entry.name !== "string" ||
      !/^[A-Za-z0-9._/-]{1,180}$/.test(entry.name) ||
      entry.name.startsWith("/") ||
      entry.name.split("/").some((part) => part === "" || part === "." || part === "..") ||
      names.has(entry.name) ||
      !(entry.bytes instanceof Uint8Array)
    ) throw new Error("Invalid export entry");
    names.add(entry.name);
    const name = Buffer.from(entry.name, "utf8");
    const bytes = entry.bytes;
    if (bytes.byteLength > 0xffffffff || offset + bytes.byteLength > maxBytes)
      throw new Error("Export archive exceeds configured limit");
    const checksum = crc32(bytes);
    const local = Buffer.alloc(30 + name.byteLength);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(20, 4);
    local.writeUInt16LE(0x0800, 6);
    local.writeUInt16LE(0, 8);
    local.writeUInt16LE(0, 10);
    local.writeUInt16LE(0x21, 12);
    local.writeUInt32LE(checksum, 14);
    local.writeUInt32LE(bytes.byteLength, 18);
    local.writeUInt32LE(bytes.byteLength, 22);
    local.writeUInt16LE(name.byteLength, 26);
    local.writeUInt16LE(0, 28);
    name.copy(local, 30);
    localParts.push({ header: local, bytes });

    const central = Buffer.alloc(46 + name.byteLength);
    central.writeUInt32LE(0x02014b50, 0);
    central.writeUInt16LE(20, 4);
    central.writeUInt16LE(20, 6);
    central.writeUInt16LE(0x0800, 8);
    central.writeUInt16LE(0, 10);
    central.writeUInt16LE(0, 12);
    central.writeUInt16LE(0x21, 14);
    central.writeUInt32LE(checksum, 16);
    central.writeUInt32LE(bytes.byteLength, 20);
    central.writeUInt32LE(bytes.byteLength, 24);
    central.writeUInt16LE(name.byteLength, 28);
    central.writeUInt16LE(0, 30);
    central.writeUInt16LE(0, 32);
    central.writeUInt16LE(0, 34);
    central.writeUInt16LE(0, 36);
    central.writeUInt32LE(0, 38);
    central.writeUInt32LE(offset, 42);
    name.copy(central, 46);
    centralParts.push(central);
    offset += local.byteLength + bytes.byteLength;
    centralSize += central.byteLength;
  }
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(0, 4);
  end.writeUInt16LE(0, 6);
  end.writeUInt16LE(entries.length, 8);
  end.writeUInt16LE(entries.length, 10);
  end.writeUInt32LE(centralSize, 12);
  end.writeUInt32LE(offset, 16);
  end.writeUInt16LE(0, 20);
  const byteSize = offset + centralSize + end.byteLength;
  if (byteSize > maxBytes) throw new Error("Export archive too large");

  const parts: Array<{ bytes: Uint8Array; chunked: boolean }> = [];
  for (const entry of localParts) parts.push({ bytes: entry.header, chunked: false }, { bytes: entry.bytes, chunked: true });
  for (const part of centralParts) parts.push({ bytes: part, chunked: false });
  parts.push({ bytes: end, chunked: false });
  let partIndex = 0;
  let partOffset = 0;
  const stream = new ReadableStream<Uint8Array>({
    pull(controller) {
      while (partIndex < parts.length) {
        const part = parts[partIndex]!;
        const remaining = part.bytes.byteLength - partOffset;
        const size = part.chunked ? Math.min(remaining, zipChunkBytes) : remaining;
        controller.enqueue(part.bytes.subarray(partOffset, partOffset + size));
        partOffset += size;
        if (partOffset === part.bytes.byteLength) {
          partIndex++;
          partOffset = 0;
        }
        return;
      }
      controller.close();
    },
    cancel() {
      partIndex = parts.length;
    },
  }, { highWaterMark: 1 });
  return { stream, byteSize };
}
