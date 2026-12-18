import { describe, expect, it, vi } from "vitest";
import { finalizeMediaExport } from "./export-finalization";

describe("finalizeMediaExport", () => {
  it("reconciles a committed completion whose response was lost without deleting its artifact", async () => {
    let completed = false;
    const complete = vi.fn(async () => {
      if (completed) return true;
      completed = true;
      throw new Error("response lost after commit");
    });
    const fail = vi.fn(async () => !completed);
    const remove = vi.fn(async () => undefined);

    await expect(finalizeMediaExport({ complete, fail, remove })).resolves.toBe(
      "completed",
    );
    expect(complete).toHaveBeenCalledTimes(2);
    expect(fail).not.toHaveBeenCalled();
    expect(remove).not.toHaveBeenCalled();
  });

  it("retains an artifact when completion and failure fencing are both ambiguous", async () => {
    const complete = vi.fn(async () => {
      throw new Error("database unavailable");
    });
    const fail = vi.fn(async () => {
      throw new Error("database unavailable");
    });
    const remove = vi.fn(async () => undefined);

    await expect(finalizeMediaExport({ complete, fail, remove })).resolves.toBe(
      "unknown",
    );
    expect(remove).not.toHaveBeenCalled();
  });

  it("cleans up only after the database confirms the job was fenced as failed", async () => {
    const complete = vi.fn(async () => false);
    const fail = vi.fn(async () => true);
    const remove = vi.fn(async () => undefined);

    await expect(finalizeMediaExport({ complete, fail, remove })).resolves.toBe(
      "failed",
    );
    expect(remove).toHaveBeenCalledOnce();
  });

  it("queues a stale upload for fenced orphan cleanup when a newer worker owns the lease", async () => {
    const complete = vi.fn(async () => false);
    const fail = vi.fn(async () => false);
    const removeCancelledOrphan = vi.fn(async () => false);
    const queueOrphanCleanup = vi.fn(async () => true);
    const remove = vi.fn(async () => undefined);

    await expect(
      finalizeMediaExport({
        complete,
        fail,
        removeCancelledOrphan,
        queueOrphanCleanup,
        remove,
      }),
    ).resolves.toBe("unknown");
    expect(queueOrphanCleanup).toHaveBeenCalledOnce();
    expect(remove).not.toHaveBeenCalled();
  });
});
