import { getPhotobookTemplate } from "./catalog";

export type TemplateSlot = {
  id: string;
  kind: "photo" | "text";
  label: string;
  locked: boolean;
  hidden: boolean;
  filled: boolean;
};

function record(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

// The server records IDs at template creation. Array positions, geometry and
// appearance can all change in Advanced mode, and copies have unrelated IDs.
export function getTemplateSlots(
  templateId: unknown,
  slotIds: unknown,
  elements: unknown[],
): TemplateSlot[] {
  if (typeof templateId !== "string" || !Array.isArray(slotIds)) return [];
  const template = getPhotobookTemplate(templateId);
  if (!template || slotIds.length !== template.elements.length) return [];
  const visibleIds = slotIds.filter((id) => id !== null);
  if (new Set(visibleIds).size !== visibleIds.length) return [];

  let photo = 0;
  let text = 0;
  return template.elements.flatMap((source, index): TemplateSlot[] => {
    const id: unknown = slotIds[index];
    const kind = source.type === "text" ? "text" : "photo";
    const label = kind === "text" ? `Chữ ${++text}` : `Ảnh ${++photo}`;
    if (typeof id !== "string" || !id) return [];

    const matches = elements.filter((item) => record(item) && item.id === id);
    const item = matches[0];
    if (matches.length !== 1 || !record(item) || item.role !== "canvas")
      return [];
    if (kind === "text") {
      if (item.type !== "text" || typeof item.text !== "string") return [];
    } else if (item.type === "image") {
      if (typeof item.mediaId !== "string") return [];
    } else if (item.type !== "shape" || item.shape !== "rectangle") {
      return [];
    }
    return [
      {
        id,
        kind,
        label,
        locked: item.locked === true,
        hidden: item.hidden === true,
        filled: item.type === "image",
      },
    ];
  });
}
