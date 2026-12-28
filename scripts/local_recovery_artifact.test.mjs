import assert from "node:assert/strict";
import { randomBytes, randomUUID } from "node:crypto";
import test from "node:test";
import { artifactEntry, openRecoveryArtifact, sealRecoveryArtifact, validateRecoveryBindings } from "./local_recovery_artifact.mjs";

function fixture() {
  return {
    format: 1,
    scope: "synthetic-m01-system-recovery",
    sourceDatabase: "ourspace_recovery_source_0123456789abcdef",
    sourceCommit: "a".repeat(40),
    migrations: [{ name: "0001.sql", checksum: "b".repeat(64) }],
    database: artifactEntry(Buffer.from("PGDMP synthetic fixture")),
    assets: [{ bucket: "media", objectKey: randomUUID(), ...artifactEntry(Buffer.from("private image bytes")) }],
  };
}

test("M08 and M01 recovery scopes cannot be interchanged", () => {
  const payload = fixture();
  const key = randomBytes(32);
  payload.scope = "synthetic-m08-system-recovery";
  assert.throws(() => sealRecoveryArtifact(payload, key));
  payload.sourceDatabase = "ourspace_m08_recovery_source_0123456789abcdef";
  assert.deepEqual(openRecoveryArtifact(sealRecoveryArtifact(payload, key), key), payload);
  payload.scope = "synthetic-m01-system-recovery";
  assert.throws(() => sealRecoveryArtifact(payload, key));
});

test("protected artifact restores exact dump, asset bytes and manifest", () => {
  const payload = fixture();
  const key = randomBytes(32);
  const artifact = sealRecoveryArtifact(payload, key);
  assert.equal(artifact.includes(Buffer.from("private image bytes")), false);
  assert.deepEqual(openRecoveryArtifact(artifact, key), payload);
  assert.notDeepEqual(sealRecoveryArtifact(payload, key), artifact);
});

test("wrong key, changed header, tag, ciphertext and truncation fail closed", () => {
  const key = randomBytes(32);
  const artifact = sealRecoveryArtifact(fixture(), key);
  assert.throws(() => openRecoveryArtifact(artifact, randomBytes(32)));
  for (const offset of [0, 20, 35, artifact.length - 1]) {
    const corrupt = Buffer.from(artifact);
    corrupt[offset] ^= 1;
    assert.throws(() => openRecoveryArtifact(corrupt, key));
  }
  assert.throws(() => openRecoveryArtifact(artifact.subarray(0, -1), key));
});

test("missing or corrupted asset bytes cannot become an accepted backup", () => {
  for (const edit of [
    value => { value.assets[0].data = ""; },
    value => { value.assets[0].sha256 = "0".repeat(64); },
    value => { value.database.byteSize++; },
    value => { value.assets.push(value.assets[0]); },
    value => { value.assets[0].objectKey = "../secret"; },
    value => { value.sourceDatabase = "ourspace"; },
  ]) {
    const payload = fixture();
    edit(payload);
    assert.throws(() => sealRecoveryArtifact(payload, randomBytes(32)));
  }
});

test("restored registry requires every original and variant with exact size and hash", () => {
  const payload = fixture();
  payload.assets.push({ bucket: "media", objectKey: randomUUID(), ...artifactEntry(Buffer.from("variant bytes")) });
  const bindings = payload.assets.map(asset => ({ bucket: asset.bucket, object_key: asset.objectKey, byte_size: String(asset.byteSize), sha256: asset.sha256 }));
  validateRecoveryBindings(payload, bindings);
  for (const missingIndex of [0, 1]) {
    const incomplete = { ...payload, assets: payload.assets.filter((_, index) => index !== missingIndex) };
    assert.throws(() => validateRecoveryBindings(incomplete, bindings), /incomplete/);
  }
  const replaced = { ...payload, assets: [{ ...payload.assets[0], sha256: "c".repeat(64) }, payload.assets[1]] };
  assert.throws(() => validateRecoveryBindings(replaced, bindings), /do not match/);
});
