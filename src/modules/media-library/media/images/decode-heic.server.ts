import "server-only";
import { Worker } from "node:worker_threads";
import type { ImageLimits } from "./validate-image";

let decodeQueue: Promise<void> = Promise.resolve();

/** Serialize HEVC work through the shared WebAssembly instance to bound peak
 * decoder memory when an upload batch contains several large images. */
async function acquireDecoder() {
  const previous = decodeQueue;
  let release!: () => void;
  decodeQueue = new Promise<void>((resolve) => {
    release = resolve;
  });
  await previous;
  return release;
}

const workerSource = `
const { parentPort, workerData } = require("node:worker_threads");
const { createRequire } = require("node:module");
const appRequire = createRequire(process.cwd() + "/package.json");

(async () => {
  let api;
  let decoder;
  let images = [];
  try {
    const heifModule = await import("libheif-js/wasm-bundle.js");
    const sharp = appRequire("sharp");
    api = heifModule.default;
    decoder = new api.HeifDecoder();
    images = decoder.decode(Buffer.from(workerData.input));
    const image = images.find((candidate) => candidate.is_primary()) ?? images[0];
    if (!image) throw new Error("HEIC contains no primary image");
    const width = image.get_width();
    const height = image.get_height();
    const pixels = width * height;
    if (!Number.isSafeInteger(width) || !Number.isSafeInteger(height) ||
        width < 1 || height < 1 || !Number.isSafeInteger(pixels) ||
        pixels > workerData.maxPixels) {
      throw new Error("HEIC dimensions exceed configured limits");
    }
    const target = { data: new Uint8ClampedArray(pixels * 4), width, height };
    const displayed = await new Promise((resolve, reject) => {
      image.display(target, (result) => result
        ? resolve(result)
        : reject(new Error("HEIC pixel decode failed")));
    });
    if (displayed.data.byteLength !== pixels * 4) {
      throw new Error("HEIC decoder returned incomplete pixel data");
    }
    const png = await sharp(Buffer.from(displayed.data), {
      raw: { width, height, channels: 4 },
      failOn: "warning",
      limitInputPixels: workerData.maxPixels,
      animated: false,
    }).png({ compressionLevel: 6 }).toBuffer();
    const bytes = Uint8Array.from(png);
    parentPort.postMessage({ ok: true, bytes, width, height }, [bytes.buffer]);
  } catch (error) {
    parentPort.postMessage({
      ok: false,
      message: error instanceof Error ? error.message : "HEIC decode failed",
    });
  } finally {
    for (const image of images) image.free();
    if (api && decoder?.decoder) {
      api._heif_context_free(decoder.decoder);
      decoder.decoder = null;
    }
  }
})().catch((error) => {
  parentPort.postMessage({
    ok: false,
    message: error instanceof Error ? error.message : "HEIC decode failed",
  });
});
`;

type WorkerResult =
  | { ok: true; bytes: Uint8Array; width: number; height: number }
  | { ok: false; message: string };

function runHeicWorker(
  input: Uint8Array,
  limits: ImageLimits,
  timeoutMilliseconds: number,
) {
  return new Promise<{ bytes: Buffer; width: number; height: number }>(
    (resolve, reject) => {
      const worker = new Worker(workerSource, {
        eval: true,
        workerData: { input: Buffer.from(input), maxPixels: limits.maxPixels },
      });
      let settled = false;
      const finish = (error?: Error, result?: WorkerResult) => {
        if (settled) return;
        settled = true;
        clearTimeout(timeout);
        worker.removeAllListeners();
        if (error) {
          void worker.terminate();
          reject(error);
        } else if (result?.ok) {
          resolve({
            bytes: Buffer.from(result.bytes),
            width: result.width,
            height: result.height,
          });
        } else {
          void worker.terminate();
          reject(new Error(result?.message ?? "HEIC decode failed"));
        }
      };
      const timeout = setTimeout(() => {
        settled = true;
        worker.removeAllListeners();
        void worker.terminate();
        reject(new Error("HEIC decode timed out"));
      }, timeoutMilliseconds);
      worker.once("message", (result: WorkerResult) =>
        finish(undefined, result),
      );
      worker.once("error", (error) => finish(error));
      worker.once("exit", (code) => {
        if (!settled)
          finish(
            new Error(
              `HEIC decoder worker exited without a result (code ${code})`,
            ),
          );
      });
    },
  );
}

export async function decodeHeicToPng(input: Uint8Array, limits: ImageLimits) {
  if (
    input.byteLength < 16 ||
    input.byteLength > limits.maxBytes ||
    ![limits.maxBytes, limits.maxPixels, limits.timeoutSeconds].every(
      (value) => Number.isSafeInteger(value) && value > 0,
    )
  )
    throw new Error("Invalid HEIC input");

  const deadline = Date.now() + limits.timeoutSeconds * 1000;
  let cancelled = false;
  let release: (() => void) | undefined;
  let deadlineTimer: ReturnType<typeof setTimeout>;
  const work = acquireDecoder().then(async (unlock) => {
    release = unlock;
    try {
      if (cancelled || Date.now() >= deadline)
        throw new Error("HEIC decode timed out");
      return await runHeicWorker(
        input,
        limits,
        Math.max(1, deadline - Date.now()),
      );
    } finally {
      unlock();
      release = undefined;
    }
  });
  const timeout = new Promise<never>((_, reject) => {
    const delay = Math.max(1, deadline - Date.now());
    deadlineTimer = setTimeout(() => {
      cancelled = true;
      reject(new Error("HEIC decode timed out"));
    }, delay);
  });

  try {
    return await Promise.race([work, timeout]);
  } finally {
    clearTimeout(deadlineTimer!);
    if (release && cancelled) release();
  }
}
