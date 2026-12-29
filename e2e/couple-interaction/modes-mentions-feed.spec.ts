import { expect, test } from "@playwright/test";
import { randomUUID } from "node:crypto";
import {
  ORIGIN,
  createSharedMoment,
  setCapability,
  setMode,
  setupPairedAccounts,
} from "./fixture";

test("QA-10, QA-11, QA-12, QA-13, QA-14, QA-22: mentions ACL, reaction coalescing, notification privacy, 4 modes, feed revoke", async ({
  browser,
  page,
  context,
}) => {
  const fx = await setupPairedAccounts(browser, page, context);
  try {
    // QA-10: Private Trip — mention B grants zero access & sends zero notifications
    const tripId = randomUUID();
    await fx.db.query("BEGIN");
    await fx.db.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M04','trip',$2)",
      [tripId, fx.accounts[0]],
    );
    await fx.db.query(
      "INSERT INTO travel_planner.trips(id,title,status) VALUES ($1,'M09 Private Trip','planning')",
      [tripId],
    );
    await fx.db.query("COMMIT");
    const mentionRes = await context.request.get(
      `${ORIGIN}/api/couple-interaction/mentions?sourceModule=M04&targetType=trip&targetId=${tripId}`,
    );
    expect(mentionRes.status()).toBe(200);
    expect(((await mentionRes.json()) as { candidates: unknown[] }).candidates).toEqual([]);

    const privComment = await context.request.post(
      `${ORIGIN}/api/couple-interaction/comments`,
      {
        headers: { origin: ORIGIN },
        data: {
          action: "create",
          commandId: randomUUID(),
          sourceModule: "M04",
          targetType: "trip",
          targetId: tripId,
          body: "@Bob secret trip",
          mentionedAccountIds: [fx.accounts[1]],
        },
      },
    );
    expect(privComment.status()).toBe(201);
    expect(
      ((await privComment.json()) as { comment: { mentions: string[] } }).comment.mentions,
    ).toEqual([]);
    const bTripNotifs = await fx.partnerContext.request.get(
      `${ORIGIN}/api/notifications/list?limit=20`,
    );
    expect(await bTripNotifs.text()).not.toContain("M09 Private Trip");

    // QA-14: All 4 interaction modes on shared Moment
    const momentId = await createSharedMoment(
      fx.db,
      fx.hashes[0],
      fx.accounts[0],
      fx.accounts[1],
      fx.spaceId,
      "Mode Test Moment",
      true,
    );
    await setCapability(context, "M08", "moment", momentId, fx.accounts[1], true, true, 0);

    // reactions_only
    let modeRes = await setMode(context, "M08", "moment", momentId, "reactions_only", 0);
    expect(modeRes.status()).toBe(200);
    const blockedComment = await fx.partnerContext.request.post(
      `${ORIGIN}/api/couple-interaction/comments`,
      {
        headers: { origin: ORIGIN },
        data: {
          action: "create",
          commandId: randomUUID(),
          sourceModule: "M08",
          targetType: "moment",
          targetId: momentId,
          body: "Should be blocked",
        },
      },
    );
    expect(blockedComment.status()).toBe(403);
    expect(
      (
        await fx.partnerContext.request.post(
          `${ORIGIN}/api/couple-interaction/reactions`,
          {
            headers: { origin: ORIGIN },
            data: {
              commandId: randomUUID(),
              sourceModule: "M08",
              targetType: "moment",
              targetId: momentId,
              reactionType: "love",
            },
          },
        )
      ).status(),
    ).toBe(200);

    // comments_only
    modeRes = await setMode(context, "M08", "moment", momentId, "comments_only", 1);
    expect(modeRes.status()).toBe(200);
    expect(
      (
        await fx.partnerContext.request.post(
          `${ORIGIN}/api/couple-interaction/reactions`,
          {
            headers: { origin: ORIGIN },
            data: {
              commandId: randomUUID(),
              sourceModule: "M08",
              targetType: "moment",
              targetId: momentId,
              reactionType: "haha",
            },
          },
        )
      ).status(),
    ).toBe(403);
    expect(
      (
        await fx.partnerContext.request.post(
          `${ORIGIN}/api/couple-interaction/comments`,
          {
            headers: { origin: ORIGIN },
            data: {
              action: "create",
              commandId: randomUUID(),
              sourceModule: "M08",
              targetType: "moment",
              targetId: momentId,
              body: "Allowed in comments_only",
            },
          },
        )
      ).status(),
    ).toBe(201);

    // read_only
    modeRes = await setMode(context, "M08", "moment", momentId, "read_only", 2);
    expect(modeRes.status()).toBe(200);
    expect(
      (
        await fx.partnerContext.request.post(
          `${ORIGIN}/api/couple-interaction/comments`,
          {
            headers: { origin: ORIGIN },
            data: {
              action: "create",
              commandId: randomUUID(),
              sourceModule: "M08",
              targetType: "moment",
              targetId: momentId,
              body: "Blocked in read_only",
            },
          },
        )
      ).status(),
    ).toBe(403);

    // back to both for QA-11
    modeRes = await setMode(context, "M08", "moment", momentId, "both", 3);
    expect(modeRes.status()).toBe(200);

    // QA-11: Rapid reaction changes coalesce into single unread notification
    for (const reactionType of ["love", "adore", "touched"]) {
      const rr = await context.request.post(
        `${ORIGIN}/api/couple-interaction/reactions`,
        {
          headers: { origin: ORIGIN },
          data: {
            commandId: randomUUID(),
            sourceModule: "M08",
            targetType: "moment",
            targetId: momentId,
            reactionType,
          },
        },
      );
      expect(rr.status()).toBe(200);
    }
    const notifCount = await fx.db.query<{ c: string }>(
      "SELECT count(*)::text AS c FROM account_platform.notifications WHERE recipient_id=$1 AND source_module='M09' AND source_id=$2 AND notification_type='m09_reaction' AND read_at IS NULL",
      [fx.accounts[1], momentId],
    );
    expect(notifCount.rows[0].c).toBe("1");

    // QA-12: Reading a notification for a delivered Love Letter does NOT mark letter opened
    const letterId = randomUUID();
    await fx.db.query(
      "SELECT app_internal.create_letter($1,$2,$3,'QA-12 Letter','Secret body')",
      [fx.hashes[0], randomUUID(), letterId],
    );
    await fx.db.query(
      "SELECT app_internal.m08_letter_action($1,$2,$3,'send',$4,1)",
      [fx.hashes[0], randomUUID(), letterId, fx.accounts[1]],
    );
    const letterComment = await context.request.post(
      `${ORIGIN}/api/couple-interaction/comments`,
      {
        headers: { origin: ORIGIN },
        data: {
          action: "create",
          commandId: randomUUID(),
          sourceModule: "M08",
          targetType: "letter",
          targetId: letterId,
          body: "Nhớ đọc thư nhé @Bob",
          mentionedAccountIds: [fx.accounts[1]],
        },
      },
    );
    expect(letterComment.status()).toBe(201);
    const letterNotif = await fx.db.query<{ id: string }>(
      "SELECT id FROM account_platform.notifications WHERE recipient_id=$1 AND source_module='M09' AND source_id=$2 ORDER BY created_at DESC LIMIT 1",
      [fx.accounts[1], letterId],
    );
    expect(letterNotif.rows.length).toBe(1);
    const notifId = letterNotif.rows[0].id;
    await fx.partnerPage.goto(`/interactions/open/${notifId}`);
    await expect(fx.partnerPage.getByText(/Đang mở|QA-12 Letter/)).toBeVisible();
    const rsState = await fx.db.query<{ opened_at: string | null }>(
      "SELECT opened_at FROM special_moments.letter_recipient_state WHERE letter_id=$1 AND recipient_id=$2",
      [letterId, fx.accounts[1]],
    );
    expect(rsState.rows[0]?.opened_at ?? null).toBeNull();

    // QA-13 & QA-22: Revoke Moment grant -> old notification & feed hide target immediately
    const mNotifId = (
      await fx.db.query<{ id: string }>(
        "SELECT id FROM account_platform.notifications WHERE recipient_id=$1 AND source_module='M09' AND source_id=$2 ORDER BY created_at DESC LIMIT 1",
        [fx.accounts[1], momentId],
      )
    ).rows[0].id;
    await fx.db.query(
      "UPDATE account_platform.resource_grants SET revoked_at=now() WHERE resource_id=$1 AND grantee_id=$2",
      [momentId, fx.accounts[1]],
    );
    await fx.partnerPage.goto(`/interactions/open/${mNotifId}`);
    await expect(
      fx.partnerPage.getByText("Nội dung không khả dụng hoặc bạn không có quyền truy cập."),
    ).toBeVisible();
    await expect(fx.partnerPage.locator("body")).not.toContainText("Mode Test Moment");

    const feedRes = await fx.partnerContext.request.get(
      `${ORIGIN}/api/couple-interaction/feed?limit=20`,
    );
    expect(feedRes.status()).toBe(200);
    expect(await feedRes.text()).not.toContain("Mode Test Moment");

    // Hub renders cleanly
    await fx.partnerPage.goto("/interactions");
    await expect(
      fx.partnerPage.getByRole("heading", { name: "Tương tác của chúng mình" }),
    ).toBeVisible();
  } finally {
    await fx.cleanup();
  }
});
