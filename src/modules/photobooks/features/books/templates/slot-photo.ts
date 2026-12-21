import { ElementEditLeaseClient } from "../editor/element-edit-lease";

export type SlotHistoryEntry = {
  kind: "slot-photo";
  elementId: string;
  commandId: string;
};

export type SlotPhotoRequest = {
  elementId: string;
  commandId: string;
  expectedVersion: number;
} & (
  | { direction: "replace"; mediaId: string; variantId: string }
  | { direction: "undo" | "redo"; reverseCommandId: string }
);

export async function submitSlotPhoto(
  bookId: string,
  pageId: string,
  request: SlotPhotoRequest,
): Promise<"saved" | "denied" | "conflict" | "busy" | "unconfirmed"> {
  const lease = new ElementEditLeaseClient(bookId, pageId, request.elementId);
  let heartbeat: number | undefined;
  try {
    const result = await lease.acquire();
    if (result.kind !== "acquired" || !lease.heldToken) {
      return result.kind === "busy" ? "busy" : "denied";
    }
    heartbeat = window.setInterval(() => {
      void lease.renew().catch(() => false);
    }, 5_000);
    const response = await fetch(
      `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/template/photo`,
      {
        method: "PATCH",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          commandId: request.commandId,
          expectedVersion: request.expectedVersion,
          elementId: request.elementId,
          ...(request.direction === "replace"
            ? { mediaId: request.mediaId, variantId: request.variantId }
            : { reverseCommandId: request.reverseCommandId }),
          confirmed: true,
          leaseToken: lease.heldToken,
        }),
      },
    );
    if (response.status === 409) return "conflict";
    if ([400, 401, 403, 404].includes(response.status)) return "denied";
    if (!response.ok) return "unconfirmed";
    const receipt = await response.json();
    return receipt.pageId === pageId && receipt.commandId === request.commandId
      ? "saved"
      : "unconfirmed";
  } catch {
    return "unconfirmed";
  } finally {
    window.clearInterval(heartbeat);
    await lease.release().catch(() => false);
  }
}
