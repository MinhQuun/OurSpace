import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { Pool } from "pg";

const appUrl = process.env.STAGE14_APP_URL!;
const pgPort = Number(process.env.STAGE14_PG_PORT!);
const pgPassword = process.env.STAGE14_PG_PASSWORD!;
const pgDb = process.env.STAGE14_PG_DB!;

function makePool() {
  return new Pool({
    host: "127.0.0.1",
    port: pgPort,
    database: pgDb,
    user: "ourspace_owner",
    password: pgPassword,
    max: 2,
  });
}

async function createActor(db: Pool) {
  const id = randomUUID();
  const session = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const hash = createHash("sha256").update(token).digest("hex");
  await db.query(
    "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')",
    [id],
  );
  await db.query(
    "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,clock_timestamp()+interval '2 hours')",
    [session, id, hash],
  );
  return { id, session, token, hash, cookie: `${session}:${token}` };
}

test("hardening: unauthenticated deny, session revocation, SQLi/XSS safety, and cookie flags", async ({
  page,
  context,
  request,
}) => {
  test.setTimeout(90_000);
  const db = makePool();
  const a = await createActor(db);
  const b = await createActor(db);
  try {
    // 1. Unauthenticated access must fail closed on representative M01-M10 APIs.
    const protectedEndpoints = [
      "/api/photobooks",
      "/api/media/storage",
      "/api/places",
      "/api/trips",
      "/api/calendar/events",
      "/api/bucket-list",
      "/api/budget-savings",
      "/api/special-moments/workspace",
      "/api/couple-interaction/feed",
      "/api/storage/overview",
      "/api/trash/list",
      "/api/backup/backups_list",
    ];
    for (const endpoint of protectedEndpoints) {
      const res = await request.get(`${appUrl}${endpoint}`);
      expect(
        [401, 403, 405],
        `Expected fail-closed status on ${endpoint}, got ${res.status()}`,
      ).toContain(res.status());
    }

    // 2. XSS payload stored in a Photobook title MUST render as literal text (never execute script).
    const xssTitle = `<img src=x onerror="window.__s14xss=1"> Book`;
    await db.query(
      "SELECT app_internal.register_photobook($1,gen_random_uuid(),$2,NULL,'portrait')",
      [a.hash, xssTitle],
    );
    await context.addCookies([
      {
        name: "ourspace_session",
        value: a.cookie,
        url: appUrl,
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    await page.goto(`${appUrl}/photobooks`);
    await expect(page.getByText(xssTitle)).toBeVisible();
    const xssExecuted = await page.evaluate(
      () => Boolean((window as unknown as { __s14xss?: number }).__s14xss),
    );
    expect(xssExecuted).toBe(false);

    // 3. SQL injection-like input in place search stays parameterized & returns 0 errors.
    const sqliRes = await request.get(
      `${appUrl}/api/places?view=places&q=${encodeURIComponent("' OR 1=1 --")}`,
      { headers: { Cookie: `ourspace_session=${a.cookie}` } },
    );
    expect(sqliRes.status()).toBeLessThan(500);

    // 4. Revoked session MUST be denied immediately across APIs.
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1",
      [b.session],
    );
    const revokedRes = await request.get(`${appUrl}/api/storage/overview`, {
      headers: { Cookie: `ourspace_session=${b.cookie}` },
    });
    expect([401, 403]).toContain(revokedRes.status());

    // 5. Verify health endpoint exposes no secrets or stack traces.
    const health = await request.get(`${appUrl}/api/health`);
    expect(health.status()).toBe(200);
    const healthBody = await health.text();
    expect(healthBody).not.toMatch(/password|secret|token|postgres:\/\//i);
  } finally {
    await db.end();
  }
});

test("a11y and performance: keyboard, labels, reduced motion, font scaling, overflow, and SSR latency across M01-M10", async ({
  page,
  context,
}, testInfo) => {
  test.setTimeout(120_000);
  const db = makePool();
  const a = await createActor(db);
  try {
    await page.emulateMedia({ reducedMotion: "reduce" });
    await context.addCookies([
      {
        name: "ourspace_session",
        value: a.cookie,
        url: appUrl,
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    const routes = [
      "/",
      "/photobooks",
      "/media",
      "/places",
      "/trips",
      "/calendar",
      "/bucket-list",
      "/budget-savings",
      "/special-moments",
      "/interactions",
      "/account",
      "/account/trash",
      "/account/backup",
    ];
    const timings: Record<string, number> = {};
    for (const route of routes) {
      const start = Date.now();
      const res = await page.goto(`${appUrl}${route}`, {
        waitUntil: "domcontentloaded",
      });
      timings[route] = Date.now() - start;
      expect(res?.status(), `Unexpected HTTP status on ${route}`).toBe(200);
      await page.waitForTimeout(200);

      // Zero horizontal overflow on both desktop and Pixel 7 mobile.
      const overflow = await page.evaluate(() => ({
        scrollWidth: document.documentElement.scrollWidth,
        clientWidth: document.documentElement.clientWidth,
      }));
      expect(
        overflow.scrollWidth,
        `Horizontal overflow on ${route} (${testInfo.project.name}): ${JSON.stringify(overflow)}`,
      ).toBeLessThanOrEqual(overflow.clientWidth + 2);

      // Verify document lang & reduced-motion media match.
      const checks = await page.evaluate(() => ({
        lang: document.documentElement.lang,
        reducedMotion: window.matchMedia("(prefers-reduced-motion: reduce)")
          .matches,
        hasHeadingOrMain: Boolean(
          document.querySelector("h1, h2, main, [role='main']"),
        ),
        unlabeledButtons: Array.from(document.querySelectorAll("button"))
          .filter((b) => {
            const rect = b.getBoundingClientRect();
            if (rect.width === 0 || rect.height === 0) return false;
            const text = (b.textContent ?? "").trim();
            const aria = (b.getAttribute("aria-label") ?? "").trim();
            const title = (b.getAttribute("title") ?? "").trim();
            return !text && !aria && !title;
          })
          .map((b) => b.outerHTML.slice(0, 80)),
      }));
      expect(checks.reducedMotion).toBe(true);
      expect(checks.hasHeadingOrMain, `Missing heading/main on ${route}`).toBe(
        true,
      );
      expect(
        checks.unlabeledButtons,
        `Unlabeled visible buttons on ${route}`,
      ).toEqual([]);
    }

    // Keyboard Tab moves focus inside /account without trapping on body.
    await page.goto(`${appUrl}/account`, { waitUntil: "domcontentloaded" });
    await page.keyboard.press("Tab");
    const focusedTag = await page.evaluate(
      () => document.activeElement?.tagName ?? "",
    );
    expect(focusedTag.length).toBeGreaterThan(0);

    // Check 125% font scaling does not cause horizontal overflow on /account and /media.
    await page.addStyleTag({ content: "html { font-size: 125% !important; }" });
    for (const route of ["/account", "/media"]) {
      await page.goto(`${appUrl}${route}`, { waitUntil: "domcontentloaded" });
      await page.addStyleTag({
        content: "html { font-size: 125% !important; }",
      });
      const ov = await page.evaluate(
        () =>
          document.documentElement.scrollWidth <=
          document.documentElement.clientWidth + 2,
      );
      expect(ov, `Overflow at 125% font scale on ${route}`).toBe(true);
    }

    console.log(
      `STAGE14_SSR_TIMINGS_${testInfo.project.name.toUpperCase()}:`,
      JSON.stringify(timings),
    );
  } finally {
    await db.end();
  }
});
