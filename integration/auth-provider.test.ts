import { PermissionService } from "../src/modules/account-platform/permissions/service.server";
import { SpaceService } from "../src/modules/account-platform/spaces/service.server";
import { randomUUID, randomBytes, createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { Pool } from "pg";
import { afterAll, expect, test } from "vitest";
import { AuthProvider } from "../src/modules/account-platform/auth/provider.server";
import { createDatabase } from "../src/server/shared/database.server";
import { SessionService } from "../src/modules/account-platform/auth/session.server";
import { localTotp } from "./local-totp";
import { RecoveryService } from "../src/modules/account-platform/auth/recovery.server";
import { PairingService } from "../src/modules/account-platform/pairing/service.server";
import { MfaService } from "../src/modules/account-platform/auth/mfa.server";

const auth = new AuthProvider("http://127.0.0.1:55433");
const db = createDatabase(
  `postgresql://ourspace_runtime:${readFileSync(".local/runtime-db-password", "utf8").trim()}@127.0.0.1:55432/ourspace`,
);
afterAll(() => db.close());
const sessions = new SessionService(db, auth);

test("removal service completes verified setup cancellation and resumes after provider cleanup", async () => {
  const service = new MfaService(db, auth);
  for (const interrupted of [false, true]) {
    const credentials = {
      email: `removal-${randomUUID()}@ourspace.test`,
      password: randomUUID() + "!Aa9",
    };
    await auth.signUp(credentials.email, credentials.password);
    expect(
      (
        await fetch(await confirmationLink(credentials.email), {
          redirect: "manual",
        })
      ).status,
    ).toBe(303);
    const app = await sessions.login(
      credentials.email,
      credentials.password,
      "Synthetic removal",
    );
    const setup = await service.start(app.token, credentials, randomUUID());
    const verified = await service.verify(
      app.token,
      credentials,
      setup.enrollmentId,
      setup.version,
      localTotp(setup.secret),
    );
    let removalSession = verified;
    if (!interrupted) {
      const recovery = await service.issueRecovery(
        verified.session.token,
        credentials,
        setup.enrollmentId,
        verified.version,
        localTotp(setup.secret),
      );
      removalSession = await service.acknowledgeRecovery(
        verified.session.token,
        credentials,
        setup.enrollmentId,
        recovery.version,
        localTotp(setup.secret),
        recovery.receipt,
      );
    }
    let pending = await service.prepareRemoval(
      removalSession.session.token,
      credentials,
      setup.enrollmentId,
      removalSession.version,
      { method: "totp", code: localTotp(setup.secret) },
    );
    expect(pending.state).toBe(interrupted ? "cancelling" : "disabling");
    const lost = pending;
    const renewedSession = await sessions.login(
      credentials.email,
      credentials.password,
      undefined,
      { method: "totp", code: localTotp(setup.secret) },
    );
    const currentRemoval = await service.status(renewedSession.token);
    pending = await service.prepareRemoval(
      renewedSession.token,
      credentials,
      setup.enrollmentId,
      currentRemoval!.version,
      { method: "totp", code: localTotp(setup.secret) },
    );
    expect(pending.state).toBe(lost.state);
    expect(pending.receipt === lost.receipt).toBe(false);
    await expect(
      service.resumeRemoval(credentials, setup.enrollmentId, lost.receipt),
    ).rejects.toThrow("Database operation unavailable");
    expect(await sessions.actor(verified.session.token)).toBeNull();
    await expect(
      service.resumeRemoval(
        credentials,
        setup.enrollmentId,
        randomBytes(32).toString("base64url"),
      ),
    ).rejects.toThrow("Database operation unavailable");
    if (interrupted) {
      const login = await auth.signIn(credentials.email, credentials.password);
      const factor = (await auth.identity(login.accessToken)).totpFactorIds[0];
      const proof = await auth.verifyTotp(
        login.accessToken,
        factor,
        await auth.challengeTotp(login.accessToken, factor),
        localTotp(setup.secret),
      );
      await auth.unenrollFactor(proof.accessToken, factor);
    }
    const result = await service.resumeRemoval(
      credentials,
      setup.enrollmentId,
      pending.receipt,
      interrupted
        ? undefined
        : { method: "totp", code: localTotp(setup.secret) },
    );
    expect(result.state).toBe(interrupted ? "cancelled" : "disabled");
    const fresh = await sessions.login(credentials.email, credentials.password);
    expect(await service.status(fresh.token)).toBeNull();
    await expect(
      service.resumeRemoval(credentials, setup.enrollmentId, pending.receipt),
    ).rejects.toThrow("Database operation unavailable");
  }
}, 30_000);

test("pending MFA cancellation removes provider factor and permits fresh setup", async () => {
  const credentials = {
    email: `cancel-${randomUUID()}@ourspace.test`,
    password: randomUUID() + "!Aa9",
  };
  await auth.signUp(credentials.email, credentials.password);
  expect(
    (
      await fetch(await confirmationLink(credentials.email), {
        redirect: "manual",
      })
    ).status,
  ).toBe(303);
  const app = await sessions.login(
    credentials.email,
    credentials.password,
    "Synthetic cancellation",
  );
  const service = new MfaService(db, auth);
  const orphanSession = await auth.signIn(
    credentials.email,
    credentials.password,
  );
  const unrelatedResponse = await fetch("http://127.0.0.1:55433/factors", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${orphanSession.accessToken}`,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      factor_type: "totp",
      friendly_name: "Independent fixture",
    }),
  });
  expect(unrelatedResponse.status).toBe(200);
  const unrelatedId = (await unrelatedResponse.json()).id;
  const orphan = await auth.enrollTotp(orphanSession.accessToken);
  const setup = await service.start(app.token, credentials, randomUUID());
  await expect(
    auth.challengeTotp(orphanSession.accessToken, orphan.id),
  ).rejects.toMatchObject({ kind: "denied" });
  const cancelled = await service.cancelPending(
    app.token,
    credentials,
    setup.enrollmentId,
    setup.version,
  );
  expect(cancelled.state).toBe("cancelled");
  expect(await sessions.actor(app.token)).toBeNull();
  expect(await service.status(cancelled.session.token)).toBeNull();
  const providerSession = await auth.signIn(
    credentials.email,
    credentials.password,
  );
  expect(
    (await auth.identity(providerSession.accessToken))
      .pendingOurSpaceTotpFactorIds.length,
  ).toBe(0);
  expect(
    (
      await auth.identity(providerSession.accessToken)
    ).pendingTotpFactorIds.includes(unrelatedId),
  ).toBe(true);
  const fresh = await service.start(
    cancelled.session.token,
    credentials,
    randomUUID(),
  );
  const factor = (await auth.identity(providerSession.accessToken))
    .pendingOurSpaceTotpFactorIds[0];
  await auth.unenrollFactor(providerSession.accessToken, factor);
  const reconciled = await service.cancelPending(
    cancelled.session.token,
    credentials,
    fresh.enrollmentId,
    fresh.version,
  );
  expect(await service.status(reconciled.session.token)).toBeNull();
  await expect(
    service.cancelPending(
      cancelled.session.token,
      credentials,
      fresh.enrollmentId,
      fresh.version,
    ),
  ).rejects.toMatchObject({ kind: "denied" });
}, 30_000);

test("MFA service enrolls and verifies with atomic session replacement", async () => {
  const credentials = {
    email: `service-${randomUUID()}@ourspace.test`,
    password: randomUUID() + "!Aa9",
  };
  await auth.signUp(credentials.email, credentials.password);
  expect(
    (
      await fetch(await confirmationLink(credentials.email), {
        redirect: "manual",
      })
    ).status,
  ).toBe(303);
  const app = await sessions.login(
    credentials.email,
    credentials.password,
    "Synthetic service",
  );
  const other = await sessions.login(credentials.email, credentials.password);
  const service = new MfaService(db, auth);
  await expect(
    service.start("invalid", credentials, randomUUID()),
  ).rejects.toMatchObject({ kind: "denied" });
  const started = await service.start(app.token, credentials, randomUUID());
  expect(started.version).toBe("2");
  expect(Object.keys(started).sort()).toEqual([
    "enrollmentId",
    "secret",
    "uri",
    "version",
  ]);
  await expect(
    service.verify(
      app.token,
      credentials,
      started.enrollmentId,
      "1",
      localTotp(started.secret),
    ),
  ).rejects.toMatchObject({ kind: "denied" });
  const verified = await service.verify(
    app.token,
    credentials,
    started.enrollmentId,
    started.version,
    localTotp(started.secret),
  );
  expect(verified.version).toBe("3");
  await expect(
    service.cancelPending(
      verified.session.token,
      credentials,
      started.enrollmentId,
      verified.version,
    ),
  ).rejects.toMatchObject({ kind: "denied" });
  expect(await sessions.actor(app.token)).toBeNull();
  expect(await sessions.actor(other.token)).toBeNull();
  expect(Boolean(await sessions.actor(verified.session.token))).toBe(true);
  expect(Object.keys(verified).sort()).toEqual([
    "enrollmentId",
    "session",
    "version",
  ]);
  await expect(
    service.verify(
      app.token,
      credentials,
      started.enrollmentId,
      "3",
      localTotp(started.secret),
    ),
  ).rejects.toMatchObject({ kind: "denied" });
  let recovery = await service.issueRecovery(
    verified.session.token,
    credentials,
    started.enrollmentId,
    verified.version,
    localTotp(started.secret),
  );
  expect(recovery.version).toBe("4");
  expect(Object.keys(recovery).sort()).toEqual([
    "codes",
    "enrollmentId",
    "receipt",
    "version",
  ]);
  await expect(
    service.acknowledgeRecovery(
      verified.session.token,
      credentials,
      started.enrollmentId,
      recovery.version,
      localTotp(started.secret),
      randomBytes(32).toString("base64url"),
    ),
  ).rejects.toThrow("Database operation unavailable");
  expect(Boolean(await sessions.actor(verified.session.token))).toBe(true);
  const oldRecovery = recovery;
  // Real external-state divergence: provider set is absent while the app still
  // records issuance, as can happen across interrupted recovery operations.
  const proof = await auth.signIn(credentials.email, credentials.password);
  const factorId = (await auth.identity(proof.accessToken)).totpFactorIds[0];
  const recoveryChallenge = await auth.challengeTotp(
    proof.accessToken,
    factorId,
  );
  const elevatedRecovery = await auth.verifyTotp(
    proof.accessToken,
    factorId,
    recoveryChallenge,
    localTotp(started.secret),
  );
  await auth.deleteRecoveryCodes(elevatedRecovery.accessToken);
  expect(
    await auth.recoveryStatusIfEnrolled(elevatedRecovery.accessToken),
  ).toBeNull();
  await expect(
    auth.recoveryStatusIfEnrolled("invalid-test-token"),
  ).rejects.toMatchObject({ kind: "denied" });
  recovery = await service.replaceRecovery(
    verified.session.token,
    credentials,
    started.enrollmentId,
    recovery.version,
    localTotp(started.secret),
  );
  expect(recovery.version).toBe("5");
  const resumed = await service.status(verified.session.token);
  expect(resumed?.state).toBe("verified");
  expect(resumed?.version).toBe("5");
  expect("recovery_receipt_hash" in resumed!).toBe(false);
  const regenerated = recovery;
  recovery = await service.replaceRecovery(
    verified.session.token,
    credentials,
    started.enrollmentId,
    recovery.version,
    localTotp(started.secret),
  );
  expect(recovery.version).toBe("6");
  await expect(
    sessions.login(credentials.email, credentials.password, undefined, {
      method: "recovery",
      code: regenerated.codes[0],
    }),
  ).rejects.toMatchObject({ kind: "denied" });
  await expect(
    service.acknowledgeRecovery(
      verified.session.token,
      credentials,
      started.enrollmentId,
      recovery.version,
      localTotp(started.secret),
      oldRecovery.receipt,
    ),
  ).rejects.toThrow("Database operation unavailable");
  await expect(
    sessions.login(credentials.email, credentials.password, undefined, {
      method: "recovery",
      code: oldRecovery.codes[0],
    }),
  ).rejects.toMatchObject({ kind: "denied" });
  const enabled = await service.acknowledgeRecovery(
    verified.session.token,
    credentials,
    started.enrollmentId,
    recovery.version,
    localTotp(started.secret),
    recovery.receipt,
  );
  expect(enabled.version).toBe("7");
  expect(await sessions.actor(verified.session.token)).toBeNull();
  expect(Boolean(await sessions.actor(enabled.session.token))).toBe(true);
  const recovered = await sessions.login(
    credentials.email,
    credentials.password,
    undefined,
    { method: "recovery", code: recovery.codes[0] },
  );
  expect(Boolean(await sessions.actor(recovered.token))).toBe(true);
  const removalHash = createHash("sha256")
    .update(randomBytes(32))
    .digest("hex");
  const actorHash = createHash("sha256")
    .update(enabled.session.token)
    .digest("hex");
  const removalLogin = await auth.signIn(
    credentials.email,
    credentials.password,
  );
  await expect(
    db.query("SELECT app_internal.authorize_mfa_removal($1,$2,$3,$4,$5)", [
      actorHash,
      removalLogin.accessToken,
      started.enrollmentId,
      enabled.version,
      removalHash,
    ]),
  ).rejects.toThrow("Database operation unavailable");
  const removalFactor = (await auth.identity(removalLogin.accessToken))
    .totpFactorIds[0];
  const removalChallenge = await auth.challengeTotp(
    removalLogin.accessToken,
    removalFactor,
  );
  const removalProof = await auth.verifyTotp(
    removalLogin.accessToken,
    removalFactor,
    removalChallenge,
    localTotp(started.secret),
  );
  const authorized = await db.query(
    "SELECT app_internal.authorize_mfa_removal($1,$2,$3,$4,$5) AS state",
    [
      actorHash,
      removalProof.accessToken,
      started.enrollmentId,
      enabled.version,
      removalHash,
    ],
  );
  expect(authorized.rows[0].state).toBe("disabling");
  expect(await sessions.actor(enabled.session.token)).toBeNull();
  expect(await sessions.actor(recovered.token)).toBeNull();
  await expect(
    db.query("SELECT app_internal.finish_mfa_removal($1,$2,$3)", [
      removalProof.accessToken,
      started.enrollmentId,
      "a".repeat(64),
    ]),
  ).rejects.toThrow("Database operation unavailable");
  await auth.deleteRecoveryCodes(removalProof.accessToken);
  await auth.unenrollFactor(removalProof.accessToken, removalFactor);
  const afterRemoval = await auth.signIn(
    credentials.email,
    credentials.password,
  );
  expect((await auth.identity(afterRemoval.accessToken)).mfaRequired).toBe(
    false,
  );
  expect(
    (
      await db.query(
        "SELECT app_internal.finish_mfa_removal($1,$2,$3) AS state",
        [afterRemoval.accessToken, started.enrollmentId, removalHash],
      )
    ).rows[0].state,
  ).toBe("disabled");
  await expect(
    db.query("SELECT app_internal.finish_mfa_removal($1,$2,$3)", [
      afterRemoval.accessToken,
      started.enrollmentId,
      removalHash,
    ]),
  ).rejects.toThrow("Database operation unavailable");
  const afterDisabled = await sessions.login(
    credentials.email,
    credentials.password,
  );
  expect(Boolean(await sessions.actor(afterDisabled.token))).toBe(true);
}, 30_000);

test("factor binding requires current version and verification requires signed AAL2", async () => {
  const email = `binding-${randomUUID()}@ourspace.test`;
  const password = randomUUID() + "!Aa9";
  await auth.signUp(email, password);
  expect(
    (await fetch(await confirmationLink(email), { redirect: "manual" })).status,
  ).toBe(303);
  const app = await sessions.login(email, password, "Synthetic binding");
  const hash = createHash("sha256").update(app.token).digest("hex");
  const providerSession = await auth.signIn(email, password);
  const id = randomUUID();
  await db.query("SELECT app_internal.begin_mfa_enrollment($1,$2,$3)", [
    hash,
    providerSession.accessToken,
    id,
  ]);
  const factor = await auth.enrollTotp(providerSession.accessToken);
  const record = (
    token: string,
    version: number,
    factorId: string,
    verified: boolean,
  ) =>
    db.query(
      "SELECT app_internal.record_mfa_factor($1,$2,$3,$4,$5,$6) AS version",
      [hash, token, id, version, factorId, verified],
    );
  await expect(
    record(providerSession.accessToken, 99, factor.id, false),
  ).rejects.toThrow("Database operation unavailable");
  expect(
    (await record(providerSession.accessToken, 1, factor.id, false)).rows[0]
      .version,
  ).toBe("2");
  expect(
    (await record(providerSession.accessToken, 2, factor.id, false)).rows[0]
      .version,
  ).toBe("2");
  await expect(
    record(providerSession.accessToken, 2, randomUUID(), false),
  ).rejects.toThrow("Database operation unavailable");
  await expect(
    record(providerSession.accessToken, 2, factor.id, true),
  ).rejects.toThrow("Database operation unavailable");
  const challenge = await auth.challengeTotp(
    providerSession.accessToken,
    factor.id,
  );
  const elevated = await auth.verifyTotp(
    providerSession.accessToken,
    factor.id,
    challenge,
    localTotp(factor.secret),
  );
  expect(
    (await auth.identity(elevated.accessToken)).totpFactorIds.includes(
      factor.id,
    ),
  ).toBe(true);
  const attempts = await Promise.allSettled([
    record(elevated.accessToken, 2, factor.id, true),
    record(elevated.accessToken, 2, factor.id, true),
  ]);
  expect(
    attempts.filter((result) => result.status === "fulfilled").length,
  ).toBe(1);
  expect(await sessions.actor(app.token)).toBeNull();
  await expect(
    record(elevated.accessToken, 3, factor.id, true),
  ).rejects.toThrow("Database operation unavailable");
  const fresh = await sessions.login(email, password, undefined, {
    method: "totp",
    code: localTotp(factor.secret),
  });
  const status = await db.query(
    "SELECT * FROM app_internal.current_mfa_enrollment($1)",
    [createHash("sha256").update(fresh.token).digest("hex")],
  );
  expect(status.rows[0].state).toBe("verified");
  expect(status.rows[0].version).toBe("3");
  expect(status.rows[0].enabled_at).toBeNull();
  const freshHash = createHash("sha256").update(fresh.token).digest("hex");
  const receiptHash = createHash("sha256")
    .update(randomBytes(32))
    .digest("hex");
  const recovery = (
    token: string,
    version: number,
    receipt: string,
    acknowledge: boolean,
  ) =>
    db.query(
      "SELECT app_internal.record_mfa_recovery($1,$2,$3,$4,$5,$6) AS version",
      [freshHash, token, id, version, receipt, acknowledge],
    );
  await expect(
    recovery(elevated.accessToken, 3, receiptHash, true),
  ).rejects.toThrow("Database operation unavailable");
  const low = await auth.signIn(email, password);
  await expect(
    recovery(low.accessToken, 3, receiptHash, false),
  ).rejects.toThrow("Database operation unavailable");
  const codes = await auth.generateRecoveryCodes(elevated.accessToken);
  expect((await auth.recoveryStatus(elevated.accessToken)).remaining).toBe(
    codes.length,
  );
  expect(
    (await recovery(elevated.accessToken, 3, receiptHash, false)).rows[0]
      .version,
  ).toBe("4");
  expect(
    (await recovery(elevated.accessToken, 4, receiptHash, false)).rows[0]
      .version,
  ).toBe("4");
  await expect(
    recovery(elevated.accessToken, 3, receiptHash, true),
  ).rejects.toThrow("Database operation unavailable");
  await expect(
    recovery(elevated.accessToken, 4, "a".repeat(64), true),
  ).rejects.toThrow("Database operation unavailable");
  const acknowledgments = await Promise.allSettled([
    recovery(elevated.accessToken, 4, receiptHash, true),
    recovery(elevated.accessToken, 4, receiptHash, true),
  ]);
  expect(
    acknowledgments.filter((result) => result.status === "fulfilled").length,
  ).toBe(1);
  expect(await sessions.actor(fresh.token)).toBeNull();
  const enabledSession = await sessions.login(email, password, undefined, {
    method: "recovery",
    code: codes[0],
  });
  const enabled = await db.query(
    "SELECT * FROM app_internal.current_mfa_enrollment($1)",
    [createHash("sha256").update(enabledSession.token).digest("hex")],
  );
  expect(enabled.rows[0].state).toBe("enabled");
  expect(enabled.rows[0].version).toBe("5");
  expect(Boolean(enabled.rows[0].recovery_acknowledged_at)).toBe(true);
  expect("recovery_receipt_hash" in enabled.rows[0]).toBe(false);
}, 30_000);

async function confirmationLink(email: string): Promise<string> {
  for (let attempt = 0; attempt < 20; attempt++) {
    const listing = await (
      await fetch("http://127.0.0.1:55434/api/v1/messages")
    ).json();
    const message = listing.messages.find(
      (item: { To: { Address: string }[] }) =>
        item.To.some((to) => to.Address === email),
    );
    if (message) {
      const detail = await (
        await fetch(
          `http://127.0.0.1:55434/api/v1/message/${encodeURIComponent(message.ID)}`,
        )
      ).json();
      const link = String(detail.HTML).match(
        /http:\/\/127\.0\.0\.1:(?:55433\/verify|3102\/account\/recovery-link)[^"<>\s]+/,
      );
      if (link) return link[0].replaceAll("&amp;", "&");
    }
    await new Promise((resolve) => setTimeout(resolve, 250));
  }
  throw new Error("Local confirmation message was not received");
}

