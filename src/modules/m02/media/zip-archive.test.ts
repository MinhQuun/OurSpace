import { describe, expect, it } from "vitest";
import { createStoredZip } from "./zip-archive";

describe("createStoredZip", () => {
  it("writes a valid UTF-8 stored entry with the expected checksum and payload", () => {
    const archive = createStoredZip(
      [{ name: "media/asset.jpg", bytes: Buffer.from("hello") }],
      1024,
    );
    expect(archive.readUInt32LE(0)).toBe(0x04034b50);
    expect(archive.readUInt16LE(6)).toBe(0x0800);
    expect(archive.readUInt32LE(14)).toBe(0x3610a686);
    const nameLength = archive.readUInt16LE(26);
    const extraLength = archive.readUInt16LE(28);
    expect(archive.toString("utf8", 30, 30 + nameLength)).toBe("media/asset.jpg");
    const payloadStart = 30 + nameLength + extraLength;
    expect(archive.toString("utf8", payloadStart, payloadStart + 5)).toBe("hello");
    const directoryStart = archive.readUInt32LE(archive.length - 6);
    expect(archive.readUInt32LE(directoryStart)).toBe(0x02014b50);
    expect(archive.readUInt32LE(archive.length - 22)).toBe(0x06054b50);
  });

  it("rejects duplicate paths, traversal, malformed entries and oversize archives", () => {
    expect(() =>
      createStoredZip(
        [
          { name: "manifest.json", bytes: Buffer.from("{}") },
          { name: "manifest.json", bytes: Buffer.from("{}") },
        ],
        1024,
      ),
    ).toThrow("Invalid export entry");
    expect(() =>
      createStoredZip([{ name: "../private.jpg", bytes: Buffer.from("x") }], 1024),
    ).toThrow("Invalid export entry");
    expect(() =>
      createStoredZip([{ name: "media/a.jpg", bytes: Buffer.alloc(50) }], 40),
    ).toThrow("Export archive exceeds configured limit");
  });
});
