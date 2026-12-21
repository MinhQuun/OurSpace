export type LayerEntry = ({ kind: "create" } | { kind: "delete" }) & {
  elementId: string;
  createdVersion?: number;
  payload?: unknown;
  index?: number;
  deleteCommandId?: string;
};

export type LayerRequest = {
  entry: LayerEntry;
  direction: "delete" | "undo" | "redo";
  expectedVersion: number;
  commandId: string;
};

export function shouldRestore(
  entry: LayerEntry,
  direction: LayerRequest["direction"],
) {
  return entry.kind === "create" ? direction === "redo" : direction === "undo";
}

function indexOfLayer(elements: unknown[], id: string) {
  return elements.findIndex(
    (value) =>
      !!value && typeof value === "object" && "id" in value && value.id === id,
  );
}

// Capture only the precise post-create revision. A later projection may
// already contain a collaborator's work and must never become the baseline.
export function captureCreatedLayer(
  entry: LayerEntry,
  elements: unknown[],
  version: number,
) {
  if (
    entry.kind !== "create" ||
    entry.payload !== undefined ||
    version !== entry.createdVersion
  )
    return;
  const index = indexOfLayer(elements, entry.elementId);
  if (index < 0) return;
  entry.index = index;
  entry.payload = elements[index];
}

export function matchesLayerHistory(
  entry: LayerEntry,
  direction: "undo" | "redo",
  elements: unknown[],
  version: number,
) {
  const index = indexOfLayer(elements, entry.elementId);
  if (shouldRestore(entry, direction)) {
    return !!entry.deleteCommandId && index < 0;
  }
  captureCreatedLayer(entry, elements, version);
  return (
    index >= 0 &&
    entry.index === index &&
    JSON.stringify(elements[index]) === JSON.stringify(entry.payload)
  );
}
