import { expect, it, vi } from "vitest";
import sharp from "sharp";
vi.mock("server-only", () => ({}));
import { validDocument } from "./documents.server";

it("checks image bytes and text encoding independently from names", async () => {
  const png = await sharp({
    create: { width: 8, height: 8, channels: 3, background: "white" },
  })
    .png()
    .toBuffer();
  expect(await validDocument(png, "image/png", "map.png")).toBe(true);
  expect(await validDocument(png, "image/jpeg", "map.jpg")).toBe(false);
  expect(await validDocument(png, "text/plain", "map.txt")).toBe(false);
  expect(
    await validDocument(Buffer.from("test"), "text/plain", "note.txt"),
  ).toBe(true);
  expect(
    await validDocument(Buffer.from("test"), "text/plain", "../note.txt"),
  ).toBe(false);
  expect(
    await validDocument(Buffer.from("%PDF-1.3"), "application/pdf", "test.pdf"),
  ).toBe(false);
});
