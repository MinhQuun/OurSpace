type TrashReference = {
  source_module: string;
  source_type: string;
  is_expired: boolean;
  is_purgeable: boolean;
};

// The list exposes expired rows for these domains only. M02 originals
// require a separate dependency review and never have a manual purge action.
export function canRequestPurge(item: TrashReference): boolean {
  if (item.is_expired !== true || item.is_purgeable !== true) return false;
  return (
    (item.source_module === "M01" && item.source_type === "photobook") ||
    (item.source_module === "M02" && item.source_type === "album") ||
    (item.source_module === "M04" && item.source_type === "trip")
  );
}
