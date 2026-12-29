import { expect, test } from "@playwright/test";
import { createHash, randomBytes, randomUUID } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import sharp from "sharp";
import { localStorageToken } from "../support/local-storage";
import { moveClock } from "./clock";

test("sealed photo keeps its M02 version and rechecks the source ACL at byte delivery", async ({browser,page,context}) => {
  test.setTimeout(150000);
  const db = new Pool({
    host: "127.0.0.1", port: 55432,
    database: process.env.OURSPACE_E2E_DATABASE ?? "ourspace",
    user: "ourspace_owner", password: readFileSync(".local/db-password", "utf8").trim(), max: 2,
  });
  const accounts = [randomUUID(), randomUUID()];
  const sessions = [randomUUID(), randomUUID()];
  const tokens = accounts.map(() => randomBytes(32).toString("base64url"));
  const hashes = tokens.map((token) => createHash("sha256").update(token).digest("hex"));
  const partner = await browser.newContext({ viewport: page.viewportSize()!, baseURL: "http://127.0.0.1:3103" });
  const partnerPage = await partner.newPage();
  const origin = "http://127.0.0.1:3103";
  const invitation = randomUUID(), space = randomUUID(), id = randomUUID();
  const storage = "http://127.0.0.1:55435";
  const storageHeaders = { Authorization: "Bearer " + localStorageToken() };
  const builder = origin + "/api/special-moments/capsule-builder";
  const url = origin + "/api/special-moments/capsules/" + id;
  const file = url + "/items/0";
  const headers = { origin };
  const cleanup: string[] = [];
  const mutate = async (action: string, params: Record<string, unknown> = {}) => {
    const expectedVersion = action === "create" ? undefined :
      Number((await (await context.request.get(builder+"?id="+id)).json()).capsule.version);
    const response = await context.request.post(builder, { headers, data: {
      id, action, expectedVersion, commandId: randomUUID(), ...params,
    }});
    expect(response.ok(), await response.text()).toBeTruthy();
  };
  try {
    await db.query("INSERT INTO account_platform.accounts(id,state) VALUES ($1,'active'),($2,'active')", accounts);
    for (let index = 0; index < 2; index++) {
      await db.query("INSERT INTO account_platform.sessions(id,account_id,token_hash,expires_at) VALUES ($1,$2,$3,now()+interval '1 hour')",
        [sessions[index], accounts[index], hashes[index]]);
      await [context, partner][index].addCookies([{
        name: "ourspace_session", value: `${sessions[index]}:${tokens[index]}`, url: origin,
        httpOnly: true, sameSite: "Lax",
      }]);
    }
    await db.query("BEGIN");
    await db.query("INSERT INTO account_platform.pairing_invitations(id,creator_id,token_hash) VALUES ($1,$2,$3)",
      [invitation, accounts[0], randomBytes(32).toString("hex")]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='awaiting_confirmation',accepted_by=$2,accepted_at=clock_timestamp() WHERE id=$1",
      [invitation, accounts[1]]);
    await db.query("UPDATE account_platform.pairing_invitations SET state='consumed',confirmed_at=clock_timestamp(),ended_at=clock_timestamp() WHERE id=$1", [invitation]);
    await db.query("INSERT INTO account_platform.couple_spaces(id,invitation_id) VALUES ($1,$2)", [space, invitation]);
    await db.query("INSERT INTO account_platform.couple_memberships(space_id,account_id,slot) VALUES ($1,$2,1),($1,$3,2)", [space, ...accounts]);
    await db.query("COMMIT");
    await context.request.post(storage + "/bucket", {
      headers: storageHeaders, data: { id: "media", name: "media", public: false },
    });
    const bytes = await sharp({ create: { width: 96, height: 64, channels: 3, background: "#b51e56" } }).png().toBuffer();
    const upload = origin + "/api/media/upload";
    const started = await context.request.post(upload, { headers, data: {
      commandId: randomUUID(), title: "Synthetic rose", originalName: "rose.png",
      mimeType: "image/png", byteSize: bytes.length, sha256: createHash("sha256").update(bytes).digest("hex"),
    }});
    expect(started.status(), await started.text()).toBe(200);
    const { uploadId } = await started.json();
    const uploaded = await context.request.put(upload + "?uploadId=" + uploadId, {
      headers: { origin, "Content-Type": "application/octet-stream" }, data: bytes,
    });
    expect(uploaded.status(), await uploaded.text()).toBe(200);
    const { mediaId } = await uploaded.json();
    cleanup.push((await db.query("SELECT object_key FROM app_internal.binary_objects WHERE resource_id=$1 AND purpose='original'",[mediaId])).rows[0].object_key);
    const moment = randomUUID();
    await db.query("SELECT app_internal.create_moment($1,$2,$3,'Our walk','The park','2026-05-17',NULL,NULL,'published',true)",[hashes[0],randomUUID(),moment]);
    await page.goto("/special-moments");
    const story = page.locator("article",{hasText:"Our walk"});
    await story.getByText("Liên kết nguồn",{exact:true}).click();
    await story.getByRole("button",{name:"Tìm nguồn"}).click();
    await story.getByRole("button",{name:"Gắn Synthetic rose"}).click();
    await expect(story.getByRole("img",{name:"Synthetic rose"})).toBeVisible();
    const readStory = async () => (await partner.request.get(origin+"/api/special-moments/moments?id="+moment)).json();
    expect((await readStory()).moments[0].sources).toEqual([]);
    expect((await partner.request.get(origin+"/api/media/preview/"+mediaId)).ok()).toBe(false);
    const letter = randomUUID();
    const mail = origin + "/api/special-moments/letters";
    const mailCommand = async (action:string, payload:Record<string,unknown>={}) =>
      context.request.post(mail,{headers:{origin},data:{id:letter,commandId:randomUUID(),action,...payload}});
    expect((await mailCommand("create",{title:"A letter with a photo",body:"Read me"})).status()).toBe(201);
    const link = async () => context.request.post(origin+"/api/special-moments/sources",{
      headers:{origin},data:{id:letter,commandId:randomUUID(),action:"attach",kind:"media",ref:mediaId}});
    expect((await link()).ok()).toBe(true);
    const inbox = async () => (await (await partner.request.get(mail)).json()).letters;
    expect(await inbox()).toEqual([]);
    expect((await mailCommand("send",{version:1,recipientId:accounts[1]})).ok()).toBe(false);
    expect((await mailCommand("send",{version:2,recipientId:accounts[1]})).ok()).toBe(true);
    expect((await link()).ok()).toBe(false);
    expect((await inbox())[0].sources).toBeNull();
    const read = async () => (await (await partner.request.post(mail,{headers:{origin},
      data:{id:letter,commandId:randomUUID(),action:"open"}})).json()).letter;
    expect((await read()).sources).toEqual([]);
    expect(JSON.stringify(await inbox())).not.toContain(mediaId);
    const gift=randomUUID();
    const plans=origin+"/api/special-moments/surprises";
    const prepare=await context.request.post(plans,{headers,data:{id:gift,commandId:randomUUID(),action:"create",
      state:"preparing",mode:"secret",recipientId:accounts[1],title:"Hidden photo",content:"Private message"}});
    expect(prepare.ok()).toBe(true);
    const attachToPlan=async(kind:string,ref:string)=>context.request.post(origin+"/api/special-moments/sources",
      {headers,data:{action:"attach",commandId:randomUUID(),id:gift,kind,ref}});
    expect((await attachToPlan("media",mediaId)).ok()).toBe(true);
    expect((await attachToPlan("letter",letter)).ok()).toBe(true);
    expect((await (await partner.request.get(plans)).json()).surprises).toEqual([]);
    expect((await partner.request.get(origin+"/api/media/preview/"+mediaId)).ok()).toBe(false);
    const grantId = randomUUID();
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [grantId,mediaId,accounts[0],accounts[1],space]);
    expect((await readStory()).moments[0].sources).toMatchObject([{kind:"media",id:mediaId,label:"Synthetic rose"}]);
    expect((await read()).sources).toMatchObject([{kind:"media",id:mediaId,label:"Synthetic rose"}]);
    await mutate("create",{ title:"Sealed rose", unlockAt:new Date(Date.now()+3600000).toISOString(), timezone:"UTC" });
    const choices = builder+"?id="+id+"&media=rose";
    expect((await (await context.request.get(choices)).json()).sources).toContainEqual({id:mediaId,kind:"photo",label:"Synthetic rose"});
    expect((await (await partner.request.get(choices)).json()).sources).toEqual([]);
    const tryLink=async (linkUrl:string)=>context.request.post(builder,{headers,data:{
      action:"item",commandId:randomUUID(),id,position:2,kind:"link",linkUrl,expectedVersion:1,
    }});
    for(const bad of ["javascript:void(0)","https:///","http://"+"x".repeat(501)]) {
      expect((await tryLink(bad)).status()).toBe(400);
    }
    const video=Buffer.from(await page.evaluate(async()=>{
      const canvas=document.createElement("canvas");
      canvas.width=96;
      canvas.height=64;
      const ctx=canvas.getContext("2d")!;
      const stream=canvas.captureStream(12);
      const recorder=new MediaRecorder(stream,{mimeType:"video/webm"});
      const chunks:Blob[]=[];
      recorder.ondataavailable=e=>chunks.push(e.data);
      const done=new Promise<void>(resolve=>{recorder.onstop=()=>resolve();});
      recorder.start();
      for(const color of ["maroon","gold","olive","coral","pink","violet"]) {
        ctx.fillStyle=color;
        ctx.fillRect(0,0,96,64);
        await new Promise(resolve=>setTimeout(resolve,100));
      }
      recorder.stop();
      await done;
      stream.getTracks().forEach(track=>track.stop());
      return Array.from(new Uint8Array(await new Blob(chunks).arrayBuffer()));
    }));
    expect(video.length).toBeGreaterThan(100);
    const videoKey=randomUUID();
    const videoId=(await db.query("SELECT app_internal.register_media($1,gen_random_uuid(),'Synthetic clip','video/webm','media',$2,$3,$4) AS id",
      [hashes[0],videoKey,video.length,createHash("sha256").update(video).digest("hex")])).rows[0].id;
    await db.query("INSERT INTO account_platform.resource_grants(id,resource_id,granted_by,grantee_id,space_id,role) VALUES ($1,$2,$3,$4,$5,'viewer')",
      [randomUUID(),videoId,accounts[0],accounts[1],space]);
    await mutate("item",{ position:1,kind:"video",mediaResourceId:videoId });
    await mutate("item",{ position:2,kind:"link",linkUrl:"https://example.org/synthetic" });
    await mutate("recipients",{ recipientIds:[accounts[1]] });
    await mutate("collaborator",{collaboratorId:accounts[1]});
    await mutate("confirm",{revision:5});
    const coedit=await partner.request.post(builder,{headers,data:{
      action:"item",id,commandId:randomUUID(),kind:"photo",mediaResourceId:mediaId,position:0,expectedVersion:5,
    }});
    expect(coedit.ok(),await coedit.text()).toBeTruthy();
    const changed=(await (await partner.request.get(builder+"?id="+id)).json()).capsule;
    expect(changed).toMatchObject({version:6,confirmed_by:[]});
    const approval=await partner.request.post(builder,{headers,data:{
      id,action:"confirm",commandId:randomUUID(),revision:6,
    }});
    expect(approval.ok(),await approval.text()).toBeTruthy();
    const revision = Number((await db.query("SELECT version FROM special_moments.time_capsules WHERE id=$1",[id])).rows[0].version);
    await mutate("confirm",{ revision });
    const seal = { revision, commandId:randomUUID(), confirmed:true };
    const missing=await context.request.post(builder,{headers,data:{id,action:"seal",...seal}});
    expect(missing.ok()).toBe(false);
    expect((await db.query("SELECT state FROM special_moments.time_capsules WHERE id=$1",[id])).rows[0].state).toBe("draft");
    expect((await db.query("SELECT capsule_id FROM special_moments.time_capsule_snapshots WHERE capsule_id=$1",[id])).rowCount).toBe(0);
    const stored=await context.request.post(storage+"/object/media/"+videoKey,{
      headers:{...storageHeaders,"Content-Type":"application/octet-stream"},data:video,
    });
    expect(stored.ok(),await stored.text()).toBeTruthy();
    cleanup.push(videoKey);
    await mutate("seal",seal);
    await mutate("seal",seal);
    const snapshot = async () => (await db.query("SELECT sha256,original_unlock_at,manifest FROM special_moments.time_capsule_snapshots WHERE capsule_id=$1",[id])).rows;
    const before = await snapshot();
    const secretList=await partner.request.get(builder+"?inbox=1");
    expect(secretList.status()).toBe(200);
    expect(await secretList.json()).toEqual({cards:[]});
    expect(before).toHaveLength(1);
    expect((await attachToPlan("capsule",id)).ok()).toBe(true);
    const privatePlan=(await (await context.request.get(plans)).json()).surprises.find((s:{id:string})=>s.id===gift);
    expect(privatePlan.sources).toHaveLength(3);
    expect((await (await partner.request.get(plans)).json()).surprises).toEqual([]);
    expect((await context.request.post(plans,{headers,data:{id:gift,version:privatePlan.version,
      action:"cancel",commandId:randomUUID()}})).ok()).toBe(true);
    await db.query("SELECT app_internal.m08_trash_resource($1,$2,$3)",[hashes[0],randomUUID(),gift]);
    expect((await db.query("SELECT count(*)::int AS n FROM account_platform.resources WHERE id=ANY($1::uuid[]) AND deleted_at IS NULL",[[id,mediaId,letter]])).rows[0].n).toBe(3);
    expect(await snapshot()).toEqual(before);
    await partnerPage.clock.setFixedTime(new Date("2100-01-01T00:00:00Z"));
    const exportUrl=origin+"/api/special-moments/export";
    const makeExport=async()=>{
      const created=await partner.request.post(exportUrl,{headers,data:{commandId:randomUUID(),action:"create",scope:"shared"}});
      expect(created.status(),await created.text()).toBe(201);
      return exportUrl+"?job="+(await created.json()).job.id+"&download=1";
    };
    const download=async(link:string)=>{
      const response=await partner.request.get(link);
      expect(response.status(),await response.text()).toBe(200);
      expect(response.headers()["content-disposition"]).toContain("attachment");
      expect(response.headers()["cache-control"]).toContain("no-store");
      for(const forbidden of [mediaId,videoId,videoKey,"rose.png","object_key","signature="])
        expect(await response.text()).not.toContain(forbidden);
      return response.json();
    };
    const lockedJob=await makeExport();
    const lockedExport=await download(lockedJob);
    expect(lockedExport.capsules).toEqual([]);
    for(const forbidden of [id,"Sealed rose","example.org/synthetic"])
      expect(JSON.stringify(lockedExport)).not.toContain(forbidden);
    expect((await context.request.get(lockedJob)).status()).toBe(403);
    for (const actor of [context,partner]) {
      expect((await actor.request.get(url+"/items/1")).status()).toBe(403);
      expect((await actor.request.get(file)).status()).toBe(403);
      expect((await actor.request.get(file + "?signature=invalid")).status()).toBe(403);
      expect((await actor.request.post(url,{headers,data:{action:"open",confirmed:true}})).status()).toBe(403);
    }
    const variant = await context.request.post(origin + "/api/media/variants", {headers, data: {
      commandId:randomUUID(), mediaId,
      expectedMediaVersion:(await db.query("SELECT version::text FROM media_library.media WHERE id=$1",[mediaId])).rows[0].version,
      recipe:{ version:1,crop:{left:1,top:1,width:32,height:32},rotate:0,flipHorizontal:false,flipVertical:false,brightness:1,contrast:1,saturation:1 },
    }});
    expect(variant.status(),await variant.text()).toBe(200);
    cleanup.push((await db.query("SELECT b.object_key FROM media_library.media_variants v JOIN app_internal.binary_objects b ON b.id=v.id WHERE v.media_id=$1",[mediaId])).rows[0].object_key);
    expect(await snapshot()).toEqual(before);
    await moveClock(db,"after");
    expect((await partner.request.get(file)).status()).toBe(403);
    const absent=await context.request.delete(storage+"/object/media",{
      headers:storageHeaders,data:{prefixes:[videoKey]},
    });
    expect(absent.ok(),await absent.text()).toBeTruthy();
    for(const action of ["prepare","open"]) {
      const response=await partner.request.post(url,{headers,data:{action,confirmed:true}});
      expect(response.ok()).toBe(false);
      expect(await response.text()).not.toContain("Sealed rose");
    }
    const recipientStatus=async()=> (await (await partner.request.get(url)).json()).capsule.opened;
    expect(await recipientStatus()).toBe(false);
    expect((await partner.request.get(file)).status()).toBe(403);
    const restored=await context.request.post(storage+"/object/media/"+videoKey,{
      headers:{...storageHeaders,"Content-Type":"application/octet-stream"},data:video,
    });
    expect(restored.ok(),await restored.text()).toBeTruthy();
    const prepared=await partner.request.post(url,{headers,data:{action:"prepare",confirmed:true}});
    expect(prepared.status(),await prepared.text()).toBe(200);
    expect(await prepared.text()).not.toContain(videoId);
    expect(await prepared.text()).not.toContain(mediaId);
    expect(await recipientStatus()).toBe(false);
    expect((await partner.request.get(file)).status()).toBe(403);
    expect((await download(await makeExport())).capsules).toEqual([]);
    const visible=async(index:number)=> (await db.query(
      "SELECT app_internal.m08_interaction_source_visible($1,$2) AS allowed",[hashes[index],id])).rows[0].allowed;
    expect(await visible(0)).toBe(false);
    expect(await visible(1)).toBe(false);
    const opened = await partner.request.post(url,{headers,data:{action:"open",confirmed:true}});
    expect(opened.status(),await opened.text()).toBe(200);
    expect(await opened.json()).toMatchObject({opened:true,items:[{kind:"photo",position:0},{kind:"video",position:1},{kind:"link",position:2,link_url:"https://example.org/synthetic"}]});
    expect((await download(lockedJob)).capsules).toEqual([]);
    expect(await visible(1)).toBe(true);
    expect(await visible(0)).toBe(false);
    const sharedJob=await makeExport();
    expect((await download(sharedJob)).capsules).toMatchObject([{id,title:"Sealed rose",items:[
      {kind:"photo"},{kind:"video"},{kind:"link",link_url:"https://example.org/synthetic"}]}]);
    const playback = await partner.request.get(url+"/items/1");
    expect(playback.headers()["cache-control"]).toContain("no-store");
    expect(playback.headers()["content-type"]).toContain("video/webm");
    expect(await playback.body()).toEqual(video);
    const preview = await partner.request.get(file);
    expect(preview.status()).toBe(200);
    expect(preview.headers()["cache-control"]).toContain("no-store");
    expect(await sharp(await preview.body()).metadata()).toMatchObject({width:64,height:43,format:"webp"});
    expect((await context.request.get(file)).status()).toBe(403);
    const claimUrl = origin+"/api/special-moments/deletion-requests";
    const forbiddenClaim=await partner.request.post(claimUrl,{headers,data:{
      action:"request",scope:"media",mediaId,confirmed:true,commandId:randomUUID(),
    }});
    expect(forbiddenClaim.status()).toBe(403);
    await page.goto("/special-moments");
    await page.getByRole("button",{name:"Yêu cầu xóa",exact:true}).click();
    await page.getByLabel("Một ảnh hoặc video của tôi").check();
    await page.getByLabel("Tên ảnh hoặc video").fill("rose");
    await page.getByRole("button",{name:"Tìm tệp"}).click();
    await page.getByLabel("Chọn tệp").selectOption(mediaId);
    await page.getByLabel(/Tôi hiểu đây là yêu cầu/).check();
    await page.getByRole("button",{name:"Gửi yêu cầu xem xét"}).click();
    await expect(page.getByRole("article")).toContainText("Đã tiếp nhận");
    expect((await (await partner.request.get(claimUrl)).json()).requests).toEqual([]);
    expect((await partner.request.get(file)).status()).toBe(200);
    const trashId=(await db.query(
      "SELECT app_internal.trash_media($1,gen_random_uuid(),$2,(SELECT version FROM media_library.media WHERE id=$2),true) AS id",
      [hashes[0],mediaId])).rows[0].id;
    expect((await partner.request.get(file)).status()).toBe(403);
    expect(await visible(1)).toBe(false);
    expect((await partner.request.get(sharedJob)).status()).toBe(403);
    expect(await snapshot()).toEqual(before);
    await db.query("UPDATE account_platform.resource_grants SET revoked_at=clock_timestamp() WHERE id=$1",[grantId]);
    await db.query("SELECT app_internal.restore_trashed_item($1,gen_random_uuid(),$2)",[hashes[0],trashId]);
    expect((await context.request.get(origin+"/api/media/preview/"+mediaId)).ok()).toBe(true);
    expect((await db.query("SELECT revoked_at IS NOT NULL AS revoked FROM account_platform.resource_grants WHERE id=$1",[grantId])).rows[0].revoked).toBe(true);
    expect((await partner.request.get(file)).status()).toBe(403);
    expect(await visible(1)).toBe(false);
    const staleDownload=await partner.request.get(sharedJob);
    expect(staleDownload.status()).toBe(403);
    expect(await staleDownload.text()).not.toContain("Sealed rose");
    expect((await download(await makeExport())).capsules).toMatchObject([{id,items:[
      {kind:"video"},{kind:"link",link_url:"https://example.org/synthetic"}]}]);
    expect((await readStory()).moments[0].sources).toEqual([]);
    expect((await read()).sources).toEqual([]);
    expect(JSON.stringify(await inbox())).not.toContain(mediaId);
    expect((await partner.request.get(origin+"/api/media/preview/"+mediaId)).ok()).toBe(false);
    const redacted = await partner.request.post(url,{headers,data:{action:"open",confirmed:true}});
    expect(await redacted.json()).toMatchObject({items:[{kind:"unavailable",position:0},{kind:"video",position:1},{kind:"link",position:2,link_url:"https://example.org/synthetic"}]});
    expect(await redacted.text()).not.toContain(mediaId);
    expect(await snapshot()).toEqual(before);
  } finally {
    await moveClock(db,"reset");
    if (cleanup.length) await context.request.delete(storage + "/object/media", {
      headers:storageHeaders, data:{prefixes:cleanup},
    });
    await partner.close();
    await db.end();
  }
});
