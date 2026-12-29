/** Exercise M10 cross-module automated backup & controlled recovery on fresh isolated synthetic databases.
 * Covers D31, P0-M10-08, QA-22, QA-23, QA-24, QA-32 without modifying default DB or leaking secrets. */
import assert from "node:assert/strict";
import { randomBytes, randomUUID } from "node:crypto";
import sharp from "sharp";
import { sha256 } from "./local_recovery_artifact.mjs";
import { runLocalRecovery } from "./local_recovery_drill.mjs";

async function scalar(db, query, args = []) {
  const { rows } = await db.query(query, args);
  assert.equal(rows.length, 1);
  return Object.values(rows[0])[0];
}

async function seedFixture(db, { storage, bucket, storageKeys }) {
  const actors = [0, 1].map(() => ({
    id: randomUUID(),
    session: randomUUID(),
    token: randomBytes(32).toString("base64url"),
  }));
  for (const actor of actors) {
    actor.hash = sha256(Buffer.from(actor.token));
    await db.query(
      "INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')",
      [actor.id],
    );
    await db.query(
      "INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,clock_timestamp()+interval '2 hours')",
      [actor.session, actor.id, actor.hash],
    );
  }
  const [a, b] = actors;
  const inv = randomUUID();
  const space = randomUUID();
  const pb = randomUUID();
  const pbPub = randomUUID();
  const ev = randomUUID();
  const goal = randomUUID();
  const expense = randomUUID();
  const expGrant = randomUUID();
  const revokedDiary = randomUUID();
  const revokedGrant = randomUUID();
  const letterDelivered = randomUUID();
  const letterGrant = randomUUID();
  const capsulePaused = randomUUID();
  const trashEvent = randomUUID();
  const sharedMoment = randomUUID();

  await db.query("BEGIN");
  try {
    await db.query(
      "INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [inv, a.id, sha256(randomBytes(32))],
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

    // M01 Published photobook + M02 media + revoked M01 diary grant
    await db.query(
      `INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES
        ($1,'M01','photobook',$7,'standard'),
        ($2,'M05','event',$7,'standard'),
        ($3,'M06','goal',$7,'standard'),
        ($4,'M07','expense',$7,'standard'),
        ($5,'M01','diary_entry',$7,'standard'),
        ($6,'M05','event',$7,'standard')`,
      [pb, ev, goal, expense, revokedDiary, trashEvent, a.id],
    );
    await db.query(
      "INSERT INTO photobooks.photobooks(id,owner_id,title,orientation,status) VALUES ($1,$2,'DR Book','portrait','published')",
      [pb, a.id],
    );
    await db.query(
      "INSERT INTO photobooks.photobook_publications(id,book_id,published_by,publication_version,title,orientation,pages) VALUES ($1,$2,$3,1,'DR Book v1','portrait','[]'::jsonb)",
      [pbPub, pb, a.id],
    );
    await db.query(
      "UPDATE photobooks.photobooks SET published_publication_id=$2 WHERE id=$1",
      [pb, pbPub],
    );
    await db.query(
      "INSERT INTO photobooks.diary_entries(id,owner_id,event_date,title,body,status,published_at) VALUES ($1,$2,current_date,'Revoked Diary','secret','published',clock_timestamp())",
      [revokedDiary, a.id],
    );
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [revokedGrant, revokedDiary, a.id, b.id, space],
    );
    await db.query(
      "UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1",
      [revokedGrant],
    );

    // M05 Event + M06 Goal linked to M05 Event (QA-24)
    await db.query(
      "INSERT INTO couple_calendar.events(id,owner_id,title,category,status,is_all_day,start_date) VALUES ($1,$2,'DR Linked Event','couple_date','confirmed',true,current_date + 7)",
      [ev, a.id],
    );
    await db.query(
      "INSERT INTO couple_calendar.events(id,owner_id,title,category,status,is_all_day,start_date) VALUES ($1,$2,'DR Trashed Event','personal','cancelled',true,current_date + 10)",
      [trashEvent, a.id],
    );
    await db.query(
      "UPDATE account_platform.resources SET deleted_at=clock_timestamp() WHERE id=$1",
      [trashEvent],
    );
    await db.query(
      "INSERT INTO account_platform.trashed_items(owner_id,source_module,source_type,source_id,title_key,state,trashed_at,expires_at) VALUES ($1,'M05','event',$2,'calendar.event.trashed','trashed',clock_timestamp(),clock_timestamp()+interval '720 hours')",
      [a.id, trashEvent],
    );
    await db.query(
      "INSERT INTO bucket_list.items(id,title,description,status,fulfilled_date) VALUES ($1,'DR Goal','','planned',NULL)",
      [goal],
    );
    await db.query(
      "INSERT INTO bucket_list.goals(id,state,method,target,current_value,unit) VALUES ($1,'active','numeric',5,2,'lần')",
      [goal],
    );
    await db.query(
      "INSERT INTO bucket_list.calendar_links(goal_id,event_id,event_version) VALUES ($1,$2,1)",
      [goal, ev],
    );

    // M07 confirmed Expense + grant + Settlement (QA-23)
    await db.query(
      "INSERT INTO budget_savings.expenses(id,title,amount,currency,spent_on,payer_id,status) VALUES ($1,'DR Dinner',200000,'VND',current_date,$2,'confirmed')",
      [expense, a.id],
    );
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [expGrant, expense, a.id, b.id, space],
    );
    await db.query(
      "INSERT INTO budget_savings.expense_allocations(expense_id,account_id,amount) VALUES ($1,$2,100000),($1,$3,100000)",
      [expense, a.id, b.id],
    );
    await db.query(
      "INSERT INTO budget_savings.settlements(sender_id,receiver_id,amount,currency,settled_on,expense_id,space_id,status,decided_at,decided_by) VALUES ($1,$2,50000,'VND',current_date,$3,$4,'confirmed',clock_timestamp(),$2)",
      [b.id, a.id, expense, space],
    );

    // M08 delivered Letter + sealed Capsule (before disconnect) + already-sent notification
    await db.query(
      `INSERT INTO account_platform.resources(id,module,kind,owner_id,access_mode) VALUES
        ($1,'M08','letter',$3,'standard'),
        ($2,'M08','capsule',$3,'conditional')`,
      [letterDelivered, capsulePaused, a.id],
    );
    await db.query(
      "INSERT INTO special_moments.love_letters(id,author_id,space_id,recipient_id,title,state,delivered_at,delivered_revision) VALUES ($1,$2,$3,$4,'DR Letter','delivered',clock_timestamp(),1)",
      [letterDelivered, a.id, space, b.id],
    );
    await db.query(
      "INSERT INTO special_moments.letter_recipient_state(letter_id,recipient_id,opened_at) VALUES ($1,$2,NULL)",
      [letterDelivered, b.id],
    );
    await db.query(
      "INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [letterGrant, letterDelivered, a.id, b.id, space],
    );
    await db.query(
      "INSERT INTO account_platform.notifications(recipient_id,space_id,notification_type,source_module,source_id,title_key,link_href,dedup_key) VALUES ($1,$2,'m08_letter_delivered','M08',$3,'Bạn có thư mới',$4,$5)",
      [
        b.id,
        space,
        letterDelivered,
        `/special-moments/letters/${letterDelivered}`,
        `m08:letter:${letterDelivered}`,
      ],
    );
    await db.query(
      "INSERT INTO special_moments.time_capsules(id,owner_id,recipient_id,space_id,title,content,unlock_at,timezone,sealed_at,state,reveal_mode) VALUES ($1,$2,$3,$4,'DR Capsule','Sealed secret',clock_timestamp()-interval '1 minute','UTC',clock_timestamp()-interval '2 minutes','sealed','secret')",
      [capsulePaused, a.id, b.id, space],
    );

    // M09 thread on a shared moment
    await db.query(
      "SELECT app_internal.create_moment($1,gen_random_uuid(),$2,'DR Moment','Body','2026-06-01',NULL,NULL,'published',true)",
      [a.hash, sharedMoment],
    );
    await db.query(
      "SELECT app_internal.m09_set_source_capability($1,gen_random_uuid(),'M08','moment',$2,$3,true,true,0)",
      [a.hash, sharedMoment, b.id],
    );
    await db.query(
      "SELECT app_internal.m09_create_comment($1,gen_random_uuid(),'M08','moment',$2,'DR comment',NULL,NULL)",
      [a.hash, sharedMoment],
    );
    await db.query("SELECT app_internal.m09_dispatch_notifications(100)");

    await db.query("COMMIT");
  } catch (err) {
    await db.query("ROLLBACK");
    throw err;
  }

  // Seed a real M02 binary PNG asset in isolated object storage (QA-22 binary closure).
  const mediaBytes = await sharp({
    create: { width: 24, height: 24, channels: 3, background: { r: 72, g: 132, b: 192 } },
  }).png().toBuffer();
  const mediaKey = randomUUID();
  assert.ok((await storage(`object/${bucket}/${mediaKey}`, "POST", mediaBytes)).ok);
  storageKeys.push(mediaKey);
  const mediaDigest = sha256(mediaBytes);
  const media = await scalar(
    db,
    "SELECT app_internal.register_media($1,gen_random_uuid(),'DR Photo','image/png',$2,$3,$4,$5)",
    [a.hash, bucket, mediaKey, mediaBytes.length, mediaDigest],
  );

  // Create M10 backup job + dual-control restore request (D31) before disconnect freezes Space
  const backupJobId = await scalar(
    db,
    "SELECT app_internal.create_backup_job($1,gen_random_uuid(),'full_system')",
    [a.hash],
  );
  const restoreJobId = await scalar(
    db,
    "SELECT app_internal.create_restore_job($1,gen_random_uuid(),'full_system',$2)",
    [a.hash, backupJobId],
  );
  assert.equal(
    await scalar(
      db,
      "SELECT status FROM account_platform.restore_jobs WHERE id=$1",
      [restoreJobId],
    ),
    "pending_approval",
  );
  await db.query("SELECT app_internal.approve_restore_job($1,gen_random_uuid(),$2)", [
    b.hash,
    restoreJobId,
  ]);
  assert.equal(
    await scalar(
      db,
      "SELECT status FROM account_platform.restore_jobs WHERE id=$1",
      [restoreJobId],
    ),
    "approved",
  );

  // Disconnect -> Frozen so capsule stays Paused even though unlock_at is in the past (QA-28 / QA-32)
  await db.query("BEGIN");
  await db.query(
    "INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at) VALUES ($1,$2,clock_timestamp())",
    [space, a.id],
  );
  await db.query(
    "UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id=$1",
    [space],
  );
  await db.query(
    "UPDATE account_platform.couple_spaces SET state='frozen' WHERE id=$1",
    [space],
  );
  await db.query("COMMIT");

  return {
    a,
    b,
    space,
    pb,
    media,
    mediaKey,
    mediaDigest,
    ev,
    goal,
    expense,
    revokedDiary,
    revokedGrant,
    letterDelivered,
    capsulePaused,
    trashEvent,
    backupJobId,
    restoreJobId,
  };
}

