/** Protected artifact format for the isolated synthetic recovery drill.
 * This is not a production backup retention or key-management policy.
 */
import { createCipheriv, createDecipheriv, createHash, randomBytes } from "node:crypto";

const magic = Buffer.from("OURSPACE-RECOVERY-1\n");
const maxArtifactBytes = 64 * 1024 * 1024;
const uuid = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

export function sha256(bytes) {
  return createHash("sha256").update(bytes).digest("hex");
}

export function artifactEntry(bytes) {
  return { byteSize: bytes.length, sha256: sha256(bytes), data: bytes.toString("base64") };
}

function verifiedBytes(entry) {
  if (!entry || !Number.isSafeInteger(entry.byteSize) || entry.byteSize < 1 ||
      entry.byteSize > maxArtifactBytes || !/^[a-f0-9]{64}$/.test(entry.sha256) ||
      typeof entry.data !== "string" || entry.data.length > maxArtifactBytes * 2) {
    throw new Error("Invalid recovery artifact entry");
  }
  const bytes = Buffer.from(entry.data, "base64");
  if (bytes.toString("base64") !== entry.data || bytes.length !== entry.byteSize ||
      sha256(bytes) !== entry.sha256) throw new Error("Recovery artifact integrity mismatch");
  return bytes;
}

function validate(payload) {
  const correctScope = (payload?.scope === "synthetic-m01-system-recovery" &&
      /^ourspace_recovery_source_[a-f0-9]{16}$/.test(payload.sourceDatabase)) ||
    (payload?.scope === "synthetic-m08-system-recovery" &&
      /^ourspace_m08_recovery_source_[a-f0-9]{16}$/.test(payload.sourceDatabase)) ||
    (payload?.scope === "synthetic-m09-system-recovery" &&
      /^ourspace_m09_recovery_source_[a-f0-9]{16}$/.test(payload.sourceDatabase)) ||
    (payload?.scope === "synthetic-m10-system-recovery" &&
      /^ourspace_m10_recovery_source_[a-f0-9]{16}$/.test(payload.sourceDatabase));
  if (payload?.format !== 1 || !correctScope ||
      !/^[a-f0-9]{40}$/.test(payload.sourceCommit) ||
      !Array.isArray(payload.assets) || payload.assets.length > 1000 ||
      !Array.isArray(payload.migrations) || payload.migrations.length === 0) {
    throw new Error("Invalid recovery manifest");
  }
  const dump = verifiedBytes(payload.database);
  if (dump.subarray(0, 5).toString() !== "PGDMP") throw new Error("Expected PostgreSQL custom dump");
  const locations = new Set();
  for (const asset of payload.assets) {
    if (!/^[a-z][a-z0-9-]{0,62}$/.test(asset.bucket) || !uuid.test(asset.objectKey)) {
      throw new Error("Invalid recovery asset location");
    }
    const location = `${asset.bucket}/${asset.objectKey}`;
    if (locations.has(location)) throw new Error("Duplicate recovery asset location");
    locations.add(location);
    verifiedBytes(asset);
  }
  return payload;
}

export function validateRecoveryBindings(payload, bindings) {
  if (payload.assets.length !== bindings.length) throw new Error("Recovery asset manifest is incomplete");
  const actual = payload.assets.map(asset => `${asset.bucket}/${asset.objectKey}:${asset.byteSize}:${asset.sha256}`).sort();
  const expected = bindings.map(binding => `${binding.bucket}/${binding.object_key}:${binding.byte_size}:${binding.sha256}`).sort();
  if (JSON.stringify(actual) !== JSON.stringify(expected)) throw new Error("Recovery assets do not match database bindings");
}

export function sealRecoveryArtifact(payload, key) {
  validate(payload);
  if (!Buffer.isBuffer(key) || key.length !== 32) throw new Error("Invalid recovery key");
  const plaintext = Buffer.from(JSON.stringify(payload));
  if (plaintext.length > maxArtifactBytes) throw new Error("Synthetic recovery artifact exceeds limit");
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", key, iv);
  cipher.setAAD(magic);
  const ciphertext = Buffer.concat([cipher.update(plaintext), cipher.final()]);
  return Buffer.concat([magic, iv, cipher.getAuthTag(), ciphertext]);
}

export function openRecoveryArtifact(artifact, key) {
  if (!Buffer.isBuffer(artifact) || artifact.length < magic.length + 29 ||
      artifact.length > maxArtifactBytes + magic.length + 28 ||
      !artifact.subarray(0, magic.length).equals(magic) ||
      !Buffer.isBuffer(key) || key.length !== 32) throw new Error("Invalid recovery envelope");
  const decipher = createDecipheriv("aes-256-gcm", key, artifact.subarray(magic.length, magic.length + 12));
  decipher.setAAD(magic);
  decipher.setAuthTag(artifact.subarray(magic.length + 12, magic.length + 28));
  const plaintext = Buffer.concat([decipher.update(artifact.subarray(magic.length + 28)), decipher.final()]);
  return validate(JSON.parse(plaintext.toString("utf8")));
}
