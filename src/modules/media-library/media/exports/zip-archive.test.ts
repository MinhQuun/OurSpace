import { describe, expect, it, vi } from "vitest";
import { createStoredZip, createStoredZipStream } from "./zip-archive";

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
    expect(archive.toString("utf8", 30, 30 + nameLength)).toBe(
      "media/asset.jpg",
    );
    const payloadStart = 30 + nameLength + extraLength;
    expect(archive.toString("utf8", payloadStart, payloadStart + 5)).toBe(
      "hello",
    );
    const directoryStart = archive.readUInt32LE(archive.length - 6);
    expect(archive.readUInt32LE(directoryStart)).toBe(0x02014b50);
    expect(archive.readUInt32LE(archive.length - 22)).toBe(0x06054b50);
  });

  it("streams a ZIP byte-for-byte in chunks bounded to 64 KiB", async () => {
    const bytes = Buffer.alloc(196_731, 0x61);
    const entries = [
      { name: "media/large.jpg", bytes },
      { name: "manifest.json", bytes: Buffer.from('{"count":1}') },
    ];
    const expected = createStoredZip(entries, 300_000);
    const { stream, byteSize } = createStoredZipStream(entries, 300_000);
    const reader = stream.getReader();
    const chunks: Uint8Array[] = [];
    let maxChunk = 0;
    for (;;) {
      const part = await reader.read();
      if (part.done) break;
      chunks.push(part.value);
      maxChunk = Math.max(maxChunk, part.value.byteLength);
    }
    expect(byteSize).toBe(expected.byteLength);
    expect(maxChunk).toBeLessThanOrEqual(64 * 1024);
    expect(Buffer.concat(chunks.map((chunk) => Buffer.from(chunk)))).toEqual(
      expected,
    );
  });

  it("streams source entries without buffering and validates their exact CRC", async () => {
    const bytes = Buffer.from("hello");
    const open = vi.fn(
      async () =>
        new ReadableStream<Uint8Array>({
          start(controller) {
            controller.enqueue(bytes.subarray(0, 2));
            controller.enqueue(bytes.subarray(2));
            controller.close();
          },
        }),
    );
    const expected = createStoredZip(
      [{ name: "media/asset.jpg", bytes }],
      1024,
    );
    const { stream, byteSize } = createStoredZipStream(
      [
        {
          name: "media/asset.jpg",
          byteSize: bytes.byteLength,
          checksum: 0x3610a686,
          open,
        },
      ],
      1024,
    );
    const chunks: Uint8Array[] = [];
    const reader = stream.getReader();
    for (;;) {
      const part = await reader.read();
      if (part.done) break;
      chunks.push(part.value);
    }
    expect(byteSize).toBe(expected.byteLength);
    expect(Buffer.concat(chunks.map((chunk) => Buffer.from(chunk)))).toEqual(
      expected,
    );
    expect(open).toHaveBeenCalledOnce();

    const invalid = createStoredZipStream(
      [
        {
          name: "media/asset.jpg",
          byteSize: bytes.byteLength,
          checksum: 0,
          open,
        },
      ],
      1024,
    ).stream.getReader();
    await expect(async () => {
      for (;;) {
        const part = await invalid.read();
        if (part.done) return;
      }
    }).rejects.toThrow("ZIP source integrity mismatch");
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
      createStoredZip(
        [{ name: "../private.jpg", bytes: Buffer.from("x") }],
        1024,
      ),
    ).toThrow("Invalid export entry");
    expect(() =>
      createStoredZip([{ name: "media/a.jpg", bytes: Buffer.alloc(50) }], 40),
    ).toThrow("Export archive exceeds configured limit");
  });
});
