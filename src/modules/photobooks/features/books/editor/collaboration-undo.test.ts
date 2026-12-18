import { describe, expect, it } from "vitest";
import * as Y from "yjs";

import { createPageUndoManager, PAGE_EDIT_ORIGIN } from "./collaboration-undo";

function sharedPage() {
  const snapshot = new Y.Doc();
  snapshot.getText("page-text").insert(0, "Shared text");
  const owner = new Y.Doc();
  const editor = new Y.Doc();
  const ownerProvider = {};
  const editorProvider = {};
  Y.applyUpdate(owner, Y.encodeStateAsUpdate(snapshot), ownerProvider);
  Y.applyUpdate(editor, Y.encodeStateAsUpdate(snapshot), editorProvider);
  return { owner, editor, ownerProvider, editorProvider };
}

describe("Photobook per-session Undo/Redo", () => {
  it("undoes and redoes only the local edit while preserving a collaborator's independent insertion", () => {
    const { owner, editor, ownerProvider, editorProvider } = sharedPage();
    const ownerText = owner.getText("page-text");
    const editorText = editor.getText("page-text");
    const ownerHistory = createPageUndoManager(
      owner.getText("page-title"),
      ownerText,
    );
    const editorHistory = createPageUndoManager(
      editor.getText("page-title"),
      editorText,
    );

    owner.transact(
      () => ownerText.insert(ownerText.length, " A"),
      PAGE_EDIT_ORIGIN,
    );
    Y.applyUpdate(editor, Y.encodeStateAsUpdate(owner), editorProvider);
    editor.transact(
      () => editorText.insert(editorText.length, " B"),
      PAGE_EDIT_ORIGIN,
    );
    Y.applyUpdate(owner, Y.encodeStateAsUpdate(editor), ownerProvider);

    expect(ownerText.toString()).toBe("Shared text A B");
    expect(editorText.toString()).toBe("Shared text A B");
    expect(ownerHistory.canUndo()).toBe(true);

    expect(ownerHistory.undo()).not.toBeNull();
    const undoUpdate = Y.encodeStateAsUpdate(owner);
    Y.applyUpdate(editor, undoUpdate, editorProvider);
    expect(ownerText.toString()).toBe("Shared text B");
    expect(editorText.toString()).toBe("Shared text B");
    expect(editorHistory.canUndo()).toBe(true);

    expect(ownerHistory.redo()).not.toBeNull();
    Y.applyUpdate(editor, Y.encodeStateAsUpdate(owner), editorProvider);
    expect(ownerText.toString()).toBe("Shared text A B");
    expect(editorText.toString()).toBe("Shared text A B");

    ownerHistory.destroy();
    editorHistory.destroy();
    owner.destroy();
    editor.destroy();
  });

  it("declines an undo after a collaborator already replaced the target character", () => {
    const { owner, editor, ownerProvider, editorProvider } = sharedPage();
    const ownerText = owner.getText("page-text");
    const editorText = editor.getText("page-text");
    const ownerHistory = createPageUndoManager(
      owner.getText("page-title"),
      ownerText,
    );

    owner.transact(
      () => ownerText.insert(ownerText.length, " A"),
      PAGE_EDIT_ORIGIN,
    );
    Y.applyUpdate(editor, Y.encodeStateAsUpdate(owner), editorProvider);
    editor.transact(() => {
      editorText.delete(editorText.length - 2, 2);
      editorText.insert(editorText.length, " replacement");
    }, PAGE_EDIT_ORIGIN);
    Y.applyUpdate(owner, Y.encodeStateAsUpdate(editor), ownerProvider);

    const beforeUndo = ownerText.toString();
    expect(ownerHistory.undo()).toBeNull();
    expect(ownerText.toString()).toBe(beforeUndo);
    expect(ownerText.toString()).toBe("Shared text replacement");

    ownerHistory.destroy();
    owner.destroy();
    editor.destroy();
  });
});