test("real provider requires email confirmation and isolates two identities", async () => {
  const identities: string[] = [];
  let foreignRecoveryCode = "";
  const issued: Awaited<ReturnType<SessionService["login"]>>[] = [];
  let firstProviderToken = "";
  for (const label of ["a", "b"]) {
    const email = `provider-${label}-${randomUUID()}@ourspace.test`;
    const password = randomUUID() + "!Aa9";
    await auth.signUp(email, password);
    await expect(auth.signIn(email, password)).rejects.toMatchObject({
      kind: "denied",
    });
    await expect(
      sessions.login(email, password, "Synthetic"),
    ).rejects.toMatchObject({ kind: "denied" });
    const link = await confirmationLink(email);
    const verification = await fetch(link, { redirect: "manual" });
    expect(verification.status).toBe(303);
    const session = await auth.signIn(email, password);
    expect(typeof session.accessToken).toBe("string");
    const identity = await auth.identity(session.accessToken);
    expect(identity.email === email).toBe(true);
    identities.push(identity.id);
    const current = await sessions.login(email, password, `Synthetic ${label}`);
    issued.push(current);
    const currentHash = createHash("sha256")
      .update(current.token)
      .digest("hex");
    const enrollmentId = randomUUID();
    if (label === "a") firstProviderToken = session.accessToken;
    if (label === "b") {
      await expect(
        db.query("SELECT app_internal.begin_mfa_enrollment($1,$2,$3)", [
          currentHash,
          firstProviderToken,
          enrollmentId,
        ]),
      ).rejects.toThrow("Database operation unavailable");
      await expect(
        db.query("SELECT app_internal.record_mfa_factor($1,$2,$3,$4,$5,$6)", [
          currentHash,
          firstProviderToken,
          enrollmentId,
          1,
          randomUUID(),
          false,
        ]),
      ).rejects.toThrow("Database operation unavailable");
    }
    const begin = () =>
      db.query("SELECT app_internal.begin_mfa_enrollment($1,$2,$3) AS id", [
        currentHash,
        session.accessToken,
        enrollmentId,
      ]);
    const retries = await Promise.all([begin(), begin()]);
    expect(retries.every((result) => result.rows[0].id === enrollmentId)).toBe(
      true,
    );
    await expect(
      db.query("SELECT app_internal.begin_mfa_enrollment($1,$2,$3)", [
        currentHash,
        session.accessToken,
        randomUUID(),
      ]),
    ).rejects.toThrow("Database operation unavailable");
    const enrollment = await db.query(
      "SELECT * FROM app_internal.current_mfa_enrollment($1)",
      [currentHash],
    );
    expect(enrollment.rows.length).toBe(1);
    expect(enrollment.rows[0].id).toBe(enrollmentId);
    expect(enrollment.rows[0].state).toBe("pending");
    expect(enrollment.rows[0].version).toBe("1");
    expect(
      (
        await db.query(
          "SELECT * FROM app_internal.current_mfa_enrollment($1)",
          ["invalid"],
        )
      ).rows.length,
    ).toBe(0);
    await expect(db.query("SELECT * FROM account_platform.mfa_enrollments")).rejects.toThrow(
      "Database operation unavailable",
    );
    expect(await sessions.actor(current.token)).toBe(identity.id);
    const other = await sessions.login(email, password);
    expect(other.token === current.token).toBe(false);
    expect(await sessions.revoke(current.token, other.id)).toBe(true);
    expect(await sessions.actor(other.token)).toBeNull();
    const revokedHash = createHash("sha256").update(other.token).digest("hex");
    await expect(
      db.query("SELECT app_internal.begin_mfa_enrollment($1,$2,$3)", [
        revokedHash,
        session.accessToken,
        enrollmentId,
      ]),
    ).rejects.toThrow("Database operation unavailable");
    expect(
      (
        await db.query(
          "SELECT * FROM app_internal.current_mfa_enrollment($1)",
          [revokedHash],
        )
      ).rows.length,
    ).toBe(0);
    const additional = await sessions.login(email, password);
    const ownList = await sessions.list(current.token);
    expect(
      ownList.some((item) => item.id === current.id && item.is_current),
    ).toBe(true);
    expect(
      ownList.some((item) => item.id === additional.id && !item.is_current),
    ).toBe(true);
    expect(await sessions.revokeOthers(current.token)).toBe(1);
    expect(await sessions.actor(additional.token)).toBeNull();
    expect(await sessions.actor(current.token)).toBe(identity.id);
    expect(await sessions.revokeOthers(current.token)).toBe(0);
    const hash = createHash("sha256").update(randomBytes(32)).digest("hex");
    const appSessionId = randomUUID();
    await db.query("SELECT app_internal.issue_verified_session($1,$2,$3,$4)", [
      session.accessToken,
      `Synthetic ${label}`,
      appSessionId,
      hash,
    ]);
    expect(
      (await db.query("SELECT app_internal.session_actor($1) AS actor", [hash]))
        .rows[0].actor,
    ).toBe(identity.id);
    await expect(
      db.query("SELECT * FROM app_internal.auth_verifier"),
    ).rejects.toThrow("Database operation unavailable");
    const parts = session.accessToken.split(".");
    const forgedClaims = JSON.parse(
      Buffer.from(parts[1], "base64url").toString(),
    );
    forgedClaims.sub = randomUUID();
    const forged =
      parts[0] +
      "." +
      Buffer.from(JSON.stringify(forgedClaims)).toString("base64url") +
      "." +
      parts[2];
    await expect(
      db.query("SELECT app_internal.issue_verified_session($1,$2,$3,$4)", [
        forged,
        "Forged",
        randomUUID(),
        hash,
      ]),
    ).rejects.toThrow("Database operation unavailable");
    await expect(
      auth.signIn(email, randomUUID() + "!Aa9"),
    ).rejects.toMatchObject({ kind: "denied" });
    if (label === "a") {
      const factor = await auth.enrollTotp(session.accessToken);
      const challenge = await auth.challengeTotp(
        session.accessToken,
        factor.id,
      );
      const wrongCode = String(
        (Number(localTotp(factor.secret)) + 1) % 1000000,
      ).padStart(6, "0");
      await expect(
        auth.verifyTotp(session.accessToken, factor.id, challenge, wrongCode),
      ).rejects.toMatchObject({ kind: "denied" });
      const verified = await auth.verifyTotp(
        session.accessToken,
        factor.id,
        challenge,
        localTotp(factor.secret),
      );
      expect((await auth.identity(verified.accessToken)).id).toBe(identity.id);
      await expect(
        auth.verifyTotp(
          session.accessToken,
          factor.id,
          challenge,
          localTotp(factor.secret),
        ),
      ).rejects.toMatchObject({ kind: "denied" });
      expect((await auth.identity(session.accessToken)).mfaRequired).toBe(true);
      await expect(sessions.login(email, password)).rejects.toMatchObject({
        kind: "mfa_required",
      });
      const recoveryProbe = await fetch(
        "http://127.0.0.1:55433/factors/recovery-codes",
        {
          headers: { Authorization: `Bearer ${verified.accessToken}` },
        },
      );
      expect(recoveryProbe.status).toBe(404);
      expect((await recoveryProbe.json()).error_code).toBe(
        "mfa_factor_not_found",
      );
      const low = await auth.signIn(email, password);
      await expect(
        auth.generateRecoveryCodes(low.accessToken),
      ).rejects.toMatchObject({ kind: "denied" });
      const codes = await auth.generateRecoveryCodes(verified.accessToken);
      const status = await auth.recoveryStatus(verified.accessToken);
      expect(status.remaining).toBe(codes.length);
      const redeemed = await auth.verifyRecoveryCode(low.accessToken, codes[0]);
      expect((await auth.identity(redeemed.accessToken)).id).toBe(identity.id);
      await expect(
        auth.verifyRecoveryCode(low.accessToken, codes[0]),
      ).rejects.toMatchObject({ kind: "denied" });
      expect((await auth.recoveryStatus(verified.accessToken)).remaining).toBe(
        codes.length - 1,
      );
      const concurrent = await Promise.allSettled([
        auth.verifyRecoveryCode(low.accessToken, codes[1]),
        auth.verifyRecoveryCode(low.accessToken, codes[1]),
      ]);
      expect(
        concurrent.filter((result) => result.status === "fulfilled").length,
      ).toBe(1);
      expect(
        concurrent.filter((result) => result.status === "rejected").length,
      ).toBe(1);
      const rotated = await auth.generateRecoveryCodes(
        verified.accessToken,
        true,
      );
      foreignRecoveryCode = rotated[1];
      await expect(
        auth.verifyRecoveryCode(low.accessToken, codes[2]),
      ).rejects.toMatchObject({ kind: "denied" });
      expect((await auth.recoveryStatus(verified.accessToken)).remaining).toBe(
        rotated.length,
      );
      const recovered = await auth.verifyRecoveryCode(
        low.accessToken,
        rotated[0],
      );
      expect((await auth.identity(recovered.accessToken)).id).toBe(identity.id);
      const recoveryLogin = await sessions.login(email, password, undefined, {
        method: "recovery",
        code: rotated[2],
      });
      expect(await sessions.actor(recoveryLogin.token)).toBe(identity.id);
      await expect(
        sessions.login(email, password, undefined, {
          method: "recovery",
          code: rotated[2],
        }),
      ).rejects.toMatchObject({ kind: "denied" });
      await expect(
        sessions.login(email, password, undefined, {
          method: "totp",
          code: "123456",
          factorId: randomUUID(),
        }),
      ).rejects.toMatchObject({ kind: "denied" });
      const totpLogin = await sessions.login(email, password, undefined, {
        method: "totp",
        code: localTotp(factor.secret),
      });
      expect(await sessions.actor(totpLogin.token)).toBe(identity.id);
    } else {
      await expect(
        auth.verifyRecoveryCode(session.accessToken, foreignRecoveryCode),
      ).rejects.toMatchObject({ kind: "denied" });
    }
  }
  expect(new Set(identities).size).toBe(2);
  expect(await sessions.revoke(issued[0].token, issued[1].id)).toBe(false);
  expect(
    (await sessions.list(issued[0].token)).some(
      (item) => item.id === issued[1].id,
    ),
  ).toBe(false);
  expect(await sessions.revoke(issued[0].token, issued[0].id)).toBe(true);
  expect(await sessions.actor(issued[0].token)).toBeNull();
  expect(await sessions.actor(issued[1].token)).toBe(identities[1]);
  expect(await sessions.actor("malformed")).toBeNull();
  await expect(auth.identity("invalid-test-token")).rejects.toMatchObject({
    kind: "denied",
  });
}, 30_000);

