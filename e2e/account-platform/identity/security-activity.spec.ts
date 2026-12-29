import { test, expect } from "@playwright/test";
import { randomBytes, randomUUID } from "node:crypto";

test("ST-24 security activity is isolated, redacted, rate-limits bad logins, and pairing create replays idempotently", async ({
  page,
  browser,
}, testInfo) => {
  const origin = process.env.APP_ORIGIN ?? "http://127.0.0.1:3102";
  const headers = { Origin: origin };
  const email = `sec-act-${randomUUID()}@ourspace.test`;
  const password = randomUUID() + "!Aa9";

  // Signed-out visit shows login prompt cleanly and API returns 401 with security headers.
  const anon = await page.request.get("/api/auth/security-activity");
  expect(anon.status()).toBe(401);
  expect(anon.headers()["cache-control"]).toBe("no-store");
  expect(anon.headers()["vary"]).toContain("Cookie");
  expect(anon.headers()["x-content-type-options"]).toBe("nosniff");
  expect(anon.headers()["referrer-policy"]).toBe("no-referrer");
  await page.goto("/account/security-activity");
  await expect(
    page.getByRole("link", { name: /Đăng nhập để xem hoạt động bảo mật/i }),
  ).toBeVisible();

  async function verifyEmail(addr: string) {
    const inbox = await (
      await page.request.get("http://127.0.0.1:55434/api/v1/messages")
    ).json();
    const mail = inbox.messages.find((m: { To: { Address: string }[] }) =>
      m.To.some((to) => to.Address === addr),
    );
    expect(Boolean(mail)).toBe(true);
    const detail = await (
      await page.request.get(`http://127.0.0.1:55434/api/v1/message/${mail.ID}`)
    ).json();
    const link = String(detail.HTML)
      .match(/http:\/\/127\.0\.0\.1:55433\/verify[^"<>\s]+/)?.[0]
      .replaceAll("&amp;", "&");
    expect(Boolean(link)).toBe(true);
    expect((await page.request.get(link!, { maxRedirects: 0 })).status()).toBe(
      303,
    );
  }

  // Signup & verify A, then confirm repeated bad logins hit 429 + Retry-After.
  expect(
    (
      await page.request.post("/api/auth/signup", {
        headers,
        data: { email, password, displayName: "Synthetic Security A" },
      })
    ).status(),
  ).toBe(202);
  await verifyEmail(email);

  let hit429 = false;
  for (let i = 0; i < 11; i++) {
    const res = await page.request.post("/api/auth/login", {
      headers,
      data: { email, password: "WrongPassword!1234" },
    });
    if (res.status() === 429) {
      hit429 = true;
      expect(Number(res.headers()["retry-after"])).toBeGreaterThan(0);
      break;
    }
    expect(res.status()).toBe(401);
  }
  expect(hit429).toBe(true);

  // Valid account OK logs in, tests idempotent POST /api/pairing/create replay + conflict + CSRF, and Partner B isolation.
  const okEmail = `sec-ok-${randomUUID()}@ourspace.test`;
  expect(
    (
      await page.request.post("/api/auth/signup", {
        headers,
        data: { email: okEmail, password, displayName: "Synthetic Security OK" },
      })
    ).status(),
  ).toBe(202);
  await verifyEmail(okEmail);
  expect(
    (
      await page.request.post("/api/auth/login", {
        headers,
        data: { email: okEmail, password },
      })
    ).status(),
  ).toBe(200);

  // Idempotent pairing create with client-supplied { id, token }.
  const proposalId = randomUUID();
  const proposalToken = randomBytes(32).toString("base64url");
  const badOrigin = await page.request.post("/api/pairing/create", {
    headers: { Origin: "https://evil.example" },
    data: { confirmed: true, id: proposalId, token: proposalToken },
  });
  expect(badOrigin.status()).toBe(403);
  const firstCreate = await page.request.post("/api/pairing/create", {
    headers,
    data: { confirmed: true, id: proposalId, token: proposalToken },
  });
  expect(firstCreate.status()).toBe(201);
  const replayCreate = await page.request.post("/api/pairing/create", {
    headers,
    data: { confirmed: true, id: proposalId, token: proposalToken },
  });
  expect(replayCreate.status()).toBe(201);
  expect((await replayCreate.json()).id).toBe(proposalId);
  const conflictCreate = await page.request.post("/api/pairing/create", {
    headers,
    data: {
      confirmed: true,
      id: proposalId,
      token: randomBytes(32).toString("base64url"),
    },
  });
  expect(conflictCreate.status()).toBe(400);
  const invalidToken = await page.request.post("/api/pairing/create", {
    headers,
    data: { confirmed: true, id: randomUUID(), token: "bad" },
  });
  expect(invalidToken.status()).toBe(400);

  // Revoke invitation and verify Partner B cannot see A's pairing.invite or login_succeeded events.
  const other = await browser.newContext({ viewport: page.viewportSize()! });
  const partner = await other.newPage();
  try {
    const bEmail = `sec-b-${randomUUID()}@ourspace.test`;
    expect(
      (
        await partner.request.post("/api/auth/signup", {
          headers,
          data: { email: bEmail, password, displayName: "Synthetic Security B" },
        })
      ).status(),
    ).toBe(202);
    await verifyEmail(bEmail);
    expect(
      (
        await partner.request.post("/api/auth/login", {
          headers,
          data: { email: bEmail, password },
        })
      ).status(),
    ).toBe(200);
    const bActivity = await (
      await partner.request.get("/api/auth/security-activity")
    ).json();
    const bTypes = new Set(
      (bActivity.events as { event_type: string }[]).map((e) => e.event_type),
    );
    expect(bTypes.has("login_succeeded")).toBe(true);
    expect(bTypes.has("pairing.invite")).toBe(false);
  } finally {
    await other.close();
  }

  await page.goto("/account/security-activity");
  await expect(
    page.getByRole("heading", { name: "Hoạt động bảo mật", exact: true }),
  ).toBeVisible();
  await expect(page.getByText("Đăng nhập thành công")).toBeVisible();
  await expect(page.getByText("Tạo lời mời ghép đôi")).toBeVisible();
  const text = await page.locator("main").innerText();
  expect(text).not.toContain(password);
  expect(text).not.toContain(okEmail);
  expect(text).not.toContain(proposalToken);
  expect(
    await page.evaluate(
      () => document.documentElement.scrollWidth <= innerWidth,
    ),
  ).toBe(true);
  await page.screenshot({
    path: `.local/security-activity-${testInfo.project.name}.png`,
    fullPage: true,
  });
});
