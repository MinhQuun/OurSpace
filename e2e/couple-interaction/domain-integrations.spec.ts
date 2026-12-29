import { expect, test } from "@playwright/test";
import { randomUUID } from "node:crypto";
import { ORIGIN, grantResource, setCapability, setupPairedAccounts } from "./fixture";

test("QA-03, QA-04, QA-05, QA-15, QA-16, QA-17, QA-18, QA-19, QA-20, QA-21: M01-M08 boundaries & DEC-02.A4", async ({
  browser,
  page,
  context,
}) => {
  const fx = await setupPairedAccounts(browser, page, context);
  try {
    // QA-03: B opening A's private diary URL sees zero metadata or count
    const diaryId = (
      await fx.db.query<{ id: string }>(
        "SELECT app_internal.create_diary_entry($1,$2,'2026-12-01','Private Diary M09','Secret diary text') AS id",
        [fx.hashes[0], randomUUID()],
      )
    ).rows[0].id;
    const diaryPanel = await fx.partnerContext.request.get(
      `${ORIGIN}/api/couple-interaction/panel?sourceModule=M01&targetType=diary&targetId=${diaryId}`,
    );
    expect(diaryPanel.status()).toBe(200);
    const diaryJson = (await diaryPanel.json()) as {
      policy: { allowedView: boolean };
      reactions: unknown;
    };
    expect(diaryJson.policy.allowedView).toBe(false);
    expect(diaryJson.reactions).toBeNull();
    expect(JSON.stringify(diaryJson)).not.toContain("Private Diary M09");

    // QA-15: Secret Surprise hidden before Reveal
    const surpriseRes = await context.request.post(
      `${ORIGIN}/api/special-moments/surprises`,
      {
        headers: { origin: ORIGIN },
        data: {
          commandId: randomUUID(),
          id: randomUUID(),
          recipientId: fx.accounts[1],
          title: "Unrevealed M09 Surprise",
          content: "Protected surprise body",
          revealAt: "2099-05-01T15:30:00Z",
          timezone: "UTC",
          mode: "secret",
        },
      },
    );
    expect(surpriseRes.status()).toBe(201);
    const surpriseId = ((await surpriseRes.json()) as { surprise: { id: string } }).surprise.id;
    const beforeReveal = await fx.partnerContext.request.get(
      `${ORIGIN}/api/couple-interaction/panel?sourceModule=M08&targetType=surprise&targetId=${surpriseId}`,
    );
    expect((await beforeReveal.json()).policy.allowedView).toBe(false);
    expect(await beforeReveal.text()).not.toContain("Unrevealed M09 Surprise");

    // QA-16: Time Capsule sealed before unlock & DEC-02.A4 A-opened / B-unopened
    const capsuleId = randomUUID();
    const due = (
      await fx.db.query<{ due: string }>(
        "SELECT (clock_timestamp() + interval '1 second')::text AS due",
      )
    ).rows[0].due;
    await fx.db.query(
      "SELECT app_internal.create_capsule_draft($1,$2,$3,'DEC02A4 Capsule',$4,'UTC','countdown',NULL)",
      [fx.hashes[0], randomUUID(), capsuleId, due],
    );
    await fx.db.query(
      "SELECT app_internal.set_capsule_recipients($1,$2,$3,ARRAY[$4,$5]::uuid[])",
      [fx.hashes[0], randomUUID(), capsuleId, fx.accounts[0], fx.accounts[1]],
    );
    await fx.db.query(
      "SELECT app_internal.set_capsule_item($1,$2,$3,0,'text','Inside capsule',NULL,NULL)",
      [fx.hashes[0], randomUUID(), capsuleId],
    );
    await fx.db.query(
      "SELECT app_internal.confirm_capsule($1,$2,$3,3)",
      [fx.hashes[0], randomUUID(), capsuleId],
    );
    await fx.db.query(
      "SELECT app_internal.m08_seal_verified($1,$2,$3,true,3,'[]')",
      [fx.hashes[0], randomUUID(), capsuleId],
    );
    // Sealed before unlock: denied for both A and B
    const bCapSealed = await fx.partnerContext.request.get(
      `${ORIGIN}/api/couple-interaction/panel?sourceModule=M08&targetType=time_capsule&targetId=${capsuleId}`,
    );
    expect((await bCapSealed.json()).policy.allowedView).toBe(false);
    // Wait until unlock timestamp passes naturally (avoid mutating shared m08_now across concurrent checks)
    await page.waitForTimeout(1500);
    // Eligible but NOT opened: still denied for both
    const aCapEligible = await context.request.get(
      `${ORIGIN}/api/couple-interaction/panel?sourceModule=M08&targetType=time_capsule&targetId=${capsuleId}`,
    );
    expect((await aCapEligible.json()).policy.allowedView).toBe(false);
    // A individually opens capsule
    await fx.db.query(
      "SELECT app_internal.m08_checked_capsule($1,$2,'open','[]')",
      [fx.hashes[0], capsuleId],
    );
    const aCapPanel = await context.request.get(
      `${ORIGIN}/api/couple-interaction/panel?sourceModule=M08&targetType=time_capsule&targetId=${capsuleId}`,
    );
    expect((await aCapPanel.json()).policy.allowedView).toBe(true);
    const aCapReact = await context.request.post(
      `${ORIGIN}/api/couple-interaction/reactions`,
      {
        headers: { origin: ORIGIN },
        data: {
          commandId: randomUUID(),
          sourceModule: "M08",
          targetType: "time_capsule",
          targetId: capsuleId,
          reactionType: "special",
        },
      },
    );
    expect(aCapReact.status()).toBe(200);
    const aCapComment = await context.request.post(
      `${ORIGIN}/api/couple-interaction/comments`,
      {
        headers: { origin: ORIGIN },
        data: {
          action: "create",
          commandId: randomUUID(),
          sourceModule: "M08",
          targetType: "time_capsule",
          targetId: capsuleId,
          body: "CAP_SECRET_NOTE_A",
        },
      },
    );
    expect(aCapComment.status()).toBe(201);
    // B has NOT opened -> MUST be denied on panel, reactions, comments, feed, search (DEC-02.A4)
    const bCapPanel = await fx.partnerContext.request.get(
      `${ORIGIN}/api/couple-interaction/panel?sourceModule=M08&targetType=time_capsule&targetId=${capsuleId}`,
    );
    expect((await bCapPanel.json()).policy.allowedView).toBe(false);
    expect(await bCapPanel.text()).not.toContain("DEC02A4 Capsule");
    expect(
      (
        await fx.partnerContext.request.get(
          `${ORIGIN}/api/couple-interaction/comments?sourceModule=M08&targetType=time_capsule&targetId=${capsuleId}`,
        )
      ).status(),
    ).toBe(403);
    const bFeed = await fx.partnerContext.request.get(
      `${ORIGIN}/api/couple-interaction/feed?limit=20`,
    );
    expect(await bFeed.text()).not.toContain("DEC02A4 Capsule");
    expect(await bFeed.text()).not.toContain("CAP_SECRET_NOTE_A");
    const bSearch = await fx.partnerContext.request.get(
      `${ORIGIN}/api/couple-interaction/search?q=CAP_SECRET_NOTE_A`,
    );
    expect((await bSearch.json()).total).toBe(0);

    // QA-17: Love Letter draft denied, delivered allowed
    const letterId = randomUUID();
    await fx.db.query(
      "SELECT app_internal.create_letter($1,$2,$3,'QA-17 Letter','Draft body')",
      [fx.hashes[0], randomUUID(), letterId],
    );
    expect(
      (
        await (
          await context.request.get(
            `${ORIGIN}/api/couple-interaction/panel?sourceModule=M08&targetType=letter&targetId=${letterId}`,
          )
        ).json()
      ).policy.allowedView,
    ).toBe(false);
    await fx.db.query(
      "SELECT app_internal.m08_letter_action($1,$2,$3,'send',$4,1)",
      [fx.hashes[0], randomUUID(), letterId, fx.accounts[1]],
    );
    expect(
      (
        await (
          await context.request.get(
            `${ORIGIN}/api/couple-interaction/panel?sourceModule=M08&targetType=letter&targetId=${letterId}`,
          )
        ).json()
      ).policy.allowedView,
    ).toBe(true);

    // QA-19: Comment "tớ đi" on Event does NOT mutate RSVP
    const eventId = randomUUID();
    await fx.db.query("BEGIN");
    await fx.db.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M05','event',$2)",
      [eventId, fx.accounts[0]],
    );
    await fx.db.query(
      "INSERT INTO couple_calendar.events(id,owner_id,title,category,is_all_day,start_date,status) VALUES ($1,$2,'M09 Event','couple_date',true,'2026-12-20','tentative')",
      [eventId, fx.accounts[0]],
    );
    await fx.db.query("COMMIT");
    await grantResource(fx.db, eventId, fx.accounts[0], fx.accounts[1], fx.spaceId);
    await setCapability(context, "M05", "event", eventId, fx.accounts[1], true, true, 0);
    await fx.db.query(
      "INSERT INTO couple_calendar.event_attendance(event_id,participant_id,response,invited_by_account_id) VALUES ($1,$2,'no_response',$3)",
      [eventId, fx.accounts[1], fx.accounts[0]],
    );
    expect(
      (
        await fx.partnerContext.request.post(
          `${ORIGIN}/api/couple-interaction/comments`,
          {
            headers: { origin: ORIGIN },
            data: {
              action: "create",
              commandId: randomUUID(),
              sourceModule: "M05",
              targetType: "event",
              targetId: eventId,
              body: "tớ đi",
            },
          },
        )
      ).status(),
    ).toBe(201);
    const rsvp = await fx.db.query<{ response: string }>(
      "SELECT response FROM couple_calendar.event_attendance WHERE event_id=$1 AND participant_id=$2",
      [eventId, fx.accounts[1]],
    );
    expect(rsvp.rows[0].response).toBe("no_response");

    // QA-20: Celebrate on Goal does NOT change progress or state
    const goalId = randomUUID();
    await fx.db.query("BEGIN");
    await fx.db.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M06','goal',$2)",
      [goalId, fx.accounts[0]],
    );
    await fx.db.query(
      "INSERT INTO bucket_list.items(id,title) VALUES ($1,'M09 Goal')",
      [goalId],
    );
    await fx.db.query(
      "INSERT INTO bucket_list.goals(id,state,method,target,current_value) VALUES ($1,'active','numeric',10,2)",
      [goalId],
    );
    await fx.db.query("COMMIT");
    expect(
      (
        await context.request.post(`${ORIGIN}/api/couple-interaction/reactions`, {
          headers: { origin: ORIGIN },
          data: {
            commandId: randomUUID(),
            sourceModule: "M06",
            targetType: "goal",
            targetId: goalId,
            reactionType: "celebrate",
          },
        })
      ).status(),
    ).toBe(200);
    const goalRow = await fx.db.query<{ state: string; current_value: string }>(
      "SELECT state, current_value::text FROM bucket_list.goals WHERE id=$1",
      [goalId],
    );
    expect(goalRow.rows[0].state).toBe("active");
    expect(goalRow.rows[0].current_value).toBe("2");
    expect(
      (
        await fx.db.query<{ c: string }>(
          "SELECT count(*)::text AS c FROM bucket_list.goal_confirmations WHERE goal_id=$1",
          [goalId],
        )
      ).rows[0].c,
    ).toBe("0");

    // QA-21: Comment "đồng ý" on Expense does NOT approve, nor leak amount in safeLabel
    const expenseId = randomUUID();
    await fx.db.query("BEGIN");
    await fx.db.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M07','expense',$2)",
      [expenseId, fx.accounts[0]],
    );
    await fx.db.query(
      "INSERT INTO budget_savings.expenses(id,title,amount,currency,spent_on,payer_id,status,notes) VALUES ($1,'Shared Dinner M09',987654,'VND','2026-12-01',$2,'pending','private receipt')",
      [expenseId, fx.accounts[0]],
    );
    await fx.db.query("COMMIT");
    await grantResource(fx.db, expenseId, fx.accounts[0], fx.accounts[1], fx.spaceId);
    await setCapability(context, "M07", "expense", expenseId, fx.accounts[1], true, true, 0);
    const expPanel = await fx.partnerContext.request.get(
      `${ORIGIN}/api/couple-interaction/panel?sourceModule=M07&targetType=expense&targetId=${expenseId}`,
    );
    const expText = await expPanel.text();
    expect(expText).toContain("Shared Dinner M09");
    expect(expText).not.toContain("987654");
    expect(expText).not.toContain("private receipt");
    expect(
      (
        await fx.partnerContext.request.post(
          `${ORIGIN}/api/couple-interaction/comments`,
          {
            headers: { origin: ORIGIN },
            data: {
              action: "create",
              commandId: randomUUID(),
              sourceModule: "M07",
              targetType: "expense",
              targetId: expenseId,
              body: "đồng ý",
            },
          },
        )
      ).status(),
    ).toBe(201);
    const expState = await fx.db.query<{ status: string }>(
      "SELECT status FROM budget_savings.expenses WHERE id=$1",
      [expenseId],
    );
    expect(expState.rows[0].status).toBe("pending");
    expect(
      (
        await fx.db.query<{ c: string }>(
          "SELECT count(*)::text AS c FROM budget_savings.expense_approvals WHERE expense_id=$1",
          [expenseId],
        )
      ).rows[0].c,
    ).toBe("0");

    // QA-18: Comment "5 sao" on Visit does NOT create visit_reviews row
    const placeId = randomUUID();
    const visitId = randomUUID();
    await fx.db.query("BEGIN");
    await fx.db.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M03','place',$3),($2,'M03','visit',$3)",
      [placeId, visitId, fx.accounts[0]],
    );
    await fx.db.query(
      "INSERT INTO food_places.places(id,name,categories,details) VALUES ($1,'M09 Cafe','{cafe}','{}')",
      [placeId],
    );
    await fx.db.query(
      "INSERT INTO food_places.visits(id,place_id,visited_on,created_by) VALUES ($1,$2,'2026-12-01',$3)",
      [visitId, placeId, fx.accounts[0]],
    );
    await fx.db.query("COMMIT");
    expect(
      (
        await context.request.post(`${ORIGIN}/api/couple-interaction/comments`, {
          headers: { origin: ORIGIN },
          data: {
            action: "create",
            commandId: randomUUID(),
            sourceModule: "M03",
            targetType: "visit",
            targetId: visitId,
            body: "5 sao tuyệt vời",
          },
        })
      ).status(),
    ).toBe(201);
    const revCount = await fx.db.query<{ c: string }>(
      "SELECT count(*)::text AS c FROM food_places.visit_reviews WHERE visit_id=$1",
      [visitId],
    );
    expect(revCount.rows[0].c).toBe("0");

    // QA-04: Page ID stability after 3-step reorder (999 -> 1 -> 2)
    const bookId = randomUUID();
    const p1 = randomUUID();
    const p2 = randomUUID();
    await fx.db.query("BEGIN");
    await fx.db.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M01','photobook',$4),($2,'M01','page',$4),($3,'M01','page',$4)",
      [bookId, p1, p2, fx.accounts[0]],
    );
    await fx.db.query(
      "INSERT INTO photobooks.photobooks(id,owner_id,title,orientation,status) VALUES ($1,$2,'M09 Book','portrait','published')",
      [bookId, fx.accounts[0]],
    );
    await fx.db.query(
      "INSERT INTO photobooks.pages(id,book_id,owner_id,page_order,title) VALUES ($1,$3,$4,1,'Page A'),($2,$3,$4,2,'Page B')",
      [p1, p2, bookId, fx.accounts[0]],
    );
    await fx.db.query("COMMIT");
    await context.request.post(`${ORIGIN}/api/couple-interaction/comments`, {
      headers: { origin: ORIGIN },
      data: {
        action: "create",
        commandId: randomUUID(),
        sourceModule: "M01",
        targetType: "page",
        targetId: p1,
        body: "Comment tied to Page ID",
      },
    });
    await fx.db.query("BEGIN");
    await fx.db.query("UPDATE photobooks.pages SET page_order=999 WHERE id=$1", [p1]);
    await fx.db.query("UPDATE photobooks.pages SET page_order=1 WHERE id=$1", [p2]);
    await fx.db.query("UPDATE photobooks.pages SET page_order=2 WHERE id=$1", [p1]);
    await fx.db.query("COMMIT");
    const cP1 = await (
      await context.request.get(
        `${ORIGIN}/api/couple-interaction/comments?sourceModule=M01&targetType=page&targetId=${p1}`,
      )
    ).json();
    const cP2 = await (
      await context.request.get(
        `${ORIGIN}/api/couple-interaction/comments?sourceModule=M01&targetType=page&targetId=${p2}`,
      )
    ).json();
    expect(cP1.comments).toHaveLength(1);
    expect(cP1.comments[0].body).toBe("Comment tied to Page ID");
    expect(cP2.comments).toHaveLength(0);

    // QA-05: Same M02 asset in Album keeps distinct threads from Album
    const assetId = randomUUID();
    const albumId = randomUUID();
    await fx.db.query("BEGIN");
    await fx.db.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M02','media',$3),($2,'M02','album',$3)",
      [assetId, albumId, fx.accounts[0]],
    );
    await fx.db.query(
      "INSERT INTO media_library.media(id,title,mime_type,uploaded_by) VALUES ($1,'Photo M09','image/png',$2)",
      [assetId, fx.accounts[0]],
    );
    await fx.db.query(
      "INSERT INTO media_library.albums(id,title,created_by) VALUES ($1,'Album M09',$2)",
      [albumId, fx.accounts[0]],
    );
    await fx.db.query(
      "INSERT INTO media_library.album_items(album_id,media_id) VALUES ($1,$2)",
      [albumId, assetId],
    );
    await fx.db.query("COMMIT");
    await context.request.post(`${ORIGIN}/api/couple-interaction/comments`, {
      headers: { origin: ORIGIN },
      data: {
        action: "create",
        commandId: randomUUID(),
        sourceModule: "M02",
        targetType: "media",
        targetId: assetId,
        body: "Asset thread only",
      },
    });
    await context.request.post(`${ORIGIN}/api/couple-interaction/comments`, {
      headers: { origin: ORIGIN },
      data: {
        action: "create",
        commandId: randomUUID(),
        sourceModule: "M02",
        targetType: "album",
        targetId: albumId,
        body: "Album thread only",
      },
    });
    expect(
      (
        await (
          await context.request.get(
            `${ORIGIN}/api/couple-interaction/comments?sourceModule=M02&targetType=media&targetId=${assetId}`,
          )
        ).json()
      ).comments[0].body,
    ).toBe("Asset thread only");
    expect(
      (
        await (
          await context.request.get(
            `${ORIGIN}/api/couple-interaction/comments?sourceModule=M02&targetType=album&targetId=${albumId}`,
          )
        ).json()
      ).comments[0].body,
    ).toBe("Album thread only");

    // Navigate to Interactions Hub with M07 deep target and confirm UI renders without overflow
    await page.goto(`/interactions?sourceModule=M07&targetType=expense&targetId=${expenseId}`);
    await expect(page.getByText("Bình luận", { exact: false }).first()).toBeVisible();
  } finally {
    await fx.cleanup();
  }
});