test("provider cancellation and MFA removal enforce ownership and step-up", async () => {
  const email = `lifecycle-${randomUUID()}@ourspace.test`;
  const password = randomUUID() + "!Aa9";
  await auth.signUp(email, password);
  expect(
    (await fetch(await confirmationLink(email), { redirect: "manual" })).status,
  ).toBe(303);
  const initial = await auth.signIn(email, password);
  const pending = await auth.enrollTotp(initial.accessToken);
  expect((await auth.identity(initial.accessToken)).mfaRequired).toBe(false);
  await auth.unenrollFactor(initial.accessToken, pending.id);
  await expect(
    auth.challengeTotp(initial.accessToken, pending.id),
  ).rejects.toMatchObject({ kind: "denied" });
  await expect(
    auth.unenrollFactor(initial.accessToken, pending.id),
  ).rejects.toMatchObject({ kind: "denied" });
  const factor = await auth.enrollTotp(initial.accessToken);
  const challenge = await auth.challengeTotp(initial.accessToken, factor.id);
  const elevated = await auth.verifyTotp(
    initial.accessToken,
    factor.id,
    challenge,
    localTotp(factor.secret),
  );
  const codes = await auth.generateRecoveryCodes(elevated.accessToken);
  const low = await auth.signIn(email, password);
  await expect(
    auth.unenrollFactor(low.accessToken, factor.id),
  ).rejects.toMatchObject({ kind: "denied" });
  await expect(auth.deleteRecoveryCodes(low.accessToken)).rejects.toMatchObject(
    { kind: "denied" },
  );
  expect((await auth.recoveryStatus(elevated.accessToken)).remaining).toBe(
    codes.length,
  );
  const otherEmail = `lifecycle-other-${randomUUID()}@ourspace.test`;
  await auth.signUp(otherEmail, password);
  expect(
    (await fetch(await confirmationLink(otherEmail), { redirect: "manual" }))
      .status,
  ).toBe(303);
  const other = await auth.signIn(otherEmail, password);
  await expect(
    auth.unenrollFactor(other.accessToken, factor.id),
  ).rejects.toMatchObject({ kind: "denied" });
  expect((await auth.identity(elevated.accessToken)).mfaRequired).toBe(true);
  await auth.deleteRecoveryCodes(elevated.accessToken);
  await expect(auth.recoveryStatus(elevated.accessToken)).rejects.toMatchObject(
    { kind: "denied" },
  );
  await expect(
    auth.verifyRecoveryCode(low.accessToken, codes[0]),
  ).rejects.toMatchObject({ kind: "denied" });
  await auth.unenrollFactor(elevated.accessToken, factor.id);
  const fresh = await auth.signIn(email, password);
  expect((await auth.identity(fresh.accessToken)).mfaRequired).toBe(false);
  await expect(
    auth.challengeTotp(fresh.accessToken, factor.id),
  ).rejects.toMatchObject({ kind: "denied" });
}, 30_000);

