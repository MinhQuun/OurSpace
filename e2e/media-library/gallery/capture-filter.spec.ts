import { test, expect } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

test("Gallery filters by captured local date without fabricating missing dates", async ({
  page,
  context,
}) => {
  test.setTimeout(240_000);
  const db = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 1,
  });
  const user = randomUUID();
  const otherUser = randomUUID();
  const session = randomUUID();
  const otherSession = randomUUID();
  const token = randomBytes(32).toString("base64url");
  const otherToken = randomBytes(32).toString("base64url");
  const hash = createHash("sha256").update(token).digest("hex");
  const otherHash = createHash("sha256").update(otherToken).digest("hex");
  const marker = randomUUID();
  const prefix = `Capture filter ${marker}`;
  try {
    await db.query(
      "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')",
      [user, otherUser],
    );
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour'),($4,$5,$6,now()+interval '1 hour')",
      [session, user, hash, otherSession, otherUser, otherHash],
    );
    const matching = await db.query<{ id: string }>(
      "SELECT app_internal.register_media($1,gen_random_uuid(),$2||' photo '||n,'image/jpeg','media',gen_random_uuid(),3,repeat('a',64)) AS id FROM generate_series(1,51) n",
      [hash, prefix],
    );
    const ids = matching.rows.map((row) => row.id);
    await db.query(
      "UPDATE media_library.media SET captured_local_at='2020-06-15 23:58:00'::timestamp,captured_offset_minutes=420,captured_provenance='exif:DateTimeOriginal',created_at='2020-06-15 10:00:00+00',memory_date='2020-06-15',memory_date_set_by=$2,memory_date_set_at=clock_timestamp() WHERE id=ANY($1::uuid[])",
      [ids, user],
    );
    await db.query(
      "UPDATE media_library.media SET created_at=CASE WHEN id=ANY($2::uuid[]) THEN '2020-12-31 17:01:00+00'::timestamptz ELSE '2020-12-31 16:59:00+00'::timestamptz END WHERE id=ANY($1::uuid[])",
      [ids, ids.slice(0, 25)],
    );
    const unknownId = (
      await db.query(
        "SELECT app_internal.register_media($1,gen_random_uuid(),$2||' unknown date','image/jpeg','media',gen_random_uuid(),3,repeat('b',64)) AS id",
        [hash, prefix],
      )
    ).rows[0].id as string;
    const outsideId = (
      await db.query(
        "SELECT app_internal.register_media($1,gen_random_uuid(),$2||' next day','image/jpeg','media',gen_random_uuid(),3,repeat('c',64)) AS id",
        [hash, prefix],
      )
    ).rows[0].id as string;
    await db.query(
      "UPDATE media_library.media SET captured_local_at='2020-06-16 00:01:00'::timestamp,captured_offset_minutes=NULL,captured_provenance='exif:DateTimeOriginal',created_at='2020-06-15 10:00:00+00',memory_date='2020-06-15',memory_date_set_by=$2,memory_date_set_at=clock_timestamp() WHERE id=$1",
      [outsideId, user],
    );
    await db.query(
      "UPDATE media_library.media SET created_at='2020-12-31 17:01:00+00' WHERE id=ANY($1::uuid[])",
      [[unknownId, outsideId]],
    );
    const hiddenId = (
      await db.query(
        "SELECT app_internal.register_media($1,gen_random_uuid(),$2||' private to other user','image/jpeg','media',gen_random_uuid(),3,repeat('d',64)) AS id",
        [otherHash, prefix],
      )
    ).rows[0].id as string;
    await db.query(
      "UPDATE media_library.media SET captured_local_at='2020-06-15 23:59:00'::timestamp,captured_offset_minutes=420,captured_provenance='exif:DateTimeOriginal' WHERE id=$1",
      [hiddenId],
    );
    const unknown = await db.query<{ captured_local_at: string | null }>(
      "SELECT captured_local_at FROM media_library.media WHERE id=$1",
      [unknownId],
    );
    expect(unknown.rows[0].captured_local_at).toBeNull();
    await context.addCookies([
      {
        name: "ourspace_session",
        value: session + ":" + token,
        url: "http://127.0.0.1:3103",
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    await page.goto("/media");
    const gallery = page.locator('section[aria-label="Thư viện media"]');
    const cards = gallery.locator("li");
    const groups = gallery.getByTestId("media-date-group");
    await expect(cards).toHaveCount(50, { timeout: 20_000 });
    await expect(groups).toHaveCount(2);
    const sortResults = await page.evaluate(async () => {
      const results: Record<string, { ids: string[]; missing: boolean[] }> = {};
      for (const sortBy of ["memory", "captured", "uploaded", "name", "updated"]) {
        const first = await fetch(
          `/api/media/list?sortBy=${sortBy}&timezone=Asia%2FHo_Chi_Minh`,
          { cache: "no-store" },
        ).then((response) => response.json());
        const second = await fetch(
          `/api/media/list?sortBy=${sortBy}&timezone=Asia%2FHo_Chi_Minh&after=${encodeURIComponent(first.nextCursor)}`,
          { cache: "no-store" },
        ).then((response) => response.json());
        results[sortBy] = {
          ids: [...first.media, ...second.media].map((item) => item.id),
          missing: [...first.media, ...second.media].map(
            (item) => item.timelineMissing,
          ),
        };
      }
      const changedBasis = await fetch(
        `/api/media/list?sortBy=captured&timezone=Asia%2FHo_Chi_Minh&after=${encodeURIComponent((await fetch("/api/media/list?sortBy=memory&timezone=Asia%2FHo_Chi_Minh", { cache: "no-store" }).then((response) => response.json())).nextCursor)}`,
        { cache: "no-store" },
      );
      return { results, changedBasis: changedBasis.status };
    });
    for (const sortBy of ["memory", "captured", "uploaded", "name", "updated"]) {
      expect(sortResults.results[sortBy].ids).toHaveLength(53);
      expect(new Set(sortResults.results[sortBy].ids).size).toBe(53);
      expect(sortResults.results[sortBy].missing.filter(Boolean)).toHaveLength(
        ["uploaded", "name", "updated"].includes(sortBy) ? 0 : 1,
      );
      expect(sortResults.results[sortBy].missing.at(-1)).toBe(
        ["uploaded", "name", "updated"].includes(sortBy) ? false : true,
      );
      expect(sortResults.results[sortBy].ids).not.toContain(hiddenId);
    }
    expect(sortResults.changedBasis).toBe(400);
    for (const basis of ["memory", "captured", "name", "updated", "uploaded"]) {
      const response = page.waitForResponse(
        (candidate) =>
          candidate.url().includes(`/api/media/list?sortBy=${basis}`) &&
          candidate.status() === 200,
      );
      await page.getByLabel("Sắp xếp theo ngày", { exact: true }).selectOption(basis);
      await response;
      await expect(cards).toHaveCount(50, { timeout: 20_000 });
    }
    await page.getByLabel("Nhóm media theo ngày", { exact: true }).selectOption("month");
    await expect(groups).toHaveCount(2);
    await page.getByLabel("Nhóm media theo ngày", { exact: true }).selectOption("year");
    await expect(groups).toHaveCount(2);
    await page.getByLabel("Nhóm media theo ngày", { exact: true }).selectOption("day");
    await db.query(
      "UPDATE media_library.media SET created_at='2020-06-15 10:00:00+00' WHERE id=ANY($1::uuid[])",
      [[...ids, unknownId, outsideId]],
    );
    await page.getByLabel("Từ khóa", { exact: true }).fill(prefix);
    await page.getByLabel("Ngày kỷ niệm từ", { exact: true }).fill("2020-06-15");
    await page.getByLabel("Ngày kỷ niệm đến", { exact: true }).fill("2020-06-15");
    await page.getByLabel("Ngày chụp từ", { exact: true }).fill("2020-06-15");
    await page.getByLabel("Ngày chụp đến", { exact: true }).fill("2020-06-15");
    await page.getByLabel("Ngày tải lên từ", { exact: true }).fill("2020-06-15");
    await page.getByLabel("Ngày tải lên đến", { exact: true }).fill("2020-06-15");
    await page.getByLabel("Múi giờ ngày tải lên", { exact: true }).selectOption("UTC");
    const firstPageResponse = page.waitForResponse(
      (response) =>
        response.url().includes("/api/media/list?") && response.status() === 200,
    );
    await page.getByRole("button", { name: "Áp dụng tìm kiếm" }).click();
    const firstPage = await (await firstPageResponse).json();
    await expect(cards).toHaveCount(50);
    expect(firstPage.nextCursor).toBeTruthy();
    await expect(cards.filter({ hasText: "unknown date" })).toHaveCount(0);
    await expect(cards.filter({ hasText: "next day" })).toHaveCount(0);
    await expect(cards.filter({ hasText: "private to other user" })).toHaveCount(0);
    const changedScopeStatus = await page.evaluate(
      async ({ cursor }) =>
        (
          await fetch(
            `/api/media/list?after=${encodeURIComponent(cursor)}&capturedFrom=2020-06-16`,
            { cache: "no-store" },
          )
        ).status,
      { cursor: firstPage.nextCursor as string },
    );
    expect(changedScopeStatus).toBe(400);
    await page.getByRole("button", { name: "Xem thêm media" }).click();
    await expect(cards).toHaveCount(51);
    await expect(groups).toHaveCount(1);

    await page.getByLabel("Ngày chụp từ", { exact: true }).fill("2020-06-16");
    await page.getByLabel("Ngày chụp đến", { exact: true }).fill("2020-06-16");
    await page.getByRole("button", { name: "Áp dụng tìm kiếm" }).click();
    await expect(cards).toHaveCount(1);
    await expect(cards.filter({ hasText: "next day" })).toHaveCount(1);
    await expect(cards.filter({ hasText: "unknown date" })).toHaveCount(0);
  } finally {
    await db.query(
      "UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=ANY($1::uuid[])",
      [[session, otherSession]],
    );
    await db.end();
  }
});
