import { test, expect } from "@playwright/test";
import { createHash,randomUUID,randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import sharp from "sharp";
import { localStorageToken } from "../../support/local-storage";

test("20 files preserve 18 originals, revoked navigation and linked Trash", async ({ page, context, request }, info) => {
 test.setTimeout(240000);
 const owner=new Pool({host:"127.0.0.1",port:55432,database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",user:"ourspace_owner",password:readFileSync(".local/db-password","utf8").trim(),max:1});
 const user=randomUUID(),session=randomUUID(),token=randomBytes(32).toString("base64url");
 const headers={Authorization:`Bearer ${localStorageToken()}`,"Content-Type":"application/json"};
 try {
  await request.post("http://127.0.0.1:55435/bucket",{headers,data:{id:"media",name:"media",public:false}});
  await owner.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')",[user]);
  await owner.query("INSERT INTO account_platform.personal_preferences(user_id,timezone) VALUES ($1,'UTC')",[user]);
  await owner.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",[session,user,createHash("sha256").update(token).digest("hex")]);
  await context.addCookies([{name:"ourspace_session",value:session+":"+token,url:"http://127.0.0.1:3103",httpOnly:true,sameSite:"Lax"}]);
  const hash = createHash("sha256").update(token).digest("hex");
  const files = await Promise.all(Array.from({ length: 18 }, async (_, i) => ({
    name: `sample-${i}.png`, mimeType: "image/png",
    buffer: await sharp({ create: { width: 8, height: 8, channels: 3, background: { r: 10 * i, g: 50, b: 100 } } }).png().toBuffer(),
  })));
  files.splice(1, 0, { name: "huge.png", mimeType: "image/png", buffer: Buffer.alloc(300001) });
  files.splice(10, 0, { name: "invalid.png", mimeType: "image/png", buffer: Buffer.from("bad") });
  await page.goto("/media/upload");
  const chooser = page.getByLabel("Chọn ảnh hoặc video");
  if (info.project.name === "desktop") {
    const drop = await page.evaluateHandle((items) => {
      const transfer = new DataTransfer();
      for (const file of items) transfer.items.add(new File(
        [Uint8Array.from(atob(file.content), (ch) => ch.charCodeAt(0))], file.name, { type: "image/png" },
      ));
      return transfer;
    }, files.map((file) => ({ name: file.name, content: file.buffer.toString("base64") })));
    await chooser.dispatchEvent("drop", { dataTransfer: drop });
    await drop.dispose();
  } else await chooser.setInputFiles(files);
  await page.getByRole("button", { name: "Tải các ảnh và video đang chờ" }).click();
  await expect(page.getByRole("status")).toHaveText("18 đã lưu · 2 lỗi · 0 đang chờ", { timeout: 90000 });
  await expect(page.getByText(/vượt giới hạn tải lên 300.000 byte/)).toBeVisible();
  const rows = (await owner.query("SELECT m.id,m.title,b.object_key FROM media_library.media m JOIN app_internal.binary_objects b ON b.resource_id=m.id AND b.purpose='original' WHERE m.uploaded_by=$1 ORDER BY m.created_at DESC,m.id DESC", [user])).rows;
  expect(rows).toHaveLength(18);
  for (const row of rows) {
    const stored = await request.get("http://127.0.0.1:55435/object/media/" + row.object_key, { headers });
    expect(await stored.body()).toEqual(files.find((file) => file.name === row.title)!.buffer);
  }
  const book = (await owner.query("SELECT app_internal.register_photobook($1,$2,'Linked book',NULL,'portrait') AS id", [hash, randomUUID()])).rows[0].id;
  const sheet = (await owner.query("SELECT id,version FROM photobooks.pages WHERE book_id=$1", [book])).rows[0];
  await owner.query("SELECT app_internal.place_photobook_page_media($1,$2,$3,$4,$5,$6,$7,NULL,true)", [hash, randomUUID(), book, sheet.id, sheet.version, randomUUID(), rows[0].id]);
  const search = await context.request.get("/api/media/list?q=Linked%20book");
  expect((await search.json()).media.map((item: { id: string }) => item.id)).toEqual([rows[0].id]);
  const partner = randomUUID(), partnerSession = randomUUID(), partnerToken = randomBytes(32).toString("base64url");
  await owner.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active')", [partner]);
  await owner.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')", [partnerSession, partner, createHash("sha256").update(partnerToken).digest("hex")]);
  const pair = async () => {
    const invitation = randomUUID(), space = randomUUID();
    await owner.query("BEGIN");
    await owner.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)", [invitation, user, createHash("sha256").update(randomBytes(32)).digest("hex")]);
    await owner.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1", [invitation, partner]);
    await owner.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
    await owner.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await owner.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, user, partner]);
    await owner.query("COMMIT");
    return space;
  };
  const past = await pair();
  await owner.query(`INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role,can_download)
    VALUES (gen_random_uuid(),$1,$2,$3,$4,'editor',true),
           (gen_random_uuid(),$5,$2,$3,$4,'editor',false)`, [rows[0].id, user, partner, past, book]);
  expect((await owner.query("SELECT app_internal.media_actor_can_export($1,$2) AS allowed", [partner, rows[0].id])).rows[0].allowed).toBe(true);
  await owner.query("BEGIN");
  await owner.query("INSERT INTO account_platform.space_disconnects(space_id,initiated_by,initiated_at) VALUES ($1,$2,now()-interval '31 days')", [past,user]);
  await owner.query("UPDATE account_platform.couple_spaces SET state='disconnecting' WHERE id=$1", [past]);
  await owner.query("UPDATE account_platform.couple_spaces SET state='frozen' WHERE id=$1", [past]);
  await owner.query("COMMIT");
  await owner.query("SELECT app_internal.finalize_expired_space($1,gen_random_uuid(),$2)", [hash,past]);
  const space = await pair();
  await owner.query("SELECT app_internal.publish_photobook($1,gen_random_uuid(),$2,(SELECT version FROM photobooks.photobooks WHERE id=$2),true)", [hash,book]);
  await owner.query("UPDATE photobooks.photobooks SET title='Unpublished draft' WHERE id=$1", [book]);
  await owner.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role,can_download) SELECT gen_random_uuid(),id,$2,$3,$4,'viewer',false FROM unnest($1::uuid[]) id", [rows.slice(0, 3).map((r) => r.id), user, partner, space]);
  await owner.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES(gen_random_uuid(),$1,$2,$3,$4,'viewer')", [book,user,partner,space]);
  expect((await owner.query("SELECT app_internal.media_actor_can_export($1,$2) AS allowed", [partner, rows[0].id])).rows[0].allowed).toBe(false);
  const asUser = async (cookie: string) => {
    await context.addCookies([{ name: "ourspace_session", value: cookie, url: "http://127.0.0.1:3103", httpOnly: true, sameSite: "Lax" }]);
    await page.goto("/media");
  };
  await asUser(partnerSession + ":" + partnerToken);
  await page.getByLabel("Được chia sẻ với tôi", { exact: true }).check();
  await expect(page.getByText("Được xem · Không được tải bản gốc", { exact: true })).toHaveCount(3);
  const current = (await owner.query("SELECT title,source,can_edit FROM app_internal.read_photobook_source($1,$2,'current')",
    [createHash("sha256").update(partnerToken).digest("hex"), book])).rows[0];
  expect(current).toEqual({ title: "Linked book", source: "published", can_edit: false });
  const searchAsPartner = async (name: string) =>
    (await (await context.request.get("/api/media/list?q=" + encodeURIComponent(name))).json()).media;
  expect(await searchAsPartner("Unpublished draft")).toEqual([]);
  expect(await searchAsPartner("Linked book")).toMatchObject([{ id: rows[0].id, accessRole: "viewer", canDownload: false }]);
  await page.getByRole("button", { name: "Xem " + rows[0].title, exact: true }).click();
  const viewer = page.getByRole("dialog", { name: "Xem ảnh" });
  await expect(viewer.getByRole("img", { name: rows[0].title })).toBeVisible();
  await owner.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE resource_id=$1", [rows[1].id]);
  await viewer.getByRole("button", { name: "Ảnh tiếp" }).click();
  await expect(viewer.getByRole("img", { name: rows[2].title })).toBeVisible();
  expect((await context.request.get("/api/media/detail/" + rows[1].id)).status()).toBe(404);
  const album = (await owner.query("SELECT app_internal.register_album($1,gen_random_uuid(),'Temporary album',NULL) AS id", [hash])).rows[0].id;
  await owner.query("SELECT app_internal.add_media_to_album($1,gen_random_uuid(),$2,$3)", [hash,album,rows[0].id]);
  await asUser(session + ":" + token);
  await page.getByRole("button", { name: "Chọn nhiều", exact: true }).click();
  await page.getByLabel("Chọn " + rows[0].title, { exact: true }).check();
  await page.getByLabel("Xác nhận chuyển media vào Thùng rác").check();
  const warning = page.waitForEvent("dialog", { timeout: 10000 });
  const click = page.getByRole("button", { name: "Chuyển media đã chọn vào Thùng rác" }).click();
  const dialog = await warning;
  expect(dialog.message()).toContain("trang sách");
  expect(dialog.message()).toContain("album");
  await dialog.accept();
  await click;
  await expect(page.getByText(/Đã chuyển 1 media vào Thùng rác/)).toBeVisible();
  expect((await owner.query("SELECT id FROM photobooks.pages WHERE id=$1", [sheet.id])).rowCount).toBe(1);
  await owner.query("SELECT app_internal.trash_album($1,gen_random_uuid(),$2,(SELECT version FROM media_library.albums WHERE id=$2),true)", [hash,album]);
  await page.goto("/account/trash");
  await page.locator("li").filter({ hasText: rows[0].title }).getByRole("button", { name: "Khôi phục" }).click();
  await expect(page.getByRole("status").filter({ hasText: "Không thể khôi phục liên kết đã xóa với album" })).toBeVisible();
  expect((await context.request.get("/api/media/detail/" + rows[0].id)).ok()).toBe(true);
  expect((await owner.query("SELECT deleted_at FROM account_platform.resources WHERE id=$1", [album])).rows[0].deleted_at).not.toBeNull();
 }finally{
  const keys=(await owner.query("SELECT object_key FROM media_library.upload_items WHERE owner_id=$1",[user])).rows.map(r=>r.object_key);
  if(keys.length)await request.delete("http://127.0.0.1:55435/object/media",{headers,data:{prefixes:keys}});
  await owner.query("UPDATE account_platform.sessions SET revoked_at=clock_timestamp() WHERE id=$1 AND revoked_at IS NULL",[session]);await owner.end();
 }
});