test("password recovery transport updates only the proven identity and rejects later replay", async () => {
  const email = `reset-${randomUUID()}@ourspace.test`;
  const otherEmail = `reset-other-${randomUUID()}@ourspace.test`;
  const password = randomUUID() + "!Aa9";
  const nextPassword = randomUUID() + "!Bb8";
  for (const address of [email, otherEmail]) {
    await auth.signUp(address, password);
    const response = await fetch(await confirmationLink(address), {
      redirect: "manual",
    });
    expect(response.status).toBe(303);
  }
  const before = await auth.signIn(email, password);
  const owner = await auth.identity(before.accessToken);
  await auth.requestPasswordRecovery(`absent-${randomUUID()}@ourspace.test`);
  await auth.requestPasswordRecovery(email);
  const link = new URL(await confirmationLink(email));
  expect(link.searchParams.get("type")).toBe("recovery");
  const token = link.searchParams.get("token")!;
  await expect(
    auth.verifyPasswordRecovery("a".repeat(64)),
  ).rejects.toMatchObject({ kind: "denied" });
  const outcomes = await Promise.allSettled([
    auth.verifyPasswordRecovery(token),
    auth.verifyPasswordRecovery(token),
  ]);
  // Provider alone has a concurrent redemption race (observed two successes).
  // Application integration must serialize redemption before exposing this flow.
  const successful = outcomes.filter(
    (result) => result.status === "fulfilled",
  ).length;
  expect(successful >= 1 && successful <= 2).toBe(true);
  const winner = outcomes.find(
    (result) => result.status === "fulfilled",
  ) as PromiseFulfilledResult<
    Awaited<ReturnType<AuthProvider["verifyPasswordRecovery"]>>
  >;
  expect((await auth.identity(winner.value.accessToken)).id === owner.id).toBe(
    true,
  );
  await auth.updatePassword(winner.value.accessToken, nextPassword);
  await expect(auth.signIn(email, password)).rejects.toMatchObject({
    kind: "denied",
  });
  expect(
    (await auth.identity((await auth.signIn(email, nextPassword)).accessToken))
      .id === owner.id,
  ).toBe(true);
  await auth.signIn(otherEmail, password);
  await expect(auth.signIn(otherEmail, nextPassword)).rejects.toMatchObject({
    kind: "denied",
  });
  await expect(auth.verifyPasswordRecovery(token)).rejects.toMatchObject({
    kind: "denied",
  });
}, 30_000);

