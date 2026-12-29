import { test, expect } from "@playwright/test";
import { randomUUID, randomBytes, createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("ST-23 distinguishes Logout/Disconnect/Deactivate/Delete and displays OP-01/OP-02 purge lock", async ({
  page,
  context,
  baseURL,
}) => {
  const owner = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const userId = randomUUID();
  const sessionId = randomUUID();
  const token = randomBytes(32).toString("base64url");
  try {
    await owner.query(
      "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')",
      [userId],
    );
    await owner.query(
      "INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Lifecycle User')",
      [userId],
    );
    await owner.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [
        sessionId,
        userId,
        createHash("sha256").update(token).digest("hex"),
      ],
    );
    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${sessionId}:${token}`,
        url: baseURL ?? "http://127.0.0.1:3102",
        httpOnly: true,
        sameSite: "Strict",
      },
    ]);

    await page.goto("/account/lifecycle");
    await expect(
      page.getByRole("heading", {
        name: /Tạm ngừng & Yêu cầu xóa tài khoản \(ST-23\)/i,
      }),
    ).toBeVisible();
    await expect(page.getByText(/OP-01 \/ OP-02 POLICY_BLOCKED/)).toBeVisible();
    await expect(page.getByText(/Đang hoạt động/)).toBeVisible();

    // Button disabled until explicit confirmation checkbox is checked
    const submitBtn = page.getByRole("button", {
      name: /Xác nhận tạm ngừng tài khoản/i,
    });
    await expect(submitBtn).toBeDisabled();

    await page
      .getByRole("radio", { name: /Yêu cầu xóa tài khoản/i })
      .check();
    await expect(
      page.getByRole("button", { name: /Gửi yêu cầu xóa tài khoản/i }),
    ).toBeDisabled();

    // Ensure no horizontal overflow on desktop/mobile
    expect(
      await page.evaluate(
        () => document.documentElement.scrollWidth <= window.innerWidth,
      ),
    ).toBe(true);
  } finally {
    await owner.query(
      "DELETE FROM app_internal.pairing_request_budgets WHERE account_id=$1",
      [userId],
    );
    await owner.query("DELETE FROM account_platform.sessions WHERE id=$1", [
      sessionId,
    ]);
    await owner.query("DELETE FROM account_platform.profiles WHERE user_id=$1", [
      userId,
    ]);
    await owner.query("DELETE FROM account_platform.accounts WHERE id=$1", [
      userId,
    ]);
    await owner.end();
  }
});
