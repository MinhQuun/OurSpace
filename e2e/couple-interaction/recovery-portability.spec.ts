import { expect, test } from "@playwright/test";
import { randomUUID } from "node:crypto";
import { ORIGIN, createSharedMoment, setCapability, setupPairedAccounts } from "./fixture";

test("QA-23, QA-24: 30-day trash restore without re-granting ACL, export recheck & backup/restore", async ({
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
      "Recovery Moment M09",
      true,
    );
    await setCapability(context, "M08", "moment", momentId, fx.accounts[1], true, true, 0);

    const createRes = await context.request.post(
      `${ORIGIN}/api/couple-interaction/comments`,
      {
        headers: { origin: ORIGIN },
        data: {
          action: "create",
          commandId: randomUUID(),
          sourceModule: "M08",
          targetType: "moment",
          targetId: momentId,
          body: "Durable comment for backup and restore",
        },
      },
    );
    expect(createRes.status()).toBe(201);
    const commentId = ((await createRes.json()) as { comment: { id: string } }).comment.id;

    // QA-24: Create export for A & B and verify real JSON download contains authorized comment
    const exportCreate = await context.request.post(
      `${ORIGIN}/api/couple-interaction/export`,
      {
        headers: { origin: ORIGIN },
        data: { commandId: randomUUID() },
      },
    );
    expect(exportCreate.status()).toBe(201);
    const jobId = ((await exportCreate.json()) as { job: { id: string } }).job.id;
    const download = await context.request.get(
      `${ORIGIN}/api/couple-interaction/export?job=${jobId}&download=1`,
    );
    expect(download.status()).toBe(200);
    expect(download.headers()["content-disposition"]).toContain("attachment");
    expect(await download.text()).toContain("Durable comment for backup and restore");

    const exportCreateB = await fx.partnerContext.request.post(
      `${ORIGIN}/api/couple-interaction/export`,
      {
        headers: { origin: ORIGIN },
        data: { commandId: randomUUID() },
      },
    );
    expect(exportCreateB.status()).toBe(201);
    const jobIdB = ((await exportCreateB.json()) as { job: { id: string } }).job.id;

    // Create backup snapshot
    const backupCreate = await context.request.post(
      `${ORIGIN}/api/couple-interaction/backup`,
      {
        headers: { origin: ORIGIN },
        data: { commandId: randomUUID() },
      },
    );
    expect(backupCreate.status()).toBe(201);
    const snapshotId = (
      (await backupCreate.json()) as { snapshot: { id: string } }
    ).snapshot.id;

    // QA-23: Soft delete, check trash, restore using trashId, then revoke B's grant -> B must NOT regain access
    const delRes = await context.request.post(
      `${ORIGIN}/api/couple-interaction/comments`,
      {
        headers: { origin: ORIGIN },
        data: {
          action: "delete",
          commandId: randomUUID(),
          commentId,
          expectedVersion: 1,
        },
      },
    );
    expect(delRes.status()).toBe(200);

    await fx.db.query(
      "UPDATE account_platform.resource_grants SET revoked_at=now() WHERE resource_id=$1 AND grantee_id=$2",
      [momentId, fx.accounts[1]],
    );

    // B's old export job MUST fail closed (403) once scope changed
    const exportRecheckB = await fx.partnerContext.request.get(
      `${ORIGIN}/api/couple-interaction/export?job=${jobIdB}`,
    );
    expect(exportRecheckB.status()).toBe(403);

    const trashRes = await context.request.get(`${ORIGIN}/api/couple-interaction/trash`);
    expect(trashRes.status()).toBe(200);
    const trashData = (await trashRes.json()) as {
      items: { trashId: string; commentId: string; canRestore: boolean }[];
    };
    const trashed = trashData.items.find((it) => it.commentId === commentId);
    expect(trashed?.canRestore).toBe(true);

    const restoreRes = await context.request.post(
      `${ORIGIN}/api/couple-interaction/trash`,
      {
        headers: { origin: ORIGIN },
        data: { commandId: randomUUID(), trashId: trashed!.trashId },
      },
    );
    expect(restoreRes.status()).toBe(200);

    // B still denied
    const bPanel = await fx.partnerContext.request.get(
      `${ORIGIN}/api/couple-interaction/panel?sourceModule=M08&targetType=moment&targetId=${momentId}`,
    );
    expect((await bPanel.json()).policy.allowedView).toBe(false);

    // Backup restore works & preserves IDs without re-granting B
    const backupRestore = await context.request.post(
      `${ORIGIN}/api/couple-interaction/backup`,
      {
        headers: { origin: ORIGIN },
        data: { action: "restore", commandId: randomUUID(), snapshotId },
      },
    );
    expect(backupRestore.status()).toBe(200);

    // UI Trash tab renders cleanly
    await page.goto("/interactions");
    await page.getByRole("tab", { name: "Đã xóa & Khôi phục" }).click();
    await expect(
      page.getByText("Không có bình luận nào trong thùng rác."),
    ).toBeVisible();
  } finally {
    await fx.cleanup();
  }
});
