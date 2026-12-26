import { createHash, randomUUID } from "node:crypto";
import sharp from "sharp";
import { expect, type Page } from "@playwright/test";
import { origin } from "../travel-planner/fixture";
import { commit, btn } from "./fixture";

export async function attachPhoto(page: Page) {
  const image = await sharp({
    create: { width: 120, height: 90, channels: 3, background: "#986738" },
  })
    .png()
    .toBuffer();
  const hash = createHash("sha256").update(image).digest("hex");
  const start = await page.request.post(origin + "/api/media/upload", {
    headers: { origin },
    data: {
      commandId: randomUUID(),
      title: "Tách trà riêng",
      originalName: "cup.png",
      mimeType: "image/png",
      byteSize: image.length,
      sha256: hash,
    },
  });
  expect(start.status()).toBe(200);
  const upload = await page.request.put(
    origin + "/api/media/upload?uploadId=" + (await start.json()).uploadId,
    {
      headers: { origin, "Content-Type": "application/octet-stream" },
      data: image,
    },
  );
  expect(upload.status()).toBe(200);
  const id = (await upload.json()).mediaId as string;
  await btn(page, "Thêm cảm hứng").click();
  await page.getByLabel("Chọn nội dung").selectOption(id);
  await page.getByLabel("Lời ghi chú").fill("Ghi chú ảnh riêng");
  await commit(page, "Ghim vào bảng");
  await commit(page, "Đặt làm ảnh bìa");
  await expect(page.getByRole("img", { name: "Ảnh bìa" })).toBeVisible();
  return id;
}
