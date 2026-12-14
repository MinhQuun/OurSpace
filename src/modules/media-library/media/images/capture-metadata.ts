export type CaptureMetadata = {
  /** EXIF wall time, kept as written because many cameras omit an offset. */
  localDateTime: string;
  /** Minutes east of UTC, or null when the file did not state an offset. */
  offsetMinutes: number | null;
};

function validDateTime(value: string): string | null {
  const match = /^(\d{4}):(\d{2}):(\d{2}) (\d{2}):(\d{2}):(\d{2})$/.exec(value);
  if (!match) return null;
  const [year, month, day, hour, minute, second] = match.slice(1).map(Number);
  const leap = year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0);
  const days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
  if (
    year < 1 ||
    month < 1 ||
    month > 12 ||
    day < 1 ||
    day > days[month - 1] ||
    hour > 23 ||
    minute > 59 ||
    second > 59
  )
    return null;
  return `${String(year).padStart(4, "0")}-${String(month).padStart(2, "0")}-${String(day).padStart(2, "0")}T${String(hour).padStart(2, "0")}:${String(minute).padStart(2, "0")}:${String(second).padStart(2, "0")}`;
}

/** Reads only EXIF DateTimeOriginal and OffsetTimeOriginal from a TIFF/EXIF block. */
export function readExifCaptureMetadata(
  input: Uint8Array | undefined,
): CaptureMetadata | null {
  if (!input || input.byteLength < 14) return null;
  let start = 0;
  if (
    input.byteLength >= 6 &&
    input[0] === 0x45 &&
    input[1] === 0x78 &&
    input[2] === 0x69 &&
    input[3] === 0x66 &&
    input[4] === 0 &&
    input[5] === 0
  )
    start = 6;
  const bytes = Buffer.from(
    input.buffer,
    input.byteOffset + start,
    input.byteLength - start,
  );
  if (bytes.length < 8) return null;
  const endian = bytes.toString("ascii", 0, 2);
  if (endian !== "II" && endian !== "MM") return null;
  const little = endian === "II";
  const u16 = (offset: number) => {
    if (offset < 0 || offset + 2 > bytes.length) throw new RangeError();
    return little ? bytes.readUInt16LE(offset) : bytes.readUInt16BE(offset);
  };
  const u32 = (offset: number) => {
    if (offset < 0 || offset + 4 > bytes.length) throw new RangeError();
    return little ? bytes.readUInt32LE(offset) : bytes.readUInt32BE(offset);
  };
  try {
    if (u16(2) !== 42) return null;
    const readIfd = (offset: number) => {
      const count = u16(offset);
      if (count > 512 || offset + 2 + count * 12 + 4 > bytes.length)
        throw new RangeError();
      const entries = new Map<
        number,
        {
          type: number;
          count: number;
          valueOffset: number;
          inlineOffset: number;
        }
      >();
      for (let i = 0; i < count; i++) {
        const at = offset + 2 + i * 12;
        entries.set(u16(at), {
          type: u16(at + 2),
          count: u32(at + 4),
          valueOffset: u32(at + 8),
          inlineOffset: at + 8,
        });
      }
      return entries;
    };
    const ascii = (
      entry:
        | {
            type: number;
            count: number;
            valueOffset: number;
            inlineOffset: number;
          }
        | undefined,
    ) => {
      if (!entry || entry.type !== 2 || entry.count < 1 || entry.count > 64)
        return null;
      const offset = entry.count <= 4 ? entry.inlineOffset : entry.valueOffset;
      if (offset < 0 || offset + entry.count > bytes.length)
        throw new RangeError();
      return bytes
        .toString("ascii", offset, offset + entry.count)
        .replace(/\0+$/, "")
        .trim();
    };
    const primary = readIfd(u32(4));
    const exifPointer = primary.get(0x8769);
    if (!exifPointer || exifPointer.type !== 4 || exifPointer.count !== 1)
      return null;
    const exif = readIfd(exifPointer.valueOffset);
    const localDateTime = validDateTime(ascii(exif.get(0x9003)) ?? "");
    if (!localDateTime) return null;
    const rawOffset = ascii(exif.get(0x9011));
    let offsetMinutes: number | null = null;
    if (rawOffset) {
      const match = /^([+-])(\d{2}):(\d{2})$/.exec(rawOffset);
      if (!match) return null;
      const hours = Number(match[2]);
      const minutes = Number(match[3]);
      if (hours > 14 || minutes > 59 || (hours === 14 && minutes !== 0))
        return null;
      const magnitude = hours * 60 + minutes;
      offsetMinutes = match[1] === "+" ? magnitude : -magnitude;
    }
    return { localDateTime, offsetMinutes };
  } catch {
    return null;
  }
}
