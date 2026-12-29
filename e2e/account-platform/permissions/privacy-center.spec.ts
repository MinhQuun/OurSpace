import { test, expect } from "@playwright/test";
import { randomUUID, randomBytes, createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("ST-11 Privacy Center isolates own shares and links to ST-12 Effective Permission Inspector", async ({
  page,
  context,
}, info) => {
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
    inv = randomUUID(),
    space = randomUUID(),
    diary = randomUUID(),
    privMedia = randomUUID(),
    sessA = randomUUID(),
    sessB = randomUUID();
  const tokA = randomBytes(32).toString("base64url");
  const tokB = randomBytes(32).toString("base64url");
  try {
    await owner.query(
      "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')",
      [a, b],
    );
    await owner.query(
      "INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,'Privacy Owner A'),($2,'Privacy Partner B')",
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
    await owner.query("BEGIN");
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
    await owner.query("COMMIT");
    await owner.query(
      "INSERT INTO account_platform.resources(id,owner_id,module,kind,access_mode) VALUES ($1,$2,'M01','diary','standard'),($3,$4,'M02','media','standard')",
      [diary, a, privMedia, b],
    );
    await owner.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(), diary, a, b, space],
    );

    // Unauthenticated returns 401 with security headers; cross-site returns 403.
    const anon = await page.request.get("/api/permissions/privacy-overview");
    expect(anon.status()).toBe(401);
    expect(anon.headers()["cache-control"]).toBe("no-store");
    expect(anon.headers()["vary"]).toContain("Cookie");
    expect(anon.headers()["x-content-type-options"]).toBe("nosniff");
    expect(anon.headers()["referrer-policy"]).toBe("no-referrer");
    expect(
      (
        await page.request.get("/api/permissions/privacy-overview", {
          headers: { "Sec-Fetch-Site": "cross-site" },
        })
      ).status(),
    ).toBe(403);
    expect(
      (await page.request.get("/api/permissions/effective?resourceId=bad")).status(),
    ).toBe(401);

    await context.addCookies([
      {
        name: "ourspace_session",
        value: `${sessA}:${tokA}`,
        url: "http://127.0.0.1:3102",
        httpOnly: true,
        sameSite: "Strict",
      },
    ]);
    await page.goto("/account/privacy");
    await expect(
      page.getByRole("heading", { name: "Trung tâm quyền riêng tư" }),
    ).toBeVisible();
    await expect(page.getByText("M01 · diary")).toBeVisible();
    await expect(page.getByText("Privacy Partner B")).toBeVisible();
    await expect(page.getByText("M02 · media")).toHaveCount(0);

    // Follow link to ST-12 Effective Permission Inspector.
    await page
      .getByRole("link", { name: /Kiểm tra & quản lý quyền/i })
      .click();
    await expect(
      page.getByRole("heading", { name: "Chủ sở hữu" }),
    ).toBeVisible();
    await expect(
      page.getByRole("list", { name: "Quyền hiệu lực theo hành động" }),
    ).toBeVisible();
    await expect(
      page.getByText("Privacy Partner B — Người xem (Đang liên kết)"),
    ).toBeVisible();
    expect(
      await page.evaluate(
        () => document.documentElement.scrollWidth <= window.innerWidth,
      ),
    ).toBe(true);
    await page.screenshot({
      path: `.local/privacy-center-${info.project.name}.png`,
      fullPage: true,
    });
  } finally {
    // Disposable DB is dropped by the test runner; revoke synthetic sessions cleanly.
    await owner
      .query(
        "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[]) AND revoked_at IS NULL",
        [[sessA, sessB]],
      )
      .catch(() => undefined);
    await owner.end();
  }
});
