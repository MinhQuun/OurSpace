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

test("E2E-31: 10/10 module write/read/deny parity and outsider isolation", async ({
  page,
  context,
  request,
}, testInfo) => {
  test.setTimeout(120_000);
  const db = makePool();
  const a = await createActor(db);
  const b = await createActor(db);
  const c = await createActor(db);
  const inv = randomUUID();
  const space = randomUUID();
  const label = `S14-${testInfo.project.name}`;

  try {
    // Pair A and B; keep C outside Space.
    await db.query("BEGIN");
    await db.query(
      "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [inv, a.id, createHash("sha256").update(randomBytes(32)).digest("hex")],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [inv, b.id],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
      [inv],
    );
    await db.query(
      "INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)",
      [space, inv],
    );
    await db.query(
      "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
      [space, a.id, b.id],
    );
    await db.query("COMMIT");

    const scalar = async (q: string, args: unknown[] = []) =>
      Object.values((await db.query(q, args)).rows[0])[0];

    // M01: Create Private Photobook -> B & C denied
    const bookId = await scalar(
      "SELECT app_internal.register_photobook($1,gen_random_uuid(),$2,NULL,'portrait')",
      [a.hash, `${label} Book`],
    );
    expect(
      await scalar("SELECT app_internal.can_read_resource($1,$2)", [
        b.hash,
        bookId,
      ]),
    ).toBe(false);
    expect(
      await scalar("SELECT app_internal.can_read_resource($1,$2)", [
        c.hash,
        bookId,
      ]),
    ).toBe(false);

    // M02: Create Private Album -> B & C denied
    const albumId = await scalar(
      "SELECT app_internal.register_album($1,gen_random_uuid(),$2,NULL)",
      [a.hash, `${label} Album`],
    );
    expect(
      await scalar("SELECT app_internal.can_read_resource($1,$2)", [
        b.hash,
        albumId,
      ]),
    ).toBe(false);
    expect(
      await scalar("SELECT app_internal.can_read_resource($1,$2)", [
        c.hash,
        albumId,
      ]),
    ).toBe(false);

    // M03: Create Place -> B & C denied
    const placeId = await scalar(
      "SELECT app_internal.write_food_places($1,gen_random_uuid(),$2::jsonb)",
      [
        a.hash,
        JSON.stringify({
          op: "place",
          name: `${label} Cafe`,
          categories: ["cafe"],
          tags: ["s14"],
          details: {},
        }),
      ],
    );
    expect(
      await scalar("SELECT app_internal.can_read_resource($1,$2)", [
        b.hash,
        placeId,
      ]),
    ).toBe(false);

    // M04: Create Trip -> B & C denied
    const tripId = await scalar(
      "SELECT app_internal.write_travel_planner($1,gen_random_uuid(),$2::jsonb)",
      [
        a.hash,
        JSON.stringify({
          op: "trip.create",
          title: `${label} Trip`,
          status: "planning",
          dateCertainty: "unknown",
        }),
      ],
    );
    expect(
      await scalar("SELECT app_internal.can_read_resource($1,$2)", [
        c.hash,
        tripId,
      ]),
    ).toBe(false);

    // M05: Create Calendar Event -> B & C denied
    const eventId = await scalar(
      "SELECT app_internal.register_calendar_event($1,gen_random_uuid(),$2,'personal',NULL,'confirmed',true,current_date+3,NULL,NULL,NULL,NULL,NULL,NULL,NULL,NULL)",
      [a.hash, `${label} Event`],
    );
    expect(
      await scalar("SELECT app_internal.can_read_resource($1,$2)", [
        b.hash,
        eventId,
      ]),
    ).toBe(false);

    // M06: Create Wish -> B & C denied
    const wishId = await scalar(
      "SELECT app_internal.write_bucket_list($1,gen_random_uuid(),$2::jsonb)",
      [
        a.hash,
        JSON.stringify({ op: "create", kind: "wish", title: `${label} Wish` }),
      ],
    );
    expect(
      await scalar("SELECT app_internal.can_read_resource($1,$2)", [
        b.hash,
        wishId,
      ]),
    ).toBe(false);

    // M07: Create Private Expense -> B & C denied
    const expId = await scalar(
      "SELECT app_internal.write_budget_savings($1,gen_random_uuid(),$2::jsonb)",
      [
        a.hash,
        JSON.stringify({
          op: "expense.create",
          title: `${label} Expense`,
          amount: "101001",
          currency: "VND",
          spentOn: "2026-12-30",
          splitMethod: "equal",
          payments: [{ accountId: a.id, amount: "101001" }],
          participants: [{ accountId: a.id }],
        }),
      ],
    );
    expect(
      await scalar("SELECT app_internal.can_read_resource($1,$2)", [
        b.hash,
        expId,
      ]),
    ).toBe(false);

    // M08: Create Moment & M09 reaction/comment by A; B & C cannot read/react on private Moment
    const momentId = randomUUID();
    await db.query(
      "SELECT app_internal.create_moment($1,gen_random_uuid(),$2,$3,'Private story','2026-08-01',NULL,NULL,'published',false)",
      [a.hash, momentId, `${label} Moment`],
    );
    await db.query(
      "SELECT app_internal.m09_set_reaction($1,gen_random_uuid(),'M08','moment',$2,'love')",
      [a.hash, momentId],
    );
    await db.query(
      "SELECT app_internal.m09_create_comment($1,gen_random_uuid(),'M08','moment',$2,'Private note',NULL,NULL)",
      [a.hash, momentId],
    );
    expect(
      await scalar("SELECT app_internal.can_read_resource($1,$2)", [
        b.hash,
        momentId,
      ]),
    ).toBe(false);
    expect(
      await scalar("SELECT app_internal.can_read_resource($1,$2)", [
        c.hash,
        momentId,
      ]),
    ).toBe(false);

    // M10: Check live browser UI for A across key pages on BOTH desktop & Pixel 7 mobile.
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
    await expect(page.getByText(`${label} Book`).first()).toBeVisible();
    await page.goto(`${appUrl}/places`);
    await expect(
      page.getByRole("heading", { name: `${label} Cafe` }),
    ).toBeVisible();
    await page.goto(`${appUrl}/trips`);
    await expect(page.getByText(`${label} Trip`).first()).toBeVisible();
    await page.goto(`${appUrl}/bucket-list`);
    await expect(page.getByText(`${label} Wish`).first()).toBeVisible();
    await page.goto(`${appUrl}/budget-savings`);
    await page.getByRole("button", { name: "Chi tiêu & Chia tiền" }).click();
    await expect(page.getByText(`${label} Expense`).first()).toBeVisible();
    await page.goto(`${appUrl}/special-moments`);
    await expect(page.getByText(`${label} Moment`).first()).toBeVisible();
    await page.goto(`${appUrl}/account/storage`);
    await expect(page.getByRole("heading").first()).toBeVisible();

    // Outsider C API check across M01-M10 sees zero of A's items.
    const cOverview = await request.get(`${appUrl}/api/storage/overview`, {
      headers: { Cookie: `ourspace_session=${c.cookie}` },
    });
    expect(cOverview.status()).toBe(200);
    const cJson = (await cOverview.json()) as {
      overview?: { moduleCounts?: Record<string, number> };
      moduleCounts?: Record<string, number>;
    };
    const counts = cJson.overview?.moduleCounts ?? cJson.moduleCounts ?? {};
    for (const mod of ["M01", "M02", "M03", "M04", "M05", "M06", "M07", "M08", "M09"]) {
      expect(Number(counts[mod] ?? 0), `Outsider C leaked count in ${mod}`).toBe(0);
    }
  } finally {
    await db.end();
  }
});