test("application recovery consumes proof once across concurrent service instances", async () => {
  const email = `consume-${randomUUID()}@ourspace.test`;
  await auth.signUp(email, randomUUID() + "!Aa9");
  expect(
    (await fetch(await confirmationLink(email), { redirect: "manual" })).status,
  ).toBe(303);
  await auth.requestPasswordRecovery(email);
  const link = new URL(await confirmationLink(email));
  expect(link.searchParams.get("type")).toBe("recovery");
  const token = link.searchParams.get("token")!;
  const first = new RecoveryService(db, auth);
  const second = new RecoveryService(db, auth);
  const results = await Promise.allSettled([
    first.exchange(token),
    second.exchange(token),
  ]);
  expect(results.filter((result) => result.status === "fulfilled").length).toBe(
    1,
  );
  await expect(second.exchange(token)).rejects.toMatchObject({
    kind: "denied",
  });
  // Invalid provider proof is still burned; retries cannot reopen a failed exchange.
  const invalid = randomBytes(32).toString("hex");
  await expect(first.exchange(invalid)).rejects.toMatchObject({
    kind: "denied",
  });
  const digest = createHash("sha256").update(invalid).digest("hex");
  const consumed = await db.query<{ consumed: boolean }>(
    "SELECT app_internal.consume_password_recovery($1) AS consumed",
    [digest],
  );
  expect(consumed.rows[0].consumed).toBe(false);
  await expect(
    db.query("SELECT * FROM app_internal.password_recovery_consumptions"),
  ).rejects.toThrow();
  await expect(
    db.query("DELETE FROM app_internal.password_recovery_consumptions"),
  ).rejects.toThrow();
}, 30_000);

test("credential invalidation revokes own sessions and rejects pre-boundary issuance", async () => {
  const password = randomUUID() + "!Aa9";
  const email = `boundary-${randomUUID()}@ourspace.test`;
  const other = `boundary-other-${randomUUID()}@ourspace.test`;
  for (const address of [email, other]) {
    await auth.signUp(address, password);
    await fetch(await confirmationLink(address), { redirect: "manual" });
  }
  const a = await sessions.login(
    email,
    password,
    "Synthetic credential boundary",
  );
  const b = await sessions.login(other, password, "Synthetic other account");
  const proof = await auth.signIn(email, password);
  const event = randomUUID();
  const invalidate = () =>
    db.query<{ changed: boolean }>(
      "SELECT app_internal.invalidate_credential_sessions($1,$2) AS changed",
      [proof.accessToken, event],
    );
  expect((await invalidate()).rows[0].changed).toBe(true);
  expect((await invalidate()).rows[0].changed).toBe(false);
  expect(await sessions.actor(a.token)).toBeNull();
  expect(Boolean(await sessions.actor(b.token))).toBe(true);
  await expect(
    db.query("SELECT app_internal.issue_verified_session($1,$2,$3,$4)", [
      proof.accessToken,
      "Synthetic",
      randomUUID(),
      randomBytes(32).toString("hex"),
    ]),
  ).rejects.toThrow();
  await expect(
    db.query("SELECT * FROM account_platform.credential_security_events"),
  ).rejects.toThrow();
  await new Promise((resolve) => setTimeout(resolve, 1100));
  const fresh = await sessions.login(email, password);
  expect(Boolean(await sessions.actor(fresh.token))).toBe(true);
}, 30_000);

test("credential change gate blocks fresh sessions until same-account receipt completion", async () => {
  const email = `gate-${randomUUID()}@ourspace.test`;
  const other = `gate-other-${randomUUID()}@ourspace.test`;
  const password = randomUUID() + "!Aa9";
  for (const address of [email, other]) {
    await auth.signUp(address, password);
    await fetch(await confirmationLink(address), { redirect: "manual" });
  }
  const old = await sessions.login(email, password, "Synthetic gate");
  await sessions.login(other, password, "Synthetic other");
  const proof = await auth.signIn(email, password);
  const foreign = await auth.signIn(other, password);
  const id = randomUUID();
  const receipt = randomBytes(32).toString("hex");
  await db.query("SELECT app_internal.begin_credential_change($1,$2,$3)", [
    proof.accessToken,
    id,
    receipt,
  ]);
  expect(await sessions.actor(old.token)).toBeNull();
  await new Promise((resolve) => setTimeout(resolve, 1100));
  // Freshly issued JWT still cannot pass the durable pending gate.
  await expect(sessions.login(email, password)).rejects.toThrow();
  await expect(
    db.query("SELECT app_internal.finish_credential_change($1,$2,$3)", [
      foreign.accessToken,
      id,
      receipt,
    ]),
  ).rejects.toThrow();
  await expect(
    db.query("SELECT app_internal.finish_credential_change($1,$2,$3)", [
      proof.accessToken,
      id,
      randomBytes(32).toString("hex"),
    ]),
  ).rejects.toThrow();
  const nextPassword = randomUUID() + "!Bb8";
  await auth.updatePassword(proof.accessToken, nextPassword);
  const updatedProof = await auth.signIn(email, nextPassword);
  await db.query("SELECT app_internal.finish_credential_change($1,$2,$3)", [
    updatedProof.accessToken,
    id,
    receipt,
  ]);
  await expect(
    db.query("SELECT app_internal.finish_credential_change($1,$2,$3)", [
      updatedProof.accessToken,
      id,
      receipt,
    ]),
  ).rejects.toThrow();
  await new Promise((resolve) => setTimeout(resolve, 1100));
  expect(
    Boolean(
      await sessions.actor((await sessions.login(email, nextPassword)).token),
    ),
  ).toBe(true);
  await expect(auth.signIn(email, password)).rejects.toMatchObject({
    kind: "denied",
  });
}, 30_000);