async function verify({ db, fixture, storage, bucket }) {
  // QA-22: Published M01, M02 binary asset, M07 ledger, M08 sealed metadata (no plaintext), M09 comment & M10 jobs intact
  assert.equal(
    await scalar(
      db,
      "SELECT published_publication_id IS NOT NULL FROM photobooks.photobooks WHERE id=$1",
      [fixture.pb],
    ),
    true,
  );
  const restoredBytes = Buffer.from(
    await (await storage(`object/${bucket}/${fixture.mediaKey}`)).arrayBuffer(),
  );
  assert.equal(sha256(restoredBytes), fixture.mediaDigest);
  assert.equal(
    await scalar(
      db,
      "SELECT count(*)::int FROM media_library.media WHERE id=$1",
      [fixture.media],
    ),
    1,
  );
  assert.equal(
    await scalar(
      db,
      "SELECT manifest::text NOT LIKE '%Sealed secret%' FROM account_platform.backup_manifests WHERE job_id=$1",
      [fixture.backupJobId],
    ),
    true,
  );
  assert.equal(
    await scalar(
      db,
      "SELECT status FROM account_platform.restore_jobs WHERE id=$1",
      [fixture.restoreJobId],
    ),
    "approved",
  );

  // QA-23: M07 Expense & Settlement exact count and amounts preserved (no duplicates)
  assert.equal(
    await scalar(
      db,
      "SELECT count(*)::int FROM budget_savings.expenses WHERE id=$1 AND status='confirmed'",
      [fixture.expense],
    ),
    1,
  );
  assert.equal(
    await scalar(
      db,
      "SELECT count(*)::int FROM budget_savings.settlements WHERE space_id=$1 AND status='confirmed'",
      [fixture.space],
    ),
    1,
  );
  assert.equal(
    await scalar(
      db,
      "SELECT sum(amount)::text FROM budget_savings.settlements WHERE space_id=$1 AND status='confirmed'",
      [fixture.space],
    ),
    "50000",
  );

  // QA-24: M06 Goal linked to Calendar has exact 1 Event (no phantom Events), revoked grant stays revoked!
  assert.equal(
    await scalar(
      db,
      "SELECT count(*)::int FROM couple_calendar.events WHERE id=$1",
      [fixture.ev],
    ),
    1,
  );
  assert.equal(
    await scalar(
      db,
      "SELECT count(*)::int FROM bucket_list.calendar_links WHERE goal_id=$1 AND event_id=$2",
      [fixture.goal, fixture.ev],
    ),
    1,
  );
  assert.equal(
    await scalar(
      db,
      "SELECT revoked_at IS NOT NULL FROM account_platform.resource_grants WHERE id=$1",
      [fixture.revokedGrant],
    ),
    true,
  );
  assert.equal(
    await scalar(
      db,
      "SELECT app_internal.can_read_resource($1,$2)",
      [fixture.b.hash, fixture.revokedDiary],
    ),
    false,
  );
  assert.equal(
    await scalar(
      db,
      "SELECT state FROM account_platform.trashed_items WHERE source_id=$1",
      [fixture.trashEvent],
    ),
    "trashed",
  );

  // QA-32: Resuming schedulers after restore sends 0 duplicate Letters/notifications & never reveals Paused Capsule!
  const lettersDelivered = await scalar(
    db,
    "SELECT (app_internal.m08_run_letters()->>'delivered_count')::int",
  );
  const letterNotices = await scalar(
    db,
    "SELECT app_internal.m08_letter_notices()",
  );
  const capsuleNotices = await scalar(
    db,
    "SELECT app_internal.m08_capsule_notices()",
  );
  const m09Notices = await scalar(
    db,
    "SELECT app_internal.m09_dispatch_notifications(100)",
  );
  assert.equal(lettersDelivered, 0);
  assert.equal(letterNotices, 0);
  assert.equal(capsuleNotices, 0);
  assert.equal(m09Notices, 0);
  assert.equal(
    await scalar(
      db,
      "SELECT count(*)::int FROM account_platform.notifications WHERE recipient_id=$1 AND dedup_key=$2",
      [fixture.b.id, `m08:letter:${fixture.letterDelivered}`],
    ),
    1,
  );
  assert.equal(
    await scalar(
      db,
      "SELECT count(*)::int FROM app_internal.available_time_capsules($1,$2)",
      [fixture.b.hash, fixture.capsulePaused],
    ),
    0,
  );
}

const result = await runLocalRecovery({
  moduleName: "m10",
  files: ["scripts/m10_recovery_drill.mjs"],
  seedFixture,
  verify,
});
console.log("M10_RECOVERY_DRILL_PASS", JSON.stringify(result));