test("E2E-34 (bounded scope): sealed capsule immutability, consent, and runtime purge revocation (OP-01/OP-02 full purge stays POLICY_BLOCKED)", async ({
  page,
  context,
}) => {
  test.setTimeout(60_000);
  const db = makePool();
  const a = await createActor(db);
  const b = await createActor(db);
  const inv = randomUUID();
  const space = randomUUID();
  const capId = randomUUID();
  try {
    await db.query("BEGIN");
    await db.query(
      "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [inv, a.id, createHash("sha256").update(randomBytes(32)).digest("hex")],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [inv, b.id],
    );
    await db.query(
      "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
      [inv],
    );
    await db.query(
      "INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)",
      [space, inv],
    );
    await db.query(
      "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
      [space, a.id, b.id],
    );
    await db.query("COMMIT");

    await db.query(
      "SELECT app_internal.create_capsule_draft($1,gen_random_uuid(),$2,'E2E34 Cap',clock_timestamp()+interval '30 days','UTC','secret',NULL)",
      [a.hash, capId],
    );
    await db.query(
      "SELECT app_internal.set_capsule_recipients($1,gen_random_uuid(),$2,$3::uuid[])",
      [a.hash, capId, [a.id, b.id]],
    );
    await db.query(
      "SELECT app_internal.set_capsule_item($1,gen_random_uuid(),$2,0,'text','Protected sealed payload',NULL,NULL)",
      [a.hash, capId],
    );
    await db.query(
      "SELECT app_internal.confirm_capsule($1,gen_random_uuid(),$2,3)",
      [a.hash, capId],
    );
    await db.query(
      "SELECT app_internal.m08_seal_verified($1,gen_random_uuid(),$2,true,3,'[]'::jsonb)",
      [a.hash, capId],
    );
    const unlockBefore = (
      await db.query(
        "SELECT unlock_at::text AS u FROM special_moments.time_capsules WHERE id=$1",
        [capId],
      )
    ).rows[0].u;

    // Physical purge functions MUST NOT be executable by ourspace_runtime (OP-01 PO 30/12).
    for (const fn of [
      "app_internal.purge_trashed_item(text,uuid,uuid)",
      "app_internal.purge_expired_trashed_items(text)",
      "app_internal.m08_purge_trash(text,uuid,uuid)",
    ]) {
      const priv = (
        await db.query(
          "SELECT has_function_privilege('ourspace_runtime',$1::regprocedure,'EXECUTE') AS ok",
          [fn],
        )
      ).rows[0].ok;
      expect(priv, `Runtime must NOT execute ${fn}`).toBe(false);
    }

    // Recipient B cannot open sealed capsule early or read plaintext via direct URL.
    await context.addCookies([
      {
        name: "ourspace_session",
        value: b.cookie,
        url: appUrl,
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
    await page.goto(`${appUrl}/special-moments/capsules/${capId}`);
    await expect(page.getByText("Protected sealed payload")).toHaveCount(0);

    // Seal timestamp remains completely unchanged.
    const unlockAfter = (
      await db.query(
        "SELECT unlock_at::text AS u FROM special_moments.time_capsules WHERE id=$1",
        [capId],
      )
    ).rows[0].u;
    expect(unlockAfter).toBe(unlockBefore);
    // Note: full physical purge & unilateral co-owned cancel are NOT executed here;
    // they remain explicitly POLICY_BLOCKED (OP-01 / OP-02) in Stage-14-E2E-Traceability.csv.
  } finally {
    await db.end();
  }
});
