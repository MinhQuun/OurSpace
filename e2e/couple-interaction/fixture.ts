import type { Browser, BrowserContext, Page } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";

export const ORIGIN = "http://127.0.0.1:3103";

export type PairedFixture = {
  db: Pool;
  spaceId: string;
  accounts: [string, string];
  sessions: [string, string];
  hashes: [string, string];
  partnerContext: BrowserContext;
  partnerPage: Page;
  cleanup: () => Promise<void>;
};

export function createPool(): Pool {
  return new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 2,
  });
}

export async function setupPairedAccounts(
  browser: Browser,
  page: Page,
  context: BrowserContext,
): Promise<PairedFixture> {
  const db = createPool();
  const accounts: [string, string] = [randomUUID(), randomUUID()];
  const sessions: [string, string] = [randomUUID(), randomUUID()];
  const tokens = accounts.map(() => randomBytes(32).toString("base64url"));
  const hashes: [string, string] = [
    createHash("sha256").update(tokens[0]).digest("hex"),
    createHash("sha256").update(tokens[1]).digest("hex"),
  ];
  const partnerContext = await browser.newContext({
    viewport: page.viewportSize()!,
  });
  const partnerPage = await partnerContext.newPage();

  await db.query(
    "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')",
    accounts,
  );
  for (let i = 0; i < 2; i++) {
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
      [sessions[i], accounts[i], hashes[i]],
    );
    await [context, partnerContext][i].addCookies([
      {
        name: "ourspace_session",
        value: `${sessions[i]}:${tokens[i]}`,
        url: ORIGIN,
        httpOnly: true,
        sameSite: "Lax",
      },
    ]);
  }
  const invitation = randomUUID();
  const spaceId = randomUUID();
  await db.query("BEGIN");
  await db.query(
    "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
    [invitation, accounts[0], randomBytes(32).toString("hex")],
  );
  await db.query(
    "UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
    [invitation, accounts[1]],
  );
  await db.query(
    "UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1",
    [invitation],
  );
  await db.query(
    "INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)",
    [spaceId, invitation],
  );
  await db.query(
    "INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)",
    [spaceId, accounts[0], accounts[1]],
  );
  await db.query("COMMIT");

  // Grant display names so mentions and threads show friendly labels
  for (const [idx, label] of ["Alice M09", "Bob M09"].entries()) {
    await db.query(
      "INSERT INTO account_platform.profiles(user_id,display_name) VALUES ($1,$2) ON CONFLICT (user_id) DO UPDATE SET display_name=EXCLUDED.display_name",
      [accounts[idx], label],
    );
    await db.query(
      "INSERT INTO account_platform.profile_field_grants(id,profile_id,field,grantee_id,space_id) VALUES ($1,$2,'display_name',$3,$4) ON CONFLICT DO NOTHING",
      [randomUUID(), accounts[idx], accounts[1 - idx], spaceId],
    );
  }

  return {
    db,
    spaceId,
    accounts,
    sessions,
    hashes,
    partnerContext,
    partnerPage,
    cleanup: async () => {
      await partnerContext.close();
      await db.end();
    },
  };
}

export async function grantResource(
  db: Pool,
  resourceId: string,
  ownerId: string,
  granteeId: string,
  spaceId: string,
  role: "viewer" | "editor" = "viewer",
) {
  await db.query(
    "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,$6) ON CONFLICT DO NOTHING",
    [randomUUID(), resourceId, ownerId, granteeId, spaceId, role],
  );
}

export async function setCapability(
  ctx: BrowserContext,
  sourceModule: string,
  targetType: string,
  targetId: string,
  granteeId: string,
  canReact: boolean,
  canComment: boolean,
  expectedVersion = 0,
) {
  return ctx.request.post(`${ORIGIN}/api/couple-interaction/settings`, {
    headers: { origin: ORIGIN },
    data: {
      action: "capability",
      commandId: randomUUID(),
      sourceModule,
      targetType,
      targetId,
      granteeId,
      canReact,
      canComment,
      expectedVersion,
    },
  });
}

export async function setMode(
  ctx: BrowserContext,
  sourceModule: string,
  targetType: string,
  targetId: string,
  mode: "both" | "reactions_only" | "comments_only" | "read_only",
  expectedVersion = 0,
) {
  return ctx.request.post(`${ORIGIN}/api/couple-interaction/settings`, {
    headers: { origin: ORIGIN },
    data: {
      action: "mode",
      commandId: randomUUID(),
      sourceModule,
      targetType,
      targetId,
      mode,
      expectedVersion,
    },
  });
}

export async function createSharedMoment(
  db: Pool,
  ownerHash: string,
  _ownerId: string,
  _partnerId: string,
  _spaceId: string,
  title: string,
  shared = true,
): Promise<string> {
  const id = randomUUID();
  await db.query(
    "SELECT app_internal.create_moment($1,$2,$3,$4,'Moment body for M09 E2E','2026-12-01',NULL,NULL,'published',$5)",
    [ownerHash, randomUUID(), id, title, shared],
  );
  return id;
}
