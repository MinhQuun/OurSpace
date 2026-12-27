export type MoneyExport = {
  schema: string;
  scope: string;
  exportedAt: string;
  items: Record<string, unknown>[];
};

function cell(value: unknown) {
  const raw =
    typeof value === "object" && value !== null
      ? JSON.stringify(value)
      : String(value ?? "");
  const guarded =
    /^[\s\u0000-\u001f]*[=+@\-＝＋＠－]/u.test(raw) &&
    !/^-\d+(?:\.\d+)?$/.test(raw)
      ? "'" + raw
      : raw;
  return '"' + guarded.replaceAll('"', '""') + '"';
}

// The object projection is allowlisted in PostgreSQL. Keep nested audit and
// allocation fields as JSON cells so a parent is never counted twice.
export function moneyCsv(data: MoneyExport) {
  const fields = new Set([
    "kind",
    "id",
    "title",
    "currency",
    "amount",
    "netAmount",
    "status",
  ]);
  for (const item of data.items)
    for (const name of Object.keys(item)) fields.add(name);
  const rows: unknown[][] = [["schema", "scope", "exportedAt", ...fields]];
  for (const item of data.items)
    rows.push([
      data.schema,
      data.scope,
      data.exportedAt,
      ...Array.from(fields, (key) => item[key]),
    ]);
  return (
    "\uFEFF" + rows.map((row) => row.map(cell).join(",")).join("\r\n") + "\r\n"
  );
}
