import * as Y from "yjs";

export const PAGE_EDIT_ORIGIN = Symbol("photobook-page-edit");

export function createPageUndoManager(title: Y.Text, text: Y.Text) {
  return new Y.UndoManager([title, text], {
    captureTimeout: 600,
    trackedOrigins: new Set([PAGE_EDIT_ORIGIN]),
  });
}