test("recovery service prepares before mutation and completes or reconciles provider update", async () => {
  for (const mode of ["normal", "interrupted", "mfa"]) {
    const email = `reset-service-${randomUUID()}@ourspace.test`;
    const password = randomUUID() + "!Aa9";
    const next = randomUUID() + "!Bb8";
    await auth.signUp(email, password);
    await fetch(await confirmationLink(email), { redirect: "manual" });
    const old = await sessions.login(
      email,
      password,
      "Synthetic reset service",
    );
    let secret = "";
    if (mode === "mfa") {
      const login = await auth.signIn(email, password);
      const factor = await auth.enrollTotp(login.accessToken);
      secret = factor.secret;
      await auth.verifyTotp(
        login.accessToken,
        factor.id,
        await auth.challengeTotp(login.accessToken, factor.id),
        localTotp(secret),
      );
    }
    await auth.requestPasswordRecovery(email);
    const link = new URL(await confirmationLink(email));
    const service = new RecoveryService(db, auth);
    const prepared = await service.prepare(
      link.searchParams.get("token")!,
      secret ? { method: "totp", code: localTotp(secret) } : undefined,
    );
    expect(await sessions.actor(old.token)).toBeNull();
    await auth.signIn(email, password); // prepare has not changed provider password
    await expect(
      service.complete(
        prepared.accessToken,
        prepared.id,
        randomBytes(32).toString("base64url"),
        next,
      ),
    ).rejects.toThrow();
    await auth.signIn(email, password); // wrong receipt has no credential side effect
    if (mode === "interrupted")
      await auth.updatePassword(prepared.accessToken, next);
    await service.complete(
      prepared.accessToken,
      prepared.id,
      prepared.receipt,
      next,
    );
    await expect(auth.signIn(email, password)).rejects.toMatchObject({
      kind: "denied",
    });
    await expect(
      service.complete(
        prepared.accessToken,
        prepared.id,
        prepared.receipt,
        randomUUID() + "!Cc7",
      ),
    ).rejects.toThrow();
    await new Promise((resolve) => setTimeout(resolve, 1100));
    expect(
      Boolean(
        await sessions.actor(
          (
            await sessions.login(
              email,
              next,
              undefined,
              secret ? { method: "totp", code: localTotp(secret) } : undefined,
            )
          ).token,
        ),
      ),
    ).toBe(true);
  }
}, 30_000);

test("fresh recovery email renews lost prepare receipt while keeping the login gate closed", async () => {
  const email = `renew-reset-${randomUUID()}@ourspace.test`;
  const password = randomUUID() + "!Aa9";
  const next = randomUUID() + "!Bb8";
  await auth.signUp(email, password);
  await fetch(await confirmationLink(email), { redirect: "manual" });
  await sessions.login(email, password, "Synthetic receipt renewal");
  const service = new RecoveryService(db, auth);
  await auth.requestPasswordRecovery(email);
  const firstLink = new URL(await confirmationLink(email));
  const first = await service.prepare(firstLink.searchParams.get("token")!);
  // Respect the real provider recovery-email cooldown (60 seconds).
  await new Promise((resolve) => setTimeout(resolve, 61_000));
  await auth.requestPasswordRecovery(email);
  const nextLink = new URL(await confirmationLink(email));
  expect(
    nextLink.searchParams.get("token") === firstLink.searchParams.get("token"),
  ).toBe(false);
  const renewed = await service.prepare(nextLink.searchParams.get("token")!);
  expect(renewed.id === first.id).toBe(true);
  expect(renewed.receipt === first.receipt).toBe(false);
  await expect(
    service.complete(first.accessToken, first.id, first.receipt, next),
  ).rejects.toThrow();
  await expect(sessions.login(email, password)).rejects.toThrow();
  await auth.signIn(email, password);
  await service.complete(
    renewed.accessToken,
    renewed.id,
    renewed.receipt,
    next,
  );
  await new Promise((resolve) => setTimeout(resolve, 1100));
  expect(
    Boolean(await sessions.actor((await sessions.login(email, next)).token)),
  ).toBe(true);
}, 90_000);

test("verified account can reset before its first application login", async () => {
  const email = `first-reset-${randomUUID()}@ourspace.test`;
  const password = randomUUID() + "!Aa9";
  const next = randomUUID() + "!Bb8";
  await auth.signUp(email, password, "Synthetic first recovery");
  await fetch(await confirmationLink(email), { redirect: "manual" });
  await auth.requestPasswordRecovery(email);
  const link = new URL(await confirmationLink(email));
  const service = new RecoveryService(db, auth);
  const prepared = await service.prepare(link.searchParams.get("token")!);
  await service.complete(
    prepared.accessToken,
    prepared.id,
    prepared.receipt,
    next,
  );
  await new Promise((resolve) => setTimeout(resolve, 1100));
  expect(
    Boolean(await sessions.actor((await sessions.login(email, next)).token)),
  ).toBe(true);
  await expect(auth.signIn(email, password)).rejects.toMatchObject({
    kind: "denied",
  });
}, 30_000);

test("password reset revokes prior provider refresh sessions without affecting another identity", async () => {
  const email = `refresh-reset-${randomUUID()}@ourspace.test`;
  const otherEmail = `refresh-other-${randomUUID()}@ourspace.test`;
  const password = randomUUID() + "!Aa9";
  const next = randomUUID() + "!Bb8";
  for (const address of [email, otherEmail]) {
    await auth.signUp(address, password);
    expect(
      (await fetch(await confirmationLink(address), { redirect: "manual" }))
        .status,
    ).toBe(303);
  }
  const first = await auth.signIn(email, password);
  const second = await auth.signIn(email, password);
  const other = await auth.signIn(otherEmail, password);
  const refresh = (refreshToken: string) =>
    fetch("http://127.0.0.1:55433/token?grant_type=refresh_token", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ refresh_token: refreshToken }),
    });
  // Rotate one old session before reset to cover a live token family as well.
  const rotatedResponse = await refresh(first.refreshToken);
  expect(rotatedResponse.status).toBe(200);
  const rotated = await rotatedResponse.json();
  await auth.requestPasswordRecovery(email);
  const link = new URL(await confirmationLink(email));
  const service = new RecoveryService(db, auth);
  const prepared = await service.prepare(link.searchParams.get("token")!);
  await service.complete(
    prepared.accessToken,
    prepared.id,
    prepared.receipt,
    next,
  );
  for (const token of [
    first.refreshToken,
    rotated.refresh_token,
    second.refreshToken,
  ]) {
    expect((await refresh(token)).status).toBe(400);
  }
  expect((await refresh(other.refreshToken)).status).toBe(200);
  const fresh = await auth.signIn(email, next);
  expect((await refresh(fresh.refreshToken)).status).toBe(200);
}, 30_000);

test("expired provider email proof is denied without changing credentials and a new email recovers", async () => {
  const email = `expired-reset-${randomUUID()}@ourspace.test`;
  const password = randomUUID() + "!Aa9";
  const next = randomUUID() + "!Bb8";
  await auth.signUp(email, password);
  await fetch(await confirmationLink(email), { redirect: "manual" });
  const identity = await auth.identity(
    (await auth.signIn(email, password)).accessToken,
  );
  await auth.requestPasswordRecovery(email);
  const expiredLink = new URL(await confirmationLink(email));
  // Test fixture only: age this synthetic user's actual provider timestamp.
  // No system clock/config changes and no mocked provider responses.
  const fixture = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: "ourspace_auth",
    user: "ourspace_auth_owner",
    password: readFileSync(".local/auth-db-password", "utf8").trim(),
    max: 1,
  });
  try {
    const aged = await fixture.query(
      "UPDATE auth.users SET recovery_sent_at = now() - interval '2 days' WHERE id = $1 AND email = $2 RETURNING id",
      [identity.id, email],
    );
    expect(aged.rowCount).toBe(1);
  } finally {
    await fixture.end();
  }
  const service = new RecoveryService(db, auth);
  await expect(
    service.prepare(expiredLink.searchParams.get("token")!),
  ).rejects.toMatchObject({ kind: "denied" });
  await auth.signIn(email, password);
  await expect(auth.signIn(email, next)).rejects.toMatchObject({
    kind: "denied",
  });
  await auth.requestPasswordRecovery(email);
  const freshLink = new URL(await confirmationLink(email));
  expect(
    freshLink.searchParams.get("token") !==
      expiredLink.searchParams.get("token"),
  ).toBe(true);
  const prepared = await service.prepare(freshLink.searchParams.get("token")!);
  await service.complete(
    prepared.accessToken,
    prepared.id,
    prepared.receipt,
    next,
  );
  await auth.signIn(email, next);
  await expect(auth.signIn(email, password)).rejects.toMatchObject({
    kind: "denied",
  });
}, 30_000);

