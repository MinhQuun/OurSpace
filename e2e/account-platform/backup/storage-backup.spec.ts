import { test, expect } from "@playwright/test";
import { randomUUID, randomBytes, createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("Storage overview hides Partner private items, and Backup/Restore enforces D31 dual-control approval", async ({
  page,
  context,
  browser,
}) => {
  const owner = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const a = randomUUID(),
    b = randomUUID(),
    sessA = randomUUID(),
    sessB = randomUUID(),
    tokA = randomBytes(32).toString("base64url"),
    tokB = randomBytes(32).toString("base64url");
  const inv = randomUUID(),
    space = randomUUID(),
    mediaB = randomUUID();

  try {
    await owner.query("BEGIN");
    await owner.query(
      "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')",
      [a, b],
    );
    await owner.query(
      "INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Bak A'),($2,'Bak B')",
      [a, b],
    );
    await owner.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [
        sessA,
        a,
        createHash("sha256").update(tokA).digest("hex"),
        sessB,
        b,
        createHash("sha256").update(tokB).digest("hex"),
      ],
    );
    await owner.query(
      "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [inv, a, createHash("sha256").update(randomUUID()).digest("hex")],
    );
    await owner.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [inv, b],
    );
    await owner.query(
      "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
      [inv],
    );
    await owner.query(
      "INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)",
      [space, inv],
    );
    await owner.query(
      "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
      [space, a, b],
    );
    await owner.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES ($1,'M02','media',$2,'standard')",
      [mediaB, b],
    );
    await owner.query(
      "INSERT INTO media_library.media(id,uploaded_by,title,mime_type) VALUES ($1,$2,'Private B Photo','image/png')",
      [mediaB, b],
    );
    await owner.query("COMMIT");

    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${sessA}:${tokA}`,
        url: "http://127.0.0.1:3102",
        httpOnly: true,
        sameSite: "Strict",
      },
    ]);

    // ST-18 Storage Overview: A must see 0 photos (B's private photo excluded)
    await page.goto("/account/storage");
    await expect(page.getByText("Ảnh: 0")).toBeVisible();
    await expect(page.getByText("M02 · Thư viện Media: 0")).toBeVisible();

    // ST-20 Backup & dual-control restore: A creates full_system backup and requests restore -> pending_approval
    await page.goto("/account/backup");
    await page.getByLabel("Phạm vi sao lưu").selectOption("full_system");
    await page.getByRole("button", { name: "Tạo sao lưu" }).click();
    await expect(page.getByText("Đã tạo manifest sao lưu.")).toBeVisible();
    await page.getByLabel("Phạm vi phục hồi").selectOption("full_system");
    await page.getByRole("button", { name: "Tạo yêu cầu phục hồi" }).click();
    await expect(
      page.getByText("Đã tạo yêu cầu phục hồi chờ thành viên còn lại phê duyệt."),
    ).toBeVisible();
    await expect(
      page.getByText(/Chờ thành viên còn lại phê duyệt/),
    ).toBeVisible();

    // Partner B approves the pending restore request
    const ctxB = await browser.newContext();
    await ctxB.addCookies([
      {
        name: "ourspace_session",
        value: `${sessB}:${tokB}`,
        url: "http://127.0.0.1:3102",
        httpOnly: true,
        sameSite: "Strict",
      },
    ]);
    const pageB = await ctxB.newPage();
    await pageB.goto("/account/backup");
    await pageB.getByRole("button", { name: "Phê duyệt phục hồi" }).click();
    await expect(
      pageB.getByText("Đã phê duyệt yêu cầu phục hồi hai bên (D31)."),
    ).toBeVisible();
    await expect(
      pageB.getByText(/Đã đủ hai chữ ký \(chờ thực thi cô lập\)/),
    ).toBeVisible();
    await ctxB.close();

    // A verified manifest is not proof that data was restored.
    await page.getByLabel("Phạm vi sao lưu").selectOption("personal");
    await page.getByRole("button", { name: "Tạo sao lưu" }).click();
    await expect(page.getByText("Đã tạo manifest sao lưu.")).toBeVisible();
    await page.getByLabel("Bản sao lưu nguồn").selectOption({
      index: 0,
    });
    await expect(page.getByLabel("Bản sao lưu nguồn").locator("option:checked")).toContainText("Cá nhân");
    await page.getByLabel("Phạm vi phục hồi").selectOption("personal");
    await page.getByRole("button", { name: "Tạo yêu cầu phục hồi" }).click();
    await expect(
      page.getByText("Đã xác minh manifest. Dữ liệu cá nhân chưa được phục hồi."),
    ).toBeVisible();
    await page.reload();
    await expect(page.getByText(/Chờ thực thi phục hồi · Đã xác minh toàn vẹn/)).toBeVisible();
  } finally {
    await owner.query("ROLLBACK").catch(() => {});
    await owner.end();
  }
});
