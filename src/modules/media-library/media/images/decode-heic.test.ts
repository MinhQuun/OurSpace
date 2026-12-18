import { afterEach, expect, test, vi } from "vitest";

const workerState = vi.hoisted(() => ({
  workers: [] as Array<{ terminate: ReturnType<typeof vi.fn> }>,
}));

vi.mock("server-only", () => ({}));
vi.mock("node:worker_threads", () => ({
  Worker: class {
    listeners = new Map<string, Array<(...args: unknown[]) => void>>();
    terminate = vi.fn(async () => 1);

    constructor() {
      workerState.workers.push(this);
    }

    once(event: string, listener: (...args: unknown[]) => void) {
      this.listeners.set(event, [
        ...(this.listeners.get(event) ?? []),
        listener,
      ]);
      return this;
    }

    removeAllListeners() {
      this.listeners.clear();
      return this;
    }
  },
}));

import { decodeHeicToPng } from "./decode-heic.server";
import { InvalidMediaError, validateImage } from "./validate-image";

afterEach(() => {
  vi.useRealTimers();
  workerState.workers.length = 0;
});

test("terminates a stalled HEIC decoder at its configured deadline", async () => {
  vi.useFakeTimers();
  const decoding = decodeHeicToPng(Buffer.alloc(16), {
    maxBytes: 100,
    maxPixels: 100,
    timeoutSeconds: 1,
  });
  const rejection = expect(decoding).rejects.toThrow("HEIC decode timed out");
  await vi.advanceTimersByTimeAsync(1_000);

  await rejection;
  expect(workerState.workers).toHaveLength(1);
  expect(workerState.workers[0].terminate).toHaveBeenCalledOnce();
});

test("maps a timed-out HEIC worker to InvalidMediaError", async () => {
  vi.useFakeTimers();
  const heic = Buffer.alloc(16);
  heic.writeUInt32BE(16, 0);
  heic.write("ftyp", 4, "ascii");
  heic.write("heic", 8, "ascii");
  const decoding = validateImage(heic, "image/heic", {
    maxBytes: 100,
    maxPixels: 100,
    timeoutSeconds: 1,
  });
  const rejection = expect(decoding).rejects.toThrow(InvalidMediaError);

  await vi.advanceTimersByTimeAsync(1_000);
  await rejection;
  expect(workerState.workers[0].terminate).toHaveBeenCalledOnce();
});