test("pairing service joins two real verified sessions only after both consent", async () => {
  const users = [];
  for (const label of ["A", "B", "C"]) {
    const email = `pair-${randomUUID()}@ourspace.test`;
    const password = randomUUID() + "!Aa9";
    await auth.signUp(email, password, `Synthetic partner ${label}`);
    await fetch(await confirmationLink(email), { redirect: "manual" });
    users.push(await sessions.login(email, password));
  }
  const [a, b, c] = users;
  const pairing = new PairingService(db);
  const proposal = pairing.proposal();
  const invitation = await pairing.create(a.token, proposal);
  const retry = await pairing.create(a.token, proposal);
  expect(invitation.id === retry.id && invitation.token === retry.token).toBe(
    true,
  );
  expect((await pairing.list(a.token)).length).toBe(1);
  expect((await pairing.list(b.token)).length).toBe(0);
  await expect(pairing.inspect(b.token, invitation.id)).rejects.toMatchObject({
    kind: "denied",
  });
  const preview = await pairing.inspect(
    b.token,
    invitation.id,
    invitation.token,
  );
  expect(preview.creator_name).toBe("Synthetic partner A");
  expect(preview.recipient_id).toBeNull();
  expect(JSON.stringify(preview).includes(invitation.token)).toBe(false);
  await expect(
    pairing.decide(
      b.token,
      randomUUID(),
      invitation.id,
      "accept",
      false,
      invitation.token,
    ),
  ).rejects.toMatchObject({ kind: "invalid_input" });
  const acceptCommand = randomUUID();
  const accepted = await pairing.decide(
    b.token,
    acceptCommand,
    invitation.id,
    "accept",
    true,
    invitation.token,
  );
  expect(accepted.state).toBe("awaiting_confirmation");
  expect(
    (
      await pairing.decide(
        b.token,
        acceptCommand,
        invitation.id,
        "accept",
        true,
        invitation.token,
      )
    ).version,
  ).toBe(accepted.version);
  await expect(
    pairing.inspect(c.token, invitation.id, invitation.token),
  ).rejects.toMatchObject({ kind: "denied" });
  const pending = await pairing.inspect(a.token, invitation.id);
  expect(pending.recipient_name).toBe("Synthetic partner B");
  expect(pending.space_id).toBeNull();
  const confirmCommand = randomUUID();
  const paired = await pairing.confirm(
    a.token,
    confirmCommand,
    invitation.id,
    pending.recipient_id!,
    Number(pending.version),
    true,
  );
  expect(
    await pairing.confirm(
      a.token,
      confirmCommand,
      invitation.id,
      pending.recipient_id!,
      Number(pending.version),
      true,
    ),
  ).toEqual(paired);
  expect((await pairing.inspect(b.token, invitation.id)).space_id).toBe(
    paired.spaceId,
  );
  await expect(pairing.create(b.token)).rejects.toThrow();
  expect((await pairing.list(c.token)).length).toBe(0);
  await sessions.revoke(a.token, a.id);
  await expect(pairing.inspect(a.token, invitation.id)).rejects.toMatchObject({
    kind: "denied",
  });
}, 30_000);

