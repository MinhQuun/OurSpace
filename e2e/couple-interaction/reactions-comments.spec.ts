import { expect, test } from "@playwright/test";
import { randomUUID } from "node:crypto";
import {
  ORIGIN,
  createSharedMoment,
  setCapability,
  setupPairedAccounts,
} from "./fixture";

test("QA-01, QA-02, QA-06, QA-07, QA-08, QA-09, QA-25: reactions, retries, 2-level replies, edit/delete concurrency and mobile parity", async ({
  browser,
  page,
  context,
}) => {
  const fx = await setupPairedAccounts(browser, page, context);
  try {
    const momentId = await createSharedMoment(
      fx.db,
      fx.hashes[0],
      fx.accounts[0],
      fx.accounts[1],
      fx.spaceId,
      "E2E Shared Moment Reactions",
      true,
    );
    // Grant B explicit react & comment capability (never inferred from viewer)
    const capRes = await setCapability(
      context,
      "M08",
      "moment",
      momentId,
      fx.accounts[1],
      true,
      true,
      0,
    );
    expect(capRes.status()).toBe(200);

    // Open embedded panel on Moment detail page for A
    await page.goto(`/special-moments?moment=${momentId}`);
    const toggle = page.getByTestId("m09-panel-toggle").first();
    await expect(toggle).toHaveAttribute("aria-expanded", "false");
    await toggle.click();
    await expect(toggle).toHaveAttribute("aria-expanded", "true");

    // QA-01: Love -> Haha -> remove
    const loveBtn = page.locator('button[data-reaction-type="love"]').first();
    const hahaBtn = page.locator('button[data-reaction-type="haha"]').first();
    await loveBtn.click();
    await expect(loveBtn).toHaveAttribute("aria-pressed", "true");
    await expect(page.getByText("Tổng cộng 1 cảm xúc đang hoạt động.")).toBeVisible();

    await hahaBtn.click();
    await expect(hahaBtn).toHaveAttribute("aria-pressed", "true");
    await expect(loveBtn).toHaveAttribute("aria-pressed", "false");
    await expect(page.getByText("Tổng cộng 1 cảm xúc đang hoạt động.")).toBeVisible();

    await hahaBtn.click();
    await expect(hahaBtn).toHaveAttribute("aria-pressed", "false");
    await expect(page.getByText("Chưa có cảm xúc nào.")).toBeVisible();

    // QA-02: Two concurrent requests for same actor produce at most 1 active row
    const [r1, r2] = await Promise.all([
      context.request.post(`${ORIGIN}/api/couple-interaction/reactions`, {
        headers: { origin: ORIGIN },
        data: {
          commandId: randomUUID(),
          sourceModule: "M08",
          targetType: "moment",
          targetId: momentId,
          reactionType: "adore",
        },
      }),
      context.request.post(`${ORIGIN}/api/couple-interaction/reactions`, {
        headers: { origin: ORIGIN },
        data: {
          commandId: randomUUID(),
          sourceModule: "M08",
          targetType: "moment",
          targetId: momentId,
          reactionType: "celebrate",
        },
      }),
    ]);
    expect([r1.status(), r2.status()]).toEqual([200, 200]);
    const activeCount = await fx.db.query<{ c: string }>(
      "SELECT count(*)::text AS c FROM couple_interaction.reactions WHERE target_id=$1 AND actor_id=$2 AND is_active=true",
      [momentId, fx.accounts[0]],
    );
    expect(activeCount.rows[0].c).toBe("1");

    // QA-06: Reject whitespace-only comment & idempotent retry after simulated network drop
    const region = page.getByRole("region", { name: "Tương tác và bình luận" });
    const textarea = region.getByLabel("Nội dung bình luận");
    await textarea.fill("   \n\t  ");
    await region.getByRole("button", { name: "Gửi bình luận" }).click();
    await expect(
      region.getByText("Bình luận không được để trống hoặc chỉ có khoảng trắng."),
    ).toBeVisible();

    let dropOnce = true;
    await page.route("**/api/couple-interaction/comments", async (route) => {
      if (route.request().method() === "POST" && dropOnce) {
        dropOnce = false;
        // Forward to server so it commits, then abort response to simulate network drop
        await route.fetch();
        await route.abort("failed");
        return;
      }
      await route.continue();
    });
    const safeText = "Xin chào <b>an toàn</b> 😊\nDòng hai https://example.com";
    await textarea.fill(safeText);
    await region.getByRole("button", { name: "Gửi bình luận" }).click();
    await expect(region.getByText(/Chưa xác nhận lưu được/)).toBeVisible();
    // Retry reuses same commandId -> must NOT duplicate
    await region.getByRole("button", { name: "Gửi bình luận" }).click();
    await expect(region.getByRole("link", { name: "https://example.com" })).toBeVisible();
    await expect(textarea).toHaveValue("");
    await page.unroute("**/api/couple-interaction/comments");

    // Verify no HTML injection & exactly 1 comment persisted
    const dbCount = await fx.db.query<{ c: string; id: string }>(
      "SELECT count(*)::text AS c, min(id::text) AS id FROM couple_interaction.comments WHERE target_id=$1",
      [momentId],
    );
    expect(dbCount.rows[0].c).toBe("1");
    const rootId = dbCount.rows[0].id;
    await expect(page.locator("article b", { hasText: "an toàn" })).toHaveCount(0);
    await expect(page.getByRole("link", { name: "https://example.com" })).toBeVisible();

    // QA-07: Reply by B to root, then reply to reply by A -> stays 2-level with reference
    const bReply = await fx.partnerContext.request.post(
      `${ORIGIN}/api/couple-interaction/comments`,
      {
        headers: { origin: ORIGIN },
        data: {
          action: "create",
          commandId: randomUUID(),
          sourceModule: "M08",
          targetType: "moment",
          targetId: momentId,
          replyToCommentId: rootId,
          body: "Phản hồi của Bob cấp 1",
        },
      },
    );
    expect(bReply.status()).toBe(201);
    const bReplyId = ((await bReply.json()) as { comment: { id: string } }).comment.id;

    const aReply2 = await context.request.post(
      `${ORIGIN}/api/couple-interaction/comments`,
      {
        headers: { origin: ORIGIN },
        data: {
          action: "create",
          commandId: randomUUID(),
          sourceModule: "M08",
          targetType: "moment",
          targetId: momentId,
          replyToCommentId: bReplyId,
          body: "Phản hồi vào phản hồi của Bob",
        },
      },
    );
    expect(aReply2.status()).toBe(201);
    const aReply2Body = (await aReply2.json()) as {
      comment: { rootId: string; replyToCommentId: string };
    };
    expect(aReply2Body.comment.rootId).toBe(rootId);
    expect(aReply2Body.comment.replyToCommentId).toBe(bReplyId);

    // QA-09: Stale edit version rejected after delete (no resurrection)
    const delRes = await context.request.post(
      `${ORIGIN}/api/couple-interaction/comments`,
      {
        headers: { origin: ORIGIN },
        data: {
          action: "delete",
          commandId: randomUUID(),
          commentId: rootId,
          expectedVersion: 1,
        },
      },
    );
    expect(delRes.status()).toBe(200);
    const editRes = await context.request.post(
      `${ORIGIN}/api/couple-interaction/comments`,
      {
        headers: { origin: ORIGIN },
        data: {
          action: "edit",
          commandId: randomUUID(),
          commentId: rootId,
          expectedVersion: 1,
          body: "Attempt resurrect",
        },
      },
    );
    expect(editRes.status()).toBe(409);

    // QA-08: Root tombstone stays visible, Bob's reply intact, deleted body hidden
    await page.reload();
    await page.getByTestId("m09-panel-toggle").first().click();
    await expect(page.getByText("Bình luận đã được xóa")).toBeVisible();
    await expect(page.getByText("Phản hồi của Bob cấp 1")).toBeVisible();
    await expect(page.getByText("Dòng hai https://example.com")).toHaveCount(0);

    // QA-25: No horizontal overflow on mobile/desktop
    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth > document.documentElement.clientWidth,
    );
    expect(overflow).toBe(false);
  } finally {
    await fx.cleanup();
  }
});
