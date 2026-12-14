type ZipEntry = { name: string; bytes: Uint8Array };
export type ZipStreamSource = {
  name: string;
  byteSize: number;
  checksum: number;
  open: () => Promise<ReadableStream<Uint8Array>>;
};
type ZipStreamEntry = ZipEntry | ZipStreamSource;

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

export async function inspectStoredZipSource(
  stream: ReadableStream<Uint8Array>,
): Promise<{ checksum: number; byteSize: number }> {
  const reader = stream.getReader();
  let checksum = 0xffffffff;
  let byteSize = 0;
  try {
    for (;;) {
      const part = await reader.read();
      if (part.done) break;
      byteSize += part.value.byteLength;
      for (const byte of part.value)
        checksum = crcTable[(checksum ^ byte) & 0xff]! ^ (checksum >>> 8);
    }
    return { checksum: (checksum ^ 0xffffffff) >>> 0, byteSize };
  } finally {
    await reader.cancel().catch(() => undefined);
    reader.releaseLock();
  }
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
      entry.name
        .split("/")
        .some((part) => part === "" || part === "." || part === "..") ||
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
  if (archive.byteLength > maxBytes)
    throw new Error("Export archive too large");
  return archive;
}

const zipChunkBytes = 64 * 1024;

/** Streams a stored ZIP in bounded chunks without copying entry payloads. */
export function createStoredZipStream(
  entries: ZipStreamEntry[],
  maxBytes: number,
): { stream: ReadableStream<Uint8Array>; byteSize: number } {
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
  const localParts: Array<{
    header: Buffer;
    payload: Uint8Array | ZipStreamSource;
  }> = [];
  const centralParts: Buffer[] = [];
  let offset = 0;
  let centralSize = 0;
  for (const entry of entries) {
    const isStream = !!entry && "open" in entry;
    const payloadSize = isStream ? entry.byteSize : entry?.bytes?.byteLength;
    const checksum = isStream
      ? entry.checksum
      : entry?.bytes instanceof Uint8Array
        ? crc32(entry.bytes)
        : -1;
    if (
      !entry ||
      typeof entry.name !== "string" ||
      !/^[A-Za-z0-9._/-]{1,180}$/.test(entry.name) ||
      entry.name.startsWith("/") ||
      entry.name
        .split("/")
        .some((part) => part === "" || part === "." || part === "..") ||
      names.has(entry.name) ||
      !Number.isSafeInteger(payloadSize) ||
      payloadSize < 0 ||
      payloadSize > 0xffffffff ||
      !Number.isSafeInteger(checksum) ||
      checksum < 0 ||
      checksum > 0xffffffff ||
      (isStream && typeof entry.open !== "function") ||
      (!isStream && !(entry.bytes instanceof Uint8Array))
    )
      throw new Error("Invalid export entry");
    names.add(entry.name);
    const name = Buffer.from(entry.name, "utf8");
    if (offset + payloadSize > maxBytes)
      throw new Error("Export archive exceeds configured limit");
    const local = Buffer.alloc(30 + name.byteLength);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(20, 4);
    local.writeUInt16LE(0x0800, 6);
    local.writeUInt16LE(0, 8);
    local.writeUInt16LE(0, 10);
    local.writeUInt16LE(0x21, 12);
    local.writeUInt32LE(checksum, 14);
    local.writeUInt32LE(payloadSize, 18);
    local.writeUInt32LE(payloadSize, 22);
    local.writeUInt16LE(name.byteLength, 26);
    local.writeUInt16LE(0, 28);
    name.copy(local, 30);
    localParts.push({ header: local, payload: isStream ? entry : entry.bytes });

    const central = Buffer.alloc(46 + name.byteLength);
    central.writeUInt32LE(0x02014b50, 0);
    central.writeUInt16LE(20, 4);
    central.writeUInt16LE(20, 6);
    central.writeUInt16LE(0x0800, 8);
    central.writeUInt16LE(0, 10);
    central.writeUInt16LE(0, 12);
    central.writeUInt16LE(0x21, 14);
    central.writeUInt32LE(checksum, 16);
    central.writeUInt32LE(payloadSize, 20);
    central.writeUInt32LE(payloadSize, 24);
    central.writeUInt16LE(name.byteLength, 28);
    central.writeUInt16LE(0, 30);
    central.writeUInt16LE(0, 32);
    central.writeUInt16LE(0, 34);
    central.writeUInt16LE(0, 36);
    central.writeUInt32LE(0, 38);
    central.writeUInt32LE(offset, 42);
    name.copy(central, 46);
    centralParts.push(central);
    offset += local.byteLength + payloadSize;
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

  type Part =
    | { bytes: Uint8Array; chunked: boolean }
    | { source: ZipStreamSource };
  const parts: Part[] = [];
  for (const entry of localParts) {
    parts.push({ bytes: entry.header, chunked: false });
    if (entry.payload instanceof Uint8Array)
      parts.push({ bytes: entry.payload, chunked: true });
    else parts.push({ source: entry.payload });
  }
  for (const part of centralParts) parts.push({ bytes: part, chunked: false });
  parts.push({ bytes: end, chunked: false });

  let partIndex = 0;
  let partOffset = 0;
  let reader: ReadableStreamDefaultReader<Uint8Array> | undefined;
  let sourceReceived = 0;
  let sourceChecksum = 0xffffffff;
  const stream = new ReadableStream<Uint8Array>(
    {
      async pull(controller) {
        try {
          while (partIndex < parts.length) {
            const part = parts[partIndex]!;
            if ("source" in part) {
              const source = part.source;
              if (!reader) {
                reader = (await source.open()).getReader();
                sourceReceived = 0;
                sourceChecksum = 0xffffffff;
              }
              const next = await reader.read();
              if (!next.done) {
                sourceReceived += next.value.byteLength;
                if (sourceReceived > source.byteSize)
                  throw new Error("ZIP source exceeds declared size");
                for (const byte of next.value)
                  sourceChecksum =
                    crcTable[(sourceChecksum ^ byte) & 0xff]! ^
                    (sourceChecksum >>> 8);
                controller.enqueue(next.value);
                return;
              }
              reader.releaseLock();
              reader = undefined;
              if (
                sourceReceived !== source.byteSize ||
                (sourceChecksum ^ 0xffffffff) >>> 0 !== source.checksum
              )
                throw new Error("ZIP source integrity mismatch");
              partIndex++;
              continue;
            }
            const remaining = part.bytes.byteLength - partOffset;
            const size = part.chunked
              ? Math.min(remaining, zipChunkBytes)
              : remaining;
            if (size > 0)
              controller.enqueue(
                part.bytes.subarray(partOffset, partOffset + size),
              );
            partOffset += size;
            if (partOffset === part.bytes.byteLength) {
              partIndex++;
              partOffset = 0;
            }
            return;
          }
          controller.close();
        } catch (error) {
          controller.error(error);
        }
      },
      async cancel(reason) {
        partIndex = parts.length;
        await reader?.cancel(reason).catch(() => undefined);
        reader?.releaseLock();
        reader = undefined;
      },
    },
    { highWaterMark: 1 },
  );
  return { stream, byteSize };
}