test("disconnect guard and atomic command accept real password TOTP and recovery proofs", async () => {
  const owner = new Pool({
    host: "127.0.0.1",
    port: 55432,
    database: "ourspace",
    user: "ourspace_owner",
    password: readFileSync(".local/db-password", "utf8").trim(),
    max: 2,
  });
  const credentials = {
    email: `disconnect-${randomUUID()}@ourspace.test`,
    password: randomUUID() + "!Aa9",
  };
  try {
    await auth.signUp(credentials.email, credentials.password);
    expect(
      (
        await fetch(await confirmationLink(credentials.email), {
          redirect: "manual",
        })
      ).status,
    ).toBe(303);
    const app = await sessions.login(
      credentials.email,
      credentials.password,
      "Synthetic disconnect",
    );
    const identity = await sessions.actor(app.token);
    const check = async (session: string, proof: string) => {
      const result = await owner.query(
        "SELECT app_internal.disconnect_actor($1,$2) AS actor",
        [createHash("sha256").update(session).digest("hex"), proof],
      );
      return result.rows[0].actor;
    };
    const password = await auth.signIn(credentials.email, credentials.password);
    expect(await check(app.token, password.accessToken)).toBe(identity);
    const service = new MfaService(db, auth);
    const setup = await service.start(app.token, credentials, randomUUID());
    const verified = await service.verify(
      app.token,
      credentials,
      setup.enrollmentId,
      setup.version,
      localTotp(setup.secret),
    );
    const login = await auth.signIn(credentials.email, credentials.password);
    await expect(
      check(verified.session.token, login.accessToken),
    ).rejects.toMatchObject({ code: "42501" });
    const challenge = await auth.challengeTotp(
      login.accessToken,
      (await auth.identity(login.accessToken)).totpFactorIds[0],
    );
    const factor = (await auth.identity(login.accessToken)).totpFactorIds[0];
    const totp = await auth.verifyTotp(
      login.accessToken,
      factor,
      challenge,
      localTotp(setup.secret),
    );
    expect(await check(verified.session.token, totp.accessToken)).toBe(
      identity,
    );
    const codes = await auth.generateRecoveryCodes(totp.accessToken);
    const recoveryLogin = await auth.signIn(
      credentials.email,
      credentials.password,
    );
    const recovery = await auth.verifyRecoveryCode(
      recoveryLogin.accessToken,
      codes[0],
    );
    // Only method names are asserted; bearer proof and one-time codes never logged.
    const methods = JSON.parse(
      Buffer.from(recovery.accessToken.split(".")[1], "base64url").toString(),
    ).amr.map((entry: { method: string }) => entry.method);
    expect(methods).toContain("password");
    expect(methods).toContain("mfa/recovery_code");
    expect(await check(verified.session.token, recovery.accessToken)).toBe(
      identity,
    );
    const partnerCredentials = {
      email: `disconnect-partner-${randomUUID()}@ourspace.test`,
      password: randomUUID() + "!Aa9",
    };
    await auth.signUp(partnerCredentials.email, partnerCredentials.password);
    await fetch(await confirmationLink(partnerCredentials.email), {
      redirect: "manual",
    });
    const partner = await sessions.login(
      partnerCredentials.email,
      partnerCredentials.password,
      "Synthetic partner",
    );
    const pairing = new PairingService(db);
    const stale = await pairing.create(verified.session.token);
    const invitation = await pairing.create(verified.session.token);
    const accepted = await pairing.decide(
      partner.token,
      randomUUID(),
      invitation.id,
      "accept",
      true,
      invitation.token,
    );
    const partnerId = (await sessions.actor(partner.token))!;
    const space = await pairing.confirm(
      verified.session.token,
      randomUUID(),
      invitation.id,
      partnerId,
      Number(accepted.version),
      true,
    );
    const permissions = new PermissionService(db);
    const objectId = randomUUID(),
      kind = "probe_" + randomUUID().replaceAll("-", "");
    await owner.query(
      "INSERT INTO account_platform.resources(id,module,kind,owner_id) VALUES ($1,'M01',$2,$3)",
      [objectId, kind, identity],
    );
    const grantInput = {
      commandId: randomUUID(),
      resourceId: objectId,
      spaceId: space.spaceId,
      recipientId: partnerId,
      role: "viewer" as const,
      version: 1,
      confirmed: true,
    };
    await expect(
      permissions.grant(verified.session.token, grantInput),
    ).rejects.toMatchObject({ reason: "denied" });
    await owner.query(
      "INSERT INTO app_internal.resource_role_policies(module,kind,role) VALUES ('M01',$1,'viewer')",
      [kind],
    );
    try {
      await expect(
        permissions.grant(partner.token, grantInput),
      ).rejects.toMatchObject({ reason: "denied" });
      await expect(
        permissions.grant(verified.session.token, {
          ...grantInput,
          confirmed: false,
        }),
      ).rejects.toThrow();
      const issued = await permissions.grant(
        verified.session.token,
        grantInput,
      );
      expect(
        await permissions.grant(verified.session.token, grantInput),
      ).toEqual(issued);
      expect(await permissions.inspect(partner.token, objectId)).toMatchObject({
        role: "viewer",
        base_read_allowed: true,
      });
      const grants = await permissions.grants(verified.session.token, objectId);
      expect(grants).toHaveLength(1);
      expect(grants[0]).toMatchObject({
        grant_id: issued.grantId,
        resource_version: "2",
        grantee_id: partnerId,
      });
      expect(await permissions.grants(partner.token, objectId)).toEqual([]);
      const revokeInput = {
        commandId: randomUUID(),
        resourceId: objectId,
        grantId: issued.grantId,
        version: 2,
        confirmed: true,
      };
      await expect(
        permissions.revoke(partner.token, revokeInput),
      ).rejects.toMatchObject({ reason: "denied" });
      await expect(
        permissions.revoke(verified.session.token, {
          ...revokeInput,
          version: 1,
        }),
      ).rejects.toMatchObject({ reason: "conflict" });
      expect(
        await permissions.revoke(verified.session.token, revokeInput),
      ).toEqual(issued);
      expect(
        await permissions.revoke(verified.session.token, revokeInput),
      ).toEqual(issued);
      expect(await permissions.inspect(partner.token, objectId)).toBeNull();
      expect(
        await permissions.grants(verified.session.token, objectId),
      ).toEqual([]);
    } finally {
      await owner.query(
        "DELETE FROM app_internal.resource_role_policies WHERE module='M01' AND kind=$1",
        [kind],
      );
    }
    const spaces = new SpaceService(db, auth);
    const status = (token: string) => spaces.list(token);
    const activeSpaces = await status(verified.session.token);
    expect(activeSpaces).toHaveLength(1);
    expect(Object.keys(activeSpaces[0]).sort()).toEqual(
      [
        "can_finalize",
        "id",
        "state",
        "version",
        "created_at",
        "partner_id",
        "partner_name",
        "disconnected_at",
        "processing_until",
      ].sort(),
    );
    expect(activeSpaces[0]).toMatchObject({
      can_finalize: false,
      id: space.spaceId,
      state: "active",
      partner_id: partnerId,
      disconnected_at: null,
      processing_until: null,
    });
    expect((await status(partner.token))[0].partner_id).toBe(identity);
    await expect(
      status(randomBytes(32).toString("base64url")),
    ).rejects.toMatchObject({ kind: "denied" });
    // Partner need not remain online or consent to disconnect.
    await sessions.revoke(partner.token, partner.id);
    const command = randomUUID();
    const params = [
      createHash("sha256").update(verified.session.token).digest("hex"),
      recovery.accessToken,
      command,
      space.spaceId,
      1,
      true,
    ];
    const statement =
      "SELECT app_internal.disconnect_space($1,$2,$3,$4,$5,$6) AS id";
    await expect(
      db.query(statement, [...params.slice(0, 5), false]),
    ).rejects.toMatchObject({ reason: "invalid_input" });
    await expect(
      db.query(statement, [...params.slice(0, 4), 2, true]),
    ).rejects.toMatchObject({ reason: "conflict" });
    const otherProof = await auth.signIn(
      partnerCredentials.email,
      partnerCredentials.password,
    );
    await expect(
      db.query(statement, [
        params[0],
        otherProof.accessToken,
        ...params.slice(2),
      ]),
    ).rejects.toMatchObject({ reason: "denied" });
    await expect(
      db.query(statement, [
        params[0],
        params[1],
        command,
        randomUUID(),
        1,
        true,
      ]),
    ).rejects.toMatchObject({ reason: "denied" });
    await expect(
      db.query(statement, [
        createHash("sha256").update(partner.token).digest("hex"),
        otherProof.accessToken,
        ...params.slice(2),
      ]),
    ).rejects.toMatchObject({ reason: "denied" });
    for (const table of [
      "account_platform.couple_spaces",
      "account_platform.space_disconnects",
      "account_platform.pairing_invitations",
      "app_internal.audit_events",
    ]) {
      await expect(db.query(`SELECT * FROM ${table}`)).rejects.toMatchObject({
        reason: "denied",
      });
    }
    await expect(
      db.query(
        "SELECT app_internal.disconnect_actor($1,$2)",
        params.slice(0, 2),
      ),
    ).rejects.toMatchObject({ reason: "denied" });
    await expect(
      spaces.disconnect(
        verified.session.token,
        credentials,
        command,
        space.spaceId,
        1,
        false,
      ),
    ).rejects.toMatchObject({ kind: "invalid_input" });
    await expect(
      spaces.disconnect(
        verified.session.token,
        partnerCredentials,
        command,
        space.spaceId,
        1,
        true,
      ),
    ).rejects.toMatchObject({ kind: "denied" });
    await expect(
      spaces.disconnect(
        verified.session.token,
        credentials,
        command,
        space.spaceId,
        1,
        true,
      ),
    ).rejects.toMatchObject({ kind: "mfa_required" });
    const transaction = await owner.connect();
    try {
      await transaction.query("BEGIN");
      await transaction.query(statement, params);
      await transaction.query("ROLLBACK");
    } finally {
      transaction.release();
    }
    expect(
      (
        await owner.query("SELECT state FROM account_platform.couple_spaces WHERE id=$1", [
          space.spaceId,
        ])
      ).rows[0].state,
    ).toBe("active");
    expect(
      (
        await owner.query(
          "SELECT count(*)::int AS n FROM account_platform.space_disconnects WHERE space_id=$1",
          [space.spaceId],
        )
      ).rows[0].n,
    ).toBe(0);
    const writer = await owner.connect();
    const gate = "SELECT app_internal.lock_active_space_write($1,$2) AS actor";
    await expect(
      owner.query(gate, [params[0], randomUUID()]),
    ).rejects.toMatchObject({ code: "42501" });
    await expect(
      db.query(gate, [params[0], space.spaceId]),
    ).rejects.toMatchObject({ reason: "denied" });
    let pending: ReturnType<typeof db.query> | undefined;
    try {
      await writer.query("BEGIN");
      expect(
        (await writer.query(gate, [params[0], space.spaceId])).rows[0].actor,
      ).toBe(identity);
      const pid = (await writer.query("SELECT pg_backend_pid() AS pid")).rows[0]
        .pid;
      pending = db.query(statement, params);
      // Observe actual PostgreSQL lock blocking, not an assumed timing delay.
      await expect
        .poll(
          async () =>
            (
              await owner.query(
                "SELECT count(*)::int AS n FROM pg_stat_activity WHERE $1::int=ANY(pg_blocking_pids(pid))",
                [pid],
              )
            ).rows[0].n,
        )
        .toBeGreaterThan(0);
      await writer.query("COMMIT");
      expect((await pending).rows[0].id).toBe(space.spaceId);
    } finally {
      await writer.query("ROLLBACK");
      writer.release();
      if (pending) await pending.catch(() => undefined);
    }
    await expect(
      owner.query(gate, [params[0], space.spaceId]),
    ).rejects.toMatchObject({ code: "42501" });
    expect(
      await spaces.disconnect(
        verified.session.token,
        credentials,
        command,
        space.spaceId,
        1,
        true,
        { method: "totp", code: localTotp(setup.secret) },
      ),
    ).toEqual({ spaceId: space.spaceId });
    expect(
      await spaces.disconnect(
        verified.session.token,
        credentials,
        command,
        space.spaceId,
        1,
        true,
        { method: "recovery", code: codes[1] },
      ),
    ).toEqual({ spaceId: space.spaceId });
    const concurrent = await Promise.all([
      db.query(statement, params),
      db.query(statement, params),
    ]);
    expect(concurrent.map((result) => result.rows[0].id)).toEqual([
      space.spaceId,
      space.spaceId,
    ]);
    await expect(
      db.query(statement, [
        params[0],
        params[1],
        randomUUID(),
        space.spaceId,
        1,
        true,
      ]),
    ).rejects.toMatchObject({ reason: "conflict" });
    expect(
      (
        await owner.query("SELECT state FROM account_platform.couple_spaces WHERE id=$1", [
          space.spaceId,
        ])
      ).rows[0].state,
    ).toBe("frozen");
    expect(
      (
        await owner.query(
          "SELECT state FROM account_platform.pairing_invitations WHERE id=$1",
          [stale.id],
        )
      ).rows[0].state,
    ).toBe("revoked");
    expect(
      (
        await owner.query(
          "SELECT count(*)::int AS n FROM app_internal.audit_events WHERE command_id=$1",
          [command],
        )
      ).rows[0].n,
    ).toBe(1);
    expect(
      (
        await owner.query(
          "SELECT count(*)::int AS n FROM app_internal.outbox WHERE command_id=$1",
          [command],
        )
      ).rows[0].n,
    ).toBe(1);
    const frozenSpaces = await status(verified.session.token);
    expect(frozenSpaces[0].state).toBe("frozen");
    expect(
      frozenSpaces[0].processing_until!.getTime() -
        frozenSpaces[0].disconnected_at!.getTime(),
    ).toBe(30 * 86400 * 1000);
    await expect(status(partner.token)).rejects.toMatchObject({
      kind: "denied",
    });
    const partnerAgain = await sessions.login(
      partnerCredentials.email,
      partnerCredentials.password,
    );
    expect((await status(partnerAgain.token))[0]).toMatchObject({
      id: space.spaceId,
      state: "frozen",
      partner_id: identity,
    });
    await expect(
      db.query(statement, [
        params[0],
        params[1],
        command,
        space.spaceId,
        2,
        true,
      ]),
    ).rejects.toMatchObject({ reason: "invalid_input" });
    await sessions.revoke(verified.session.token, verified.session.id);
    await expect(db.query(statement, params)).rejects.toMatchObject({
      reason: "denied",
    });
    await expect(status(verified.session.token)).rejects.toMatchObject({
      kind: "denied",
    });
    await expect(
      check(verified.session.token, recovery.accessToken),
    ).rejects.toMatchObject({ code: "42501" });
  } finally {
    await owner.end();
  }
}, 30_000);
