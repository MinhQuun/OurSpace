export type ExportFinalizationResult = "completed" | "failed" | "unknown";

/** Reconcile an ambiguous commit before cleanup; retain bytes unless failure is fenced. */
export async function finalizeMediaExport(input: {
  complete: () => Promise<boolean>;
  fail: () => Promise<boolean>;
  removeCancelledOrphan?: () => Promise<boolean>;
  queueOrphanCleanup?: () => Promise<boolean>;
  remove: () => Promise<void>;
}): Promise<ExportFinalizationResult> {
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      if (await input.complete()) return "completed";
    } catch {
      // The completion may have committed even if its response was lost.
    }
  }

  try {
    if (!(await input.fail())) {
      try {
        if (await input.removeCancelledOrphan?.()) {
          await input.remove().catch(() => undefined);
          return "failed";
        }
      } catch {
        // Keep the object when the database cannot confirm it is unreferenced.
      }
      try {
        if (await input.queueOrphanCleanup?.()) return "unknown";
      } catch {
        // Keep the object when the database cannot queue fenced cleanup.
      }
      return "unknown";
    }
  } catch {
    return "unknown";
  }

  await input.remove().catch(() => undefined);
  return "failed";
}
