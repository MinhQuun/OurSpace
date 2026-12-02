import "server-only";
import { createHash } from "node:crypto";

export class StorageUnavailableError extends Error {
  constructor() {
    super("Storage operation unavailable");
  }
}

export class StorageObjectUnavailableError extends Error {
  constructor() {
    super("Storage object is unavailable or failed integrity verification");
    this.name = "StorageObjectUnavailableError";
  }
}

export type BinaryLocation = {
  bucket: string;
  object_key: string;
  byte_size: number;
  sha256: string;
};

/** Transport only. Callers must authorize the source object on every request.
 * Location/integrity metadata and credential supplier are trusted server inputs.
 * No backend URL, credentials, headers or error body leave this adapter.
 */
export class PrivateStorage {
  private readonly base: string;
  constructor(
    base: string,
    private readonly credential: () => Promise<string>,
    private readonly maxBytes: number,
  ) {
    try {
      const url = new URL(base);
      if (
        url.username ||
        url.password ||
        url.search ||
        url.hash ||
        !["", "/", "/storage/v1", "/storage/v1/"].includes(url.pathname) ||
        !(
          url.protocol === "https:" ||
          (url.protocol === "http:" &&
            ["127.0.0.1", "localhost", "[::1]"].includes(url.hostname))
        ) ||
        !Number.isSafeInteger(maxBytes) ||
        maxBytes < 1
      )
        throw new Error();
      this.base = url.href.replace(/\/$/, "");
    } catch {
      throw new StorageUnavailableError();
    }
  }

  /** Immutable server-side upload. Location must come from an owned upload
   * reservation, never a client-supplied storage path. Media validation belongs
   * to the caller; this transport verifies exact bytes, not file semantics.
   */
  async write(
    location: BinaryLocation,
    bytes: Uint8Array,
    signal?: AbortSignal,
  ): Promise<void> {
    try {
      location = { ...location };
      this.validate(location);
      if (bytes.byteLength !== location.byte_size) throw new Error();
      // Snapshot before awaiting credentials: callers cannot mutate the payload
      // between hashing and sending it.
      const payload = Buffer.from(bytes);
      if (
        createHash("sha256").update(payload).digest("hex") !== location.sha256
      )
        throw new Error();
      const abort = signal
        ? AbortSignal.any([signal, AbortSignal.timeout(30_000)])
        : AbortSignal.timeout(30_000);
      const credential = await this.credential();
      if (!credential || /[\r\n]/.test(credential)) throw new Error();
      const response = await fetch(
        `${this.base}/object/${location.bucket}/${location.object_key}`,
        {
          method: "POST",
          headers: {
            Authorization: `Bearer ${credential}`,
            "Content-Type": "application/octet-stream",
            "x-upsert": "false",
          },
          body: payload,
          cache: "no-store",
          redirect: "error",
          signal: abort,
        },
      );
      await response.body?.cancel();
      // Storage versions use 400 or 409 for an already-existing key. Neither
      // is success until an authenticated read verifies length and digest.
      if (![200, 201, 400, 409].includes(response.status)) throw new Error();
      await this.read(location, abort);
    } catch {
      throw new StorageUnavailableError();
    }
  }

  private validate(location: BinaryLocation): void {
    if (
      !/^[a-z][a-z0-9-]{0,62}$/.test(location.bucket) ||
      !/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(
        location.object_key,
      ) ||
      !Number.isSafeInteger(location.byte_size) ||
      location.byte_size < 0 ||
      location.byte_size > this.maxBytes ||
      !/^[a-f0-9]{64}$/.test(location.sha256)
    )
      throw new StorageUnavailableError();
  }

  async read(location: BinaryLocation, signal?: AbortSignal): Promise<Buffer> {
    let reader: ReadableStreamDefaultReader<Uint8Array> | undefined;
    try {
      this.validate(location);
      const abort = signal
        ? AbortSignal.any([signal, AbortSignal.timeout(30_000)])
        : AbortSignal.timeout(30_000);
      const credential = await this.credential();
      if (!credential || /[\r\n]/.test(credential)) throw new Error();
      const response = await fetch(
        `${this.base}/object/${location.bucket}/${location.object_key}`,
        {
          headers: { Authorization: `Bearer ${credential}` },
          cache: "no-store",
          redirect: "error",
          signal: abort,
        },
      );
      if (response.status === 404) throw new StorageObjectUnavailableError();
      if (response.status === 400) {
        let missing = false;
        try {
          const body: unknown = await response.json();
          missing =
            !!body &&
            typeof body === "object" &&
            (("statusCode" in body && body.statusCode === "404") ||
              ("code" in body && body.code === "NoSuchKey"));
        } catch {
          throw new Error();
        }
        if (missing) throw new StorageObjectUnavailableError();
        throw new Error();
      }
      reader = response.body?.getReader();
      if (response.status !== 200 || !reader) throw new Error();
      const length = response.headers.get("content-length");
      if (
        length !== null &&
        (!/^\d+$/.test(length) || Number(length) !== location.byte_size)
      )
        throw new StorageObjectUnavailableError();
      const chunks: Uint8Array[] = [];
      let received = 0;
      const hash = createHash("sha256");
      for (;;) {
        const { done, value } = await reader.read();
        if (done) break;
        received += value.byteLength;
        if (received > location.byte_size)
          throw new StorageObjectUnavailableError();
        if (received > this.maxBytes) throw new Error();
        hash.update(value);
        chunks.push(value);
      }
      if (
        received !== location.byte_size ||
        hash.digest("hex") !== location.sha256
      )
        throw new StorageObjectUnavailableError();
      return Buffer.concat(chunks, received);
    } catch (error) {
      if (error instanceof StorageObjectUnavailableError) throw error;
      throw new StorageUnavailableError();
    } finally {
      await reader?.cancel().catch(() => undefined);
    }
  }

  /** Remove only a server-resolved private object after its DB finalization fails. */
  async remove(location: BinaryLocation, signal?: AbortSignal): Promise<void> {
    try {
      this.validate(location);
      const abort = signal
        ? AbortSignal.any([signal, AbortSignal.timeout(30_000)])
        : AbortSignal.timeout(30_000);
      const credential = await this.credential();
      if (!credential || /[\r\n]/.test(credential)) throw new Error();
      const response = await fetch(
        `${this.base}/object/${location.bucket}/${location.object_key}`,
        {
          method: "DELETE",
          headers: { Authorization: `Bearer ${credential}` },
          cache: "no-store",
          redirect: "error",
          signal: abort,
        },
      );
      await response.body?.cancel();
      if (response.status !== 200 && response.status !== 204) throw new Error();
    } catch {
      throw new StorageUnavailableError();
    }
  }
}
