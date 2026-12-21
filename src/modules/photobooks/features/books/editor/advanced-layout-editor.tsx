"use client";

import Image from "next/image";
import SimpleSlots from "../templates/simple-slots";
import { getTemplateSlots } from "../templates/template-slots";
import {
  submitSlotPhoto,
  type SlotPhotoRequest,
  type SlotHistoryEntry,
} from "../templates/slot-photo";
import PhotobookPageMedia from "../page-media/page-media";
import {
  appearancePatch,
  sameBackground,
  type AppearanceEntry,
  type ShapeStyle,
} from "./appearance-history";
import {
  captureCreatedLayer,
  matchesLayerHistory,
  shouldRestore,
  type LayerEntry,
  type LayerRequest,
} from "./layer-history";
import { useCanvasText } from "./use-canvas-text";
import CanvasCopyControls, {
  type CanvasClipboard,
} from "./canvas-copy-controls";
import {
  photobookImageFrameStyle,
  parsePhotobookImageStyle,
  type PhotobookImageStyle,
} from "../image-style/image-style";
import { useEffect, useImperativeHandle, useRef, useState } from "react";
import { ElementEditLeaseClient } from "./element-edit-lease";
import styles from "./advanced-layout-editor.module.css";
import {
  matchesCanvasHistoryTarget,
  type CanvasHistoryEntry,
  type CanvasLayout,
  type CanvasSnapshot,
} from "./canvas-history";
import {
  DEFAULT_PHOTOBOOK_TYPOGRAPHY,
  PHOTOBOOK_FONT_FAMILIES,
  photobookImageCropStyle,
  type PhotobookImageCrop,
  type PhotobookTypography,
} from "../typography";

type Layout = CanvasLayout;
type PhotobookShape = "rectangle" | "ellipse";
type EditorHistoryEntry =
  | SlotHistoryEntry
  | CanvasHistoryEntry
  | AppearanceEntry
  | LayerEntry;
import {
  getPhotobookCanvasElements as getElements,
  photobookBackgroundStyle,
  type LayoutElement,
  type PhotobookBackground,
} from "../page-layout";
const STICKERS = [
  { emoji: "❤️", label: "Trái tim" },
  { emoji: "✨", label: "Lấp lánh" },
  { emoji: "🌸", label: "Hoa" },
  { emoji: "🌙", label: "Trăng" },
  { emoji: "☀️", label: "Mặt trời" },
  { emoji: "🎈", label: "Bóng bay" },
  { emoji: "🌿", label: "Nhành lá" },
  { emoji: "⭐", label: "Ngôi sao" },
] as const;

type StickerCommand = {
  commandId: string;
  expectedVersion: number;
  elementId: string;
  emoji: string;
  confirmed: true;
  replace?: boolean;
};
type TextElementCommand = {
  commandId: string;
  expectedVersion: number;
  elementId: string;
  text: string;
  confirmed: true;
};
type TypographyCommand = {
  commandId: string;
  expectedVersion: number;
  fontFamily: PhotobookTypography["fontFamily"];
  fontSize: number;
  color: string;
  textAlign: PhotobookTypography["textAlign"];
  confirmed: true;
};
type PendingTypographyEdit = {
  elementId: string;
  command: TypographyCommand;
  baseline: PhotobookTypography;
  sent: boolean;
};
type ShapeCommand = {
  commandId: string;
  expectedVersion: number;
  elementId: string;
  shape: PhotobookShape;
  fillColor: string;
  borderColor: string;
  borderWidth: number;
  opacity: number;
  confirmed: true;
};
type PendingShapeCommand = ShapeCommand;
type ShapeStyleCommand = {
  commandId: string;
  expectedVersion: number;
  fillColor: string;
  borderColor: string;
  borderWidth: number;
  opacity: number;
  confirmed: true;
};
type PendingImageStyle = {
  elementId: string;
  command: PhotobookImageStyle & {
    commandId: string;
    expectedVersion: number;
    confirmed: true;
  };
  baseline: PhotobookImageStyle;
  before: CanvasSnapshot;
  sent: boolean;
  history?: { entry: CanvasHistoryEntry; direction: "undo" | "redo" };
};

type PendingShapeStyle = {
  elementId: string;
  command: ShapeStyleCommand;
  baseline: ShapeStyle;
  sent: boolean;
};
type BackgroundCommand = {
  commandId: string;
  expectedVersion: number;
  background: PhotobookBackground | null;
  confirmed: true;
};
type Command = {
  commandId: string;
  expectedVersion: number;
  elementId: string;
  layout: Layout;
  confirmed: true;
};
type TransformCommand = {
  commandId: string;
  expectedVersion: number;
  elementId: string;
  rotation: number;
  layerAction:
    | "none"
    | "front"
    | "back"
    | "forward"
    | "backward"
    | `set:${number}`;
  confirmed: true;
};
type ElementStateCommand = {
  commandId: string;
  expectedVersion: number;
  elementId: string;
  hidden: boolean;
  locked: boolean;
  confirmed: true;
};
type PointerDrag = {
  pointerId: number;
  elementId: string;
  mode: "move" | "resize";
  x: number;
  y: number;
  rect: DOMRect;
  layout: Layout;
  moved: boolean;
  lease: ElementEditLeaseClient;
  ready: boolean;
  acquiring: boolean;
  captureTarget: HTMLElement;
  renewTimer: number | null;
  lastX: number;
  lastY: number;
  finished: boolean;
};

function isElement(value: unknown): value is Record<string, unknown> {
  return !!value && typeof value === "object" && !Array.isArray(value);
}

function validLayout(layout: Layout) {
  return (
    Number.isFinite(layout.x) &&
    Number.isFinite(layout.y) &&
    Number.isFinite(layout.width) &&
    Number.isFinite(layout.height) &&
    layout.x >= -1 &&
    layout.x <= 2 &&
    layout.y >= -1 &&
    layout.y <= 2 &&
    layout.width >= 0.02 &&
    layout.width <= 2 &&
    layout.height >= 0.02 &&
    layout.height <= 2
  );
}

function readCurrentPageVersion(version: unknown): number | null {
  if (
    typeof version === "number" &&
    Number.isSafeInteger(version) &&
    version > 0
  )
    return version;
  if (typeof version === "string" && /^[1-9]\d*$/.test(version)) {
    const parsed = Number(version);
    return Number.isSafeInteger(parsed) ? parsed : null;
  }
  return null;
}

async function readCurrentLayoutTarget(
  bookId: string,
  pageId: string,
  elementId: string,
) {
  try {
    const response = await fetch(
      `/api/photobooks/${encodeURIComponent(bookId)}`,
      {
        cache: "no-store",
        credentials: "same-origin",
      },
    );
    if (!response.ok) return null;
    const result = (await response.json()) as {
      book?: {
        pages?: Array<{
          id?: unknown;
          version?: unknown;
          content?: { elements?: unknown };
        }>;
      };
    };
    const page = result.book?.pages?.find(
      (candidate) => candidate.id === pageId,
    );
    const version = readCurrentPageVersion(page?.version);
    if (!page || version === null || !Array.isArray(page.content?.elements))
      return null;
    const element = getElements(page.content.elements).find(
      (candidate) => candidate.id === elementId,
    );
    return { version, element, elements: getElements(page.content.elements) };
  } catch {
    return null;
  }
}
function snapshotElement(element: LayoutElement): CanvasSnapshot {
  return {
    layout: element.layout ?? element.fallback,
    rotation: element.rotation,
    layerOrder: element.layerOrder,
    hidden: element.hidden,
    locked: element.locked,
    crop: element.crop,
    imageStyle:
      element.type === "image" ? parsePhotobookImageStyle(element) : undefined,
  };
}

function orderAfterAction(
  elements: LayoutElement[],
  elementId: string,
  action: TransformCommand["layerAction"],
) {
  const oldOrder =
    elements.find((element) => element.id === elementId)?.layerOrder ?? 0;
  const maximum = Math.max(0, elements.length - 1);
  if (action.startsWith("set:"))
    return Math.max(0, Math.min(maximum, Number(action.slice(4))));
  if (action === "front") return maximum;
  if (action === "back") return 0;
  if (action === "forward") return Math.min(maximum, oldOrder + 1);
  if (action === "backward") return Math.max(0, oldOrder - 1);
  return oldOrder;
}

export type CanvasMediaHistory = {
  pageId: string;
  added: (elementId: string, createdVersion: number) => void;
  remove: (elementId: string) => Promise<void>;
};

export default function PhotobookAdvancedLayoutEditor({
  mediaHistory,
  simple,
  onModeChange,
  templateId,
  templateSlotIds,
  provider,
  bodyTextElementId,
  bookId,
  pageId,
  pageVersion,
  background,
  orientation,
  elements,
  onSaved,
  onDirtyChange,
  onSelectionChange,
  clipboard,
  onClipboardChange,
}: {
  bookId: string;
  pageId: string;
  mediaHistory: React.Ref<CanvasMediaHistory>;
  simple: boolean;
  onModeChange: (simple: boolean) => void;
  templateId?: string;
  templateSlotIds?: (string | null)[];
  provider: import("@hocuspocus/provider").HocuspocusProvider | null;
  pageVersion: number;
  background: unknown;
  bodyTextElementId: string | null;
  orientation: "portrait" | "landscape";
  elements: unknown[];
  onSaved: () => Promise<void>;
  onDirtyChange: (dirty: boolean) => void;
  onSelectionChange: (elementId: string | null) => void;
  clipboard: CanvasClipboard | null;
  onClipboardChange: (value: CanvasClipboard | null) => void;
}) {
  const canvasRef = useRef<HTMLDivElement>(null);
  const mobileToolsToggleRef = useRef<HTMLButtonElement>(null);
  const [mobileToolsOpen, setMobileToolsOpen] = useState(false);
  const [copyBusy, setCopyBusy] = useState(false);
  const [copyHistoryPending, setCopyHistoryPending] = useState(false);
  const pendingCopyHistory = useRef<{
    entry: CanvasHistoryEntry;
    direction: "undo" | "redo";
    command: {
      commandId: string;
      expectedVersion: number;
      copyCommandId: string;
      expectedHistoryVersion: number;
      isPresent: boolean;
      confirmed: true;
    };
  } | null>(null);
  const navigationPointers = useRef(
    new Map<number, { x: number; y: number }>(),
  );
  const panGesture = useRef<{
    pointerId: number;
    x: number;
    y: number;
    panX: number;
    panY: number;
  } | null>(null);
  const pinchGesture = useRef<{ distance: number; zoom: number } | null>(null);
  const [viewportZoom, setViewportZoom] = useState(1);
  const [viewportPan, setViewportPan] = useState({ x: 0, y: 0 });
  const pointerDrag = useRef<PointerDrag | null>(null);
  const activeDragLeases = useRef(new Set<ElementEditLeaseClient>());
  const latestLayouts = useRef<Record<string, Layout>>({});
  const pendingRequest = useRef<Command | null>(null);
  const pendingTransformRequest = useRef<TransformCommand | null>(null);
  const [savedTransforms, setSavedTransforms] = useState<
    Record<string, { rotation: number; layerOrder: number }>
  >({});
  const [savedLayouts, setSavedLayouts] = useState<Record<string, Layout>>({});
  const pendingStateRequest = useRef<ElementStateCommand | null>(null);
  const pendingStickerRequest = useRef<StickerCommand | null>(null);
  const pendingTextElementRequest = useRef<TextElementCommand | null>(null);

  const pendingTypographyRequest = useRef<PendingTypographyEdit | null>(null);
  const pendingImageCropRequest = useRef<{
    elementId: string;
    before: CanvasSnapshot;
    command: {
      commandId: string;
      expectedVersion: number;
      crop: PhotobookImageCrop | null;
      confirmed: true;
    };
  } | null>(null);
  const pendingShapeRequest = useRef<PendingShapeCommand | null>(null);
  const pendingShapeStyleRequest = useRef<PendingShapeStyle | null>(null);
  const pendingImageStyleRequest = useRef<PendingImageStyle | null>(null);
  const pendingLayer = useRef<LayerRequest | null>(null);
  const [layerPending, setLayerPending] = useState(false);
  const [layerBusy, setLayerBusy] = useState(false);
  const originalBackground = useRef<PhotobookBackground | null>(null);
  const originalSticker = useRef<string | undefined>(undefined);
  const [appearancePending, setAppearancePending] = useState(false);
  const [appearanceBusy, setAppearanceBusy] = useState(false);
  const pendingAppearance = useRef<{
    entry: AppearanceEntry;
    direction: "undo" | "redo";
    patch: NonNullable<ReturnType<typeof appearancePatch>>;
    command: { commandId: string; expectedVersion: number; confirmed: boolean };
  } | null>(null);
  const pendingBackgroundRequest = useRef<BackgroundCommand | null>(null);
  const pendingLayoutHistory = useRef<CanvasHistoryEntry | null>(null);
  const pendingTransformHistory = useRef<CanvasHistoryEntry | null>(null);
  const pendingStateHistory = useRef<CanvasHistoryEntry | null>(null);
  const undoHistory = useRef<EditorHistoryEntry[]>([]);
  const redoHistory = useRef<EditorHistoryEntry[]>([]);
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [slotSaving, setSlotSaving] = useState(false);
  const [pendingSlot, setPendingSlot] = useState<SlotPhotoRequest | null>(null);
  const advancedOnly = simple ? { display: "none" } : undefined;
  const slots = getTemplateSlots(templateId, templateSlotIds, elements);
  const selectedSlot = slots.find(
    (slot) => slot.id === selectedId && !slot.locked && !slot.hidden,
  );
  const [layouts, setLayouts] = useState<Record<string, Layout>>({});
  const [rotations, setRotations] = useState<Record<string, number>>({});
  const [pending, setPending] = useState(false);
  const [saving, setSaving] = useState(false);
  const [transformPending, setTransformPending] = useState(false);
  const [transformSaving, setTransformSaving] = useState(false);
  const [statePending, setStatePending] = useState(false);
  const [stateSaving, setStateSaving] = useState(false);
  const [stickerSaving, setStickerSaving] = useState(false);
  const [stickerPending, setStickerPending] = useState(false);
  const [textElementSaving, setTextElementSaving] = useState(false);
  const [textElementPending, setTextElementPending] = useState(false);
  const [typographySaving, setTypographySaving] = useState(false);
  const [typographyPending, setTypographyPending] = useState(false);
  const [savedImageStyles, setSavedImageStyles] = useState<
    Record<string, { version: number; style: PhotobookImageStyle }>
  >({});
  const [imageStyleSaving, setImageStyleSaving] = useState(false);
  const [imageStylePending, setImageStylePending] = useState(false);
  const [imageStyleDrafts, setImageStyleDrafts] = useState<
    Record<string, PhotobookImageStyle>
  >({});
  const [imageCropSaving, setImageCropSaving] = useState(false);
  const [imageCropPending, setImageCropPending] = useState(false);
  const [imageCropDrafts, setImageCropDrafts] = useState<
    Record<string, PhotobookImageCrop>
  >({});
  const [typographyDrafts, setTypographyDrafts] = useState<
    Record<
      string,
      { baseline: PhotobookTypography; value: PhotobookTypography }
    >
  >({});
  const [shapeSaving, setShapeSaving] = useState(false);
  const [shapePending, setShapePending] = useState(false);
  const [shapeStyleSaving, setShapeStyleSaving] = useState(false);
  const [shapeStylePending, setShapeStylePending] = useState(false);
  const [shapeStyleDrafts, setShapeStyleDrafts] = useState<
    Record<string, ShapeStyle>
  >({});
  const [backgroundSaving, setBackgroundSaving] = useState(false);
  const [backgroundPending, setBackgroundPending] = useState(false);
  const [backgroundSelection, setBackgroundSelection] = useState<{
    version: number;
    background: PhotobookBackground | null;
  } | null>(null);
  const backgroundDraft =
    backgroundSelection?.version === pageVersion
      ? backgroundSelection.background
      : (background as PhotobookBackground | null);
  const backgroundDraftColor =
    backgroundDraft && "color" in backgroundDraft
      ? backgroundDraft.color
      : "#fffdf8";
  const [newShapeStyle, setNewShapeStyle] = useState<ShapeStyle>({
    fillColor: "#F4C7D9",
    borderColor: "#7C3F5C",
    borderWidth: 2,
    opacity: 1,
  });

  const [newText, setNewText] = useState("Văn bản mới");
  const [historyAvailability, setHistoryAvailability] = useState<{
    undo?: EditorHistoryEntry;
    redo?: EditorHistoryEntry;
  }>({});
  const allowsHistory = (entry?: EditorHistoryEntry) => {
    if (!entry || !simple) return !!entry;
    if (
      entry.kind !== "slot-photo" &&
      !(entry.kind === "appearance" && entry.change.kind === "typography")
    )
      return false;
    return slots.some(
      (slot) => slot.id === entry.elementId && !slot.hidden && !slot.locked,
    );
  };
  const [feedback, setFeedback] = useState("");
  const lastReportedDirty = useRef<boolean | null>(null);
  const canvasElements = getElements(elements);
  const visibleElements = canvasElements.filter((element) => !element.hidden);
  const selected = canvasElements.find(
    (element) => element.id === selectedId && (!simple || !!selectedSlot),
  );
  const selectedElementForPresence =
    selected && !selected.hidden ? selected.id : null;

  useEffect(() => {
    onSelectionChange(selectedElementForPresence);
    return () => onSelectionChange(null);
  }, [onSelectionChange, selectedElementForPresence]);
  const selectedLayout = selected
    ? (layouts[selected.id] ?? selected.layout ?? selected.fallback)
    : null;
  const selectedRotation = selected
    ? (rotations[selected.id] ??
      savedTransforms[selected.id]?.rotation ??
      selected.rotation)
    : null;
  const selectedImageCrop =
    selected?.type === "image"
      ? (imageCropDrafts[selected.id] ?? selected.crop)
      : null;
  const canonicalImageStyle = (element: LayoutElement) =>
    savedImageStyles[element.id]?.version === pageVersion
      ? savedImageStyles[element.id].style
      : parsePhotobookImageStyle(element);
  const selectedImageStyle =
    selected?.type === "image"
      ? (imageStyleDrafts[selected.id] ?? canonicalImageStyle(selected))
      : parsePhotobookImageStyle(null);
  const canvasTextId =
    selected?.type === "text" &&
    !selected.locked &&
    selected.id !== bodyTextElementId
      ? selected.id
      : null;
  const liveText = useCanvasText(provider, canvasTextId);
  const textEditSaving = !!liveText?.saving;
  const textEditPending = !!liveText?.failed.length;
  const selectedTypography =
    selected?.type === "text"
      ? (typographyDrafts[selected.id]?.value ??
        selected.typography ??
        DEFAULT_PHOTOBOOK_TYPOGRAPHY)
      : DEFAULT_PHOTOBOOK_TYPOGRAPHY;
  const editTypography = (patch: Partial<PhotobookTypography>) => {
    if (selected?.type !== "text") return;
    const { id, typography } = selected;
    const base = typography ?? DEFAULT_PHOTOBOOK_TYPOGRAPHY;
    setTypographyDrafts((current) => {
      const baseline = current[id]?.baseline ?? base;
      const value = { ...selectedTypography, ...patch };
      if (JSON.stringify(value) === JSON.stringify(base)) {
        const next = { ...current };
        delete next[id];
        return next;
      }
      return { ...current, [id]: { baseline, value } };
    });
  };
  const discardTypography = (id: string) => {
    setTypographyDrafts((current) => {
      const next = { ...current };
      delete next[id];
      return next;
    });
  };
  const selectedShapeStyle =
    selected?.type === "shape"
      ? (shapeStyleDrafts[selected.id] ?? {
          fillColor: selected.fillColor ?? "#F4C7D9",
          borderColor: selected.borderColor ?? "#7C3F5C",
          borderWidth: selected.borderWidth ?? 0,
          opacity: selected.opacity ?? 1,
        })
      : newShapeStyle;

  const activeElement = (id: string) =>
    canvasElements.find((element) => element.id === id);
  const hasUnsubmittedDrafts =
    Object.entries(layouts).some(([id, value]) => {
      const element = activeElement(id);
      return (
        !!element &&
        JSON.stringify(value) !==
          JSON.stringify(element.layout ?? element.fallback)
      );
    }) ||
    Object.entries(rotations).some(([id, value]) => {
      const element = activeElement(id);
      return !!element && value !== element.rotation;
    }) ||
    Object.entries(imageCropDrafts).some(([id, value]) => {
      const element = activeElement(id);
      return (
        !!element &&
        JSON.stringify(value) !==
          JSON.stringify(element.type === "image" ? element.crop : null)
      );
    }) ||
    Object.entries(typographyDrafts).some(([id, { value }]) => {
      const element = activeElement(id);
      return (
        !!element &&
        JSON.stringify(value) !==
          JSON.stringify(element.type === "text" ? element.typography : null)
      );
    }) ||
    Object.entries(imageStyleDrafts).some(([id, value]) => {
      const element = activeElement(id);
      return (
        !element ||
        JSON.stringify(value) !== JSON.stringify(canonicalImageStyle(element))
      );
    }) ||
    Object.entries(shapeStyleDrafts).some(([id, value]) => {
      const element = activeElement(id);
      return (
        !!element &&
        JSON.stringify(value) !==
          JSON.stringify(
            element.type === "shape"
              ? {
                  fillColor: element.fillColor ?? "#F4C7D9",
                  borderColor: element.borderColor ?? "#7C3F5C",
                  borderWidth: element.borderWidth ?? 0,
                  opacity: element.opacity ?? 1,
                }
              : null,
          )
      );
    }) ||
    (backgroundSelection?.version === pageVersion &&
      !sameBackground(background, backgroundSelection.background)) ||
    newText !== "Văn bản mới";
  const editorBusy =
    slotSaving ||
    pendingSlot !== null ||
    layerBusy ||
    layerPending ||
    appearancePending ||
    appearanceBusy ||
    copyBusy ||
    copyHistoryPending ||
    saving ||
    pending ||
    transformSaving ||
    transformPending ||
    stateSaving ||
    statePending ||
    stickerSaving ||
    stickerPending ||
    textElementSaving ||
    textElementPending ||
    textEditSaving ||
    textEditPending ||
    typographySaving ||
    typographyPending ||
    imageCropSaving ||
    imageCropPending ||
    shapeSaving ||
    shapePending ||
    shapeStyleSaving ||
    shapeStylePending ||
    imageStyleSaving ||
    imageStylePending ||
    backgroundSaving ||
    backgroundPending;
  const editorDirty = editorBusy || hasUnsubmittedDrafts;

  useEffect(() => {
    if (lastReportedDirty.current === editorDirty) return;
    lastReportedDirty.current = editorDirty;
    onDirtyChange(editorDirty);
  }, [editorDirty, onDirtyChange]);

  useEffect(() => {
    const leases = activeDragLeases.current;
    return () => {
      for (const lease of leases) void lease.release().catch(() => undefined);
      leases.clear();
    };
  }, []);

  const syncHistoryAvailability = () =>
    setHistoryAvailability({
      undo: undoHistory.current.at(-1),
      redo: redoHistory.current.at(-1),
    });
  useEffect(() => {
    const latest = undoHistory.current.at(-1);
    if (latest?.kind === "create")
      captureCreatedLayer(latest, elements, pageVersion);
  }, [elements, pageVersion]);

  const recordHistory = (entry: EditorHistoryEntry) => {
    undoHistory.current = [...undoHistory.current, entry].slice(-100);
    redoHistory.current = [];
    syncHistoryAvailability();
  };

  const submitLayerRequest = async (request: LayerRequest) => {
    const { entry, direction, commandId, expectedVersion } = request;
    const restore = shouldRestore(entry, direction);
    const unlink =
      !restore && isElement(entry.payload) && entry.payload.type === "image";
    const { elementId } = entry;
    setSaving(true);
    setLayerBusy(true);
    setFeedback("");
    const lease = new ElementEditLeaseClient(bookId, pageId, elementId);
    let timer: number | undefined;
    try {
      const acquired = await lease.acquire();
      if (acquired.kind !== "acquired" || !lease.heldToken) {
        setFeedback(
          acquired.kind === "busy"
            ? "Lớp đang được chỉnh sửa ở phiên khác. Thao tác chưa được xác nhận."
            : "Không thể lấy quyền sửa lớp. Hãy kiểm tra lại trước khi thử tiếp.",
        );
        return;
      }
      timer = window.setInterval(
        () => void lease.renew().catch(() => false),
        5_000,
      );
      pendingLayer.current = request;
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/${unlink ? "media" : "elements"}/${restore ? "restore" : encodeURIComponent(elementId)}`,
        {
          method: restore ? "POST" : "DELETE",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            commandId,
            expectedVersion,
            confirmed: true,
            ...(unlink ? {} : { leaseToken: lease.heldToken }),
            ...(restore
              ? { deleteCommandId: entry.deleteCommandId, elementId }
              : {}),
          }),
        },
      );
      if (!response.ok) {
        if (![400, 401, 403, 404, 409].includes(response.status))
          throw new Error("Unconfirmed layer change");
        pendingLayer.current = null;
        setLayerPending(false);
        setFeedback(
          response.status === 409
            ? "Trang vừa thay đổi. Đã giữ nguyên lớp; hãy tải lại rồi thử lại."
            : "Không thể sửa lớp với quyền hoặc nội dung hiện tại. Hãy kiểm tra lại trang.",
        );
        await onSaved().catch(() => undefined);
        return;
      }
      if (!restore) {
        const receipt = await response.json();
        if (
          unlink ? receipt.pageId !== pageId : receipt.commandId !== commandId
        )
          throw new Error("Invalid deletion receipt");
        entry.deleteCommandId = commandId;
        setSelectedId((current) => (current === elementId ? null : current));
      }
      pendingLayer.current = null;
      setLayerPending(false);
      if (direction === "delete") {
        recordHistory(entry);
      } else {
        const source = direction === "undo" ? undoHistory : redoHistory;
        const destination = direction === "undo" ? redoHistory : undoHistory;
        source.current = source.current.filter((item) => item !== entry);
        destination.current = [...destination.current, entry].slice(-100);
        syncHistoryAvailability();
      }
      setFeedback(
        restore
          ? "Đã khôi phục lớp Canvas."
          : direction === "delete"
            ? unlink
              ? "Đã gỡ ảnh. Ảnh gốc vẫn được giữ trong thư viện."
              : "Đã xóa lớp Canvas. Có thể hoàn tác trong phiên này."
            : direction === "undo"
              ? "Đã hoàn tác thêm lớp Canvas."
              : "Đã làm lại thao tác xóa.",
      );
      await onSaved().catch(() => undefined);
    } catch {
      if (pendingLayer.current) {
        setLayerPending(true);
        setFeedback(
          "Chưa xác nhận được kết quả. Hãy thử lại đúng lệnh thay đổi lớp.",
        );
      } else setFeedback("Không thể kết nối để xác nhận quyền sửa lớp.");
    } finally {
      window.clearInterval(timer);
      await lease.release().catch(() => false);
      setLayerBusy(false);
      setSaving(false);
    }
  };

  useImperativeHandle(mediaHistory, () => ({
    pageId,
    added(elementId: string, createdVersion: number) {
      const entry: LayerEntry = { kind: "create", elementId, createdVersion };
      captureCreatedLayer(entry, elements, pageVersion);
      recordHistory(entry);
    },
    async remove(elementId: string) {
      const index = elements.findIndex(
        (item) => isElement(item) && item.id === elementId,
      );
      const payload = elements[index];
      if (
        editorDirty ||
        pointerDrag.current ||
        !isElement(payload) ||
        payload.type !== "image" ||
        payload.locked === true
      ) {
        setFeedback(
          "Hãy mở khóa ảnh và lưu hoặc bỏ bản nháp trước khi gỡ ảnh.",
        );
        return;
      }
      await submitLayerRequest({
        entry: { kind: "delete", elementId, index, payload },
        direction: "delete",
        expectedVersion: pageVersion,
        commandId: crypto.randomUUID(),
      });
    },
  }));

  const deleteCanvasElement = async (element: LayoutElement) => {
    if (imageStyleSaving || imageStylePending) return;
    if (saving || element.locked || element.type === "image") return;
    const rawElement = elements.find(
      (value) => isElement(value) && value.id === element.id,
    );
    if (
      !isElement(rawElement) ||
      (element.type === "text" && rawElement.role !== "canvas") ||
      (element.type === "shape" && rawElement.role !== "canvas") ||
      (element.type === "sticker" &&
        rawElement.role !== undefined &&
        rawElement.role !== "canvas")
    ) {
      setFeedback("Chỉ có thể xóa lớp Canvas hợp lệ.");
      return;
    }
    if (editorBusy || hasUnsubmittedDrafts || pointerDrag.current) {
      setFeedback("Hãy lưu hoặc bỏ bản nháp trước khi xóa lớp.");
      return;
    }
    await submitLayerRequest({
      entry: {
        kind: "delete",
        elementId: element.id,
        payload: rawElement,
        index: elements.indexOf(rawElement),
      },
      direction: "delete",
      expectedVersion: pageVersion,
      commandId: crypto.randomUUID(),
    });
  };

  const submitLayout = async (
    element: LayoutElement,
    layout: Layout,
    retry = false,
    expectedVersion = pageVersion,
    trackHistory = true,
    heldLease: ElementEditLeaseClient | null = null,
  ): Promise<boolean> => {
    if (imageStyleSaving || imageStylePending) return false;
    if (
      saving ||
      (!retry && pending) ||
      transformSaving ||
      transformPending ||
      textEditSaving ||
      textEditPending
    )
      return false;
    const command = retry
      ? pendingRequest.current
      : {
          commandId: crypto.randomUUID(),
          expectedVersion,
          elementId: element.id,
          layout,
          confirmed: true as const,
        };
    if (!command) return false;
    if (!retry) pendingRequest.current = command;
    if (!retry && trackHistory) {
      const before = snapshotElement(element);
      pendingLayoutHistory.current = {
        elementId: element.id,
        kind: "layout",
        before,
        after: { ...before, layout },
      };
    }
    setSaving(true);
    setFeedback("");
    let ownedLease: ElementEditLeaseClient | null = null;
    let renewalTimer: number | null = null;
    try {
      let requestCommand = command;
      if (!retry && trackHistory) {
        const current = await readCurrentLayoutTarget(
          bookId,
          pageId,
          element.id,
        );
        if (!current) {
          pendingRequest.current = null;
          pendingLayoutHistory.current = null;
          setFeedback(
            "Không thể kiểm tra phiên bản trang mới nhất trước khi lưu.",
          );
          return false;
        }
        const originalLayout =
          savedLayouts[element.id] ?? element.layout ?? element.fallback;
        const latestLayout =
          current.element?.layout ?? current.element?.fallback;
        if (
          !current.element ||
          current.element.locked ||
          !latestLayout ||
          latestLayout.x !== originalLayout.x ||
          latestLayout.y !== originalLayout.y ||
          latestLayout.width !== originalLayout.width ||
          latestLayout.height !== originalLayout.height
        ) {
          pendingRequest.current = null;
          pendingLayoutHistory.current = null;
          setFeedback(
            "Lớp đã thay đổi ở nơi khác. Bản chỉnh sửa của bạn được giữ; hãy tải lại và kiểm tra trước khi lưu.",
          );
          return false;
        }
        requestCommand = { ...command, expectedVersion: current.version };
        pendingRequest.current = requestCommand;
      }
      const lease =
        heldLease ??
        new ElementEditLeaseClient(bookId, pageId, command.elementId);
      if (!heldLease) {
        ownedLease = lease;
        const acquired = await lease.acquire();
        if (acquired.kind !== "acquired") {
          if (!retry) {
            pendingRequest.current = null;
            pendingLayoutHistory.current = null;
          }
          setFeedback(
            acquired.kind === "busy"
              ? "Lớp này đang được chỉnh sửa ở phiên khác. Bản nháp bố cục được giữ."
              : "Không thể lấy quyền sửa bố cục. Bản nháp được giữ để thử lại.",
          );
          return false;
        }
        renewalTimer = window.setInterval(() => {
          void lease.renew().catch(() => undefined);
        }, 5_000);
      }
      const leaseToken = lease.heldToken;
      if (!leaseToken) {
        setFeedback(
          "Quyền sửa bố cục đã hết hiệu lực. Bản nháp được giữ để thử lại.",
        );
        return false;
      }
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(command.elementId)}/layout`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ ...requestCommand, leaseToken }),
        },
      );
      if (!response.ok) {
        if (response.status === 409) {
          pendingRequest.current = null;
          pendingLayoutHistory.current = null;
          setPending(false);
          setFeedback(
            "Trang đã được thay đổi ở nơi khác. Tải lại trước khi lưu bố cục này.",
          );
        } else if (response.status === 403 || response.status === 404) {
          pendingRequest.current = null;
          pendingLayoutHistory.current = null;
          setPending(false);
          setFeedback(
            "Quyền sửa trang đã thay đổi. Tải lại trạng thái trang trước khi tiếp tục.",
          );
        } else if (response.status === 400) {
          pendingRequest.current = null;
          pendingLayoutHistory.current = null;
          setPending(false);
          setFeedback(
            "Bố cục không hợp lệ. Hãy chỉnh lại vị trí hoặc kích thước.",
          );
        } else {
          setPending(true);
          setFeedback(
            "Chưa xác nhận được lần lưu. Thử lại đúng thao tác đã gửi để kiểm tra trạng thái.",
          );
        }
        return false;
      }
      if (renewalTimer !== null) {
        window.clearInterval(renewalTimer);
        renewalTimer = null;
      }
      if (ownedLease) {
        await ownedLease.release();
        ownedLease = null;
      }
      if (heldLease) await heldLease.release();
      pendingRequest.current = null;
      setPending(false);
      setSavedLayouts((current) => ({
        ...current,
        [command.elementId]: command.layout,
      }));
      setFeedback("Đã lưu bố cục.");
      await onSaved();
      if (trackHistory && pendingLayoutHistory.current)
        recordHistory(pendingLayoutHistory.current);
      pendingLayoutHistory.current = null;
      const remainingLayouts = { ...latestLayouts.current };
      delete remainingLayouts[command.elementId];
      latestLayouts.current = remainingLayouts;
      setLayouts((current) => {
        const next = { ...current };
        delete next[command.elementId];
        return next;
      });
      return true;
    } catch {
      setPending(true);
      setFeedback("Kết nối bị gián đoạn. Có thể thử lại đúng thao tác đã gửi.");
      return false;
    } finally {
      if (renewalTimer !== null) window.clearInterval(renewalTimer);
      if (ownedLease) void ownedLease.release().catch(() => undefined);
      setSaving(false);
    }
  };

  const submitTransform = async (
    element: LayoutElement,
    rotation: number,
    layerAction: TransformCommand["layerAction"],
    retry = false,
    expectedVersion = pageVersion,
    trackHistory = true,
  ): Promise<boolean> => {
    if (imageStyleSaving || imageStylePending) return false;
    if (saving || transformSaving || (!retry && (pending || transformPending)))
      return false;
    const command = retry
      ? pendingTransformRequest.current
      : {
          commandId: crypto.randomUUID(),
          expectedVersion,
          elementId: element.id,
          rotation,
          layerAction,
          confirmed: true as const,
        };
    if (!command) return false;
    if (!retry) pendingTransformRequest.current = command;
    if (!retry && trackHistory) {
      const before = snapshotElement(element);
      pendingTransformHistory.current = {
        elementId: element.id,
        kind: "transform",
        before,
        after: {
          ...before,
          rotation,
          layerOrder: orderAfterAction(canvasElements, element.id, layerAction),
        },
      };
    }
    setTransformSaving(true);
    setFeedback("");
    const lease = new ElementEditLeaseClient(bookId, pageId, command.elementId);
    let renewalTimer: number | null = null;
    let leaseReleased = false;
    const releaseLease = async () => {
      if (leaseReleased) return;
      leaseReleased = true;
      if (renewalTimer !== null) window.clearInterval(renewalTimer);
      await lease.release().catch(() => false);
    };
    try {
      const acquired = await lease.acquire();
      if (acquired.kind !== "acquired") {
        setTransformPending(true);
        setFeedback(
          acquired.kind === "busy"
            ? "Lớp đang được chỉnh sửa ở phiên khác. Thay đổi vẫn được giữ."
            : "Không thể xác nhận quyền sửa lớp. Thay đổi vẫn được giữ.",
        );
        return false;
      }
      renewalTimer = window.setInterval(() => {
        void lease.renew();
      }, 5_000);
      let requestCommand = command;
      const targetElement = canvasElements.find(
        (item) => item.id === command.elementId,
      );
      let savedLayerOrder =
        savedTransforms[command.elementId]?.layerOrder ??
        targetElement?.layerOrder ??
        0;
      if (!retry && trackHistory) {
        const current = await readCurrentLayoutTarget(
          bookId,
          pageId,
          element.id,
        );
        if (!current) {
          pendingTransformRequest.current = null;
          pendingTransformHistory.current = null;
          setFeedback(
            "Không thể kiểm tra phiên bản trang mới nhất trước khi lưu.",
          );
          return false;
        }
        const expected = savedTransforms[element.id] ?? {
          rotation: element.rotation,
          layerOrder: element.layerOrder,
        };
        if (
          !current.element ||
          current.element.locked ||
          current.element.rotation !== expected.rotation ||
          current.element.layerOrder !== expected.layerOrder
        ) {
          pendingTransformRequest.current = null;
          pendingTransformHistory.current = null;
          setFeedback(
            "Lớp đã thay đổi ở nơi khác. Bản chỉnh sửa xoay được giữ; hãy tải lại và kiểm tra trước khi lưu.",
          );
          return false;
        }
        requestCommand = { ...command, expectedVersion: current.version };
        savedLayerOrder = orderAfterAction(
          current.elements,
          element.id,
          command.layerAction,
        );
        if (pendingTransformHistory.current) {
          pendingTransformHistory.current = {
            ...pendingTransformHistory.current,
            after: {
              ...pendingTransformHistory.current.after,
              layerOrder: savedLayerOrder,
            },
          };
        }
        pendingTransformRequest.current = requestCommand;
      } else if (retry && trackHistory) {
        savedLayerOrder =
          pendingTransformHistory.current?.after.layerOrder ?? savedLayerOrder;
      }
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(command.elementId)}/transform`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            ...requestCommand,
            leaseToken: lease.heldToken,
          }),
        },
      );
      if (!response.ok) {
        if (response.status === 409) {
          pendingTransformRequest.current = null;
          pendingTransformHistory.current = null;
          setTransformPending(false);
          setFeedback(
            "Trang đã được thay đổi ở nơi khác. Tải lại trước khi lưu xoay hoặc thứ tự lớp.",
          );
        } else if (response.status === 403 || response.status === 404) {
          pendingTransformRequest.current = null;
          pendingTransformHistory.current = null;
          setTransformPending(false);
          setFeedback(
            "Quyền sửa trang đã thay đổi. Tải lại trạng thái trang trước khi tiếp tục.",
          );
        } else if (response.status === 400) {
          pendingTransformRequest.current = null;
          pendingTransformHistory.current = null;
          setTransformPending(false);
          setFeedback("Góc xoay hoặc thao tác lớp không hợp lệ.");
        } else {
          setTransformPending(true);
          setFeedback(
            "Chưa xác nhận được thao tác. Thử lại đúng lệnh để kiểm tra trạng thái.",
          );
        }
        return false;
      }
      await releaseLease();
      if (trackHistory) {
        setSavedTransforms((current) => ({
          ...current,
          [command.elementId]: {
            rotation: requestCommand.rotation,
            layerOrder: savedLayerOrder,
          },
        }));
      }
      pendingTransformRequest.current = null;
      setTransformPending(false);
      setFeedback("Đã lưu xoay và thứ tự lớp.");
      await onSaved();
      if (trackHistory && pendingTransformHistory.current)
        recordHistory(pendingTransformHistory.current);
      pendingTransformHistory.current = null;
      setRotations((current) => {
        const next = { ...current };
        delete next[command.elementId];
        return next;
      });
      return true;
    } catch {
      setTransformPending(true);
      setFeedback(
        "Kết nối bị gián đoạn. Có thể thử lại đúng lệnh xoay/thứ tự lớp.",
      );
      return false;
    } finally {
      await releaseLease();
      setTransformSaving(false);
    }
  };

  const submitElementState = async (
    element: LayoutElement,
    hidden: boolean,
    locked: boolean,
    retry = false,
    expectedVersion = pageVersion,
    trackHistory = true,
  ): Promise<boolean> => {
    if (imageStyleSaving || imageStylePending) return false;
    if (
      saving ||
      transformSaving ||
      stateSaving ||
      textEditSaving ||
      (!retry &&
        (pending || transformPending || statePending || textEditPending))
    )
      return false;
    const command = retry
      ? pendingStateRequest.current
      : {
          commandId: crypto.randomUUID(),
          expectedVersion,
          elementId: element.id,
          hidden,
          locked,
          confirmed: true as const,
        };
    if (!command) return false;
    if (!retry) pendingStateRequest.current = command;
    if (!retry && trackHistory) {
      const before = snapshotElement(element);
      pendingStateHistory.current = {
        elementId: element.id,
        kind: "state",
        before,
        after: { ...before, hidden, locked },
      };
    }
    setStateSaving(true);
    setFeedback("");
    const lease = new ElementEditLeaseClient(bookId, pageId, command.elementId);
    let renewalTimer: number | null = null;
    let leaseReleased = false;
    const releaseLease = async () => {
      if (leaseReleased) return;
      leaseReleased = true;
      if (renewalTimer !== null) window.clearInterval(renewalTimer);
      await lease.release().catch(() => false);
    };
    try {
      let requestCommand = command;
      if (!retry && trackHistory) {
        const current = await readCurrentLayoutTarget(
          bookId,
          pageId,
          element.id,
        );
        if (!current) {
          pendingStateRequest.current = null;
          pendingStateHistory.current = null;
          setFeedback(
            "Không thể kiểm tra phiên bản trang mới nhất trước khi lưu.",
          );
          return false;
        }
        if (
          !current.element ||
          current.element.hidden !== element.hidden ||
          current.element.locked !== element.locked
        ) {
          pendingStateRequest.current = null;
          pendingStateHistory.current = null;
          setFeedback(
            "Trạng thái lớp đã thay đổi ở nơi khác. Hãy tải lại và kiểm tra trước khi thay đổi.",
          );
          return false;
        }
        requestCommand = { ...command, expectedVersion: current.version };
        pendingStateRequest.current = requestCommand;
      }
      const acquired = await lease.acquire();
      if (acquired.kind !== "acquired") {
        setStatePending(true);
        setFeedback(
          acquired.kind === "busy"
            ? "Lớp đang được chỉnh sửa ở phiên khác. Trạng thái khóa/hiển thị vẫn được giữ."
            : "Không thể xác nhận quyền sửa lớp. Trạng thái khóa/hiển thị vẫn được giữ.",
        );
        return false;
      }
      renewalTimer = window.setInterval(() => {
        void lease.renew();
      }, 5_000);
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(command.elementId)}/state`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            ...requestCommand,
            leaseToken: lease.heldToken,
          }),
        },
      );
      if (!response.ok) {
        if (
          response.status === 409 ||
          response.status === 403 ||
          response.status === 404 ||
          response.status === 400
        ) {
          pendingStateRequest.current = null;
          pendingStateHistory.current = null;
          setStatePending(false);
          setFeedback(
            response.status === 409
              ? "Trang đã thay đổi ở nơi khác. Tải lại trước khi đổi khóa hoặc ẩn lớp."
              : response.status === 403 || response.status === 404
                ? "Quyền sửa trang đã thay đổi. Tải lại trạng thái trang trước khi tiếp tục."
                : "Không thể cập nhật trạng thái lớp.",
          );
        } else {
          setStatePending(true);
          setFeedback(
            "Chưa xác nhận được thao tác. Thử lại đúng lệnh để kiểm tra trạng thái.",
          );
        }
        return false;
      }
      pendingStateRequest.current = null;
      setStatePending(false);
      setFeedback("Đã lưu trạng thái khóa và hiển thị của lớp.");
      await releaseLease();
      await onSaved();
      if (trackHistory && pendingStateHistory.current)
        recordHistory(pendingStateHistory.current);
      pendingStateHistory.current = null;
      return true;
    } catch {
      setStatePending(true);
      setFeedback(
        "Kết nối bị gián đoạn. Có thể thử lại đúng lệnh khóa/hiện lớp.",
      );
      return false;
    } finally {
      await releaseLease();
      setStateSaving(false);
    }
  };

  const applyCopyHistory = async (
    entry?: CanvasHistoryEntry,
    direction?: "undo" | "redo",
  ) => {
    if (saving) return;
    const retry = !!pendingCopyHistory.current;
    const targetEntry = pendingCopyHistory.current?.entry ?? entry;
    const targetDirection = pendingCopyHistory.current?.direction ?? direction;
    if (
      !targetEntry?.copyCommandId ||
      !targetEntry.copyHistoryVersion ||
      !targetDirection
    )
      return;
    setSaving(true);
    setFeedback("");
    const lease = new ElementEditLeaseClient(
      bookId,
      pageId,
      targetEntry.elementId,
    );
    let renewal: number | null = null;
    try {
      if (!pendingCopyHistory.current) {
        const current = await readCurrentLayoutTarget(
          bookId,
          pageId,
          targetEntry.elementId,
        );
        if (!current) {
          setFeedback("Chưa thể đọc trang để kiểm tra lịch sử bản sao.");
          return;
        }
        pendingCopyHistory.current = {
          entry: targetEntry,
          direction: targetDirection,
          command: {
            commandId: crypto.randomUUID(),
            expectedVersion: current.version,
            copyCommandId: targetEntry.copyCommandId,
            expectedHistoryVersion: targetEntry.copyHistoryVersion,
            isPresent: targetDirection === "redo",
            confirmed: true,
          },
        };
      }
      const acquired = await lease.acquire();
      if (acquired.kind !== "acquired" || !lease.heldToken) {
        if (!retry) pendingCopyHistory.current = null;
        setFeedback(
          "Chưa lấy được quyền sửa bản sao. Lịch sử vẫn được giữ để thử lại.",
        );
        return;
      }
      renewal = window.setInterval(() => {
        void lease.renew().catch(() => undefined);
      }, 5_000);
      const request = pendingCopyHistory.current;
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/copy-presence`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            ...request.command,
            leaseToken: lease.heldToken,
          }),
        },
      );
      if (!response.ok) {
        if (
          response.status === 400 ||
          response.status === 409 ||
          (!retry && [401, 403, 404].includes(response.status))
        ) {
          pendingCopyHistory.current = null;
          setFeedback(
            response.status === 409
              ? "Bản sao hoặc trang đã thay đổi. Lịch sử cũ không được ghi đè nội dung mới."
              : "Không thể áp dụng lịch sử với quyền hiện tại. Bản sao vẫn được giữ.",
          );
          await onSaved();
        } else
          setFeedback(
            "Chưa xác nhận được lịch sử bản sao. Hãy thử lại đúng lệnh hoàn tác hoặc làm lại.",
          );
        return;
      }
      const result = (await response.json()) as {
        pageId?: unknown;
        commandId?: unknown;
      };
      if (
        result.pageId !== pageId ||
        result.commandId !== request.command.commandId
      ) {
        setFeedback(
          "Chưa xác minh được lịch sử bản sao. Hãy thử lại đúng lệnh.",
        );
        return;
      }
      targetEntry.copyHistoryVersion++;
      const source =
        targetDirection === "undo" ? undoHistory.current : redoHistory.current;
      source.pop();
      if (targetDirection === "undo")
        redoHistory.current = [...redoHistory.current, targetEntry].slice(-100);
      else
        undoHistory.current = [...undoHistory.current, targetEntry].slice(-100);
      pendingCopyHistory.current = null;
      syncHistoryAvailability();
      setSelectedId(targetDirection === "undo" ? null : targetEntry.elementId);
      setFeedback(
        targetDirection === "undo"
          ? "Đã hoàn tác bản sao."
          : "Đã làm lại bản sao.",
      );
      await onSaved();
    } catch {
      setFeedback(
        "Kết nối bị gián đoạn. Có thể thử lại đúng lệnh lịch sử bản sao.",
      );
    } finally {
      if (renewal !== null) window.clearInterval(renewal);
      await lease.release().catch(() => false);
      setCopyHistoryPending(!!pendingCopyHistory.current);
      setSaving(false);
    }
  };

  const applyAppearance = async (
    entry: AppearanceEntry,
    direction: "undo" | "redo",
  ) => {
    if (saving || hasUnsubmittedDrafts || pointerDrag.current) {
      setFeedback("Hãy lưu hoặc bỏ bản nháp trước khi thay đổi lịch sử.");
      return;
    }
    const source = direction === "undo" ? undoHistory : redoHistory;
    if (source.current.at(-1) !== entry) return;
    const replay = pendingAppearance.current;
    const patch =
      replay?.patch ??
      appearancePatch(entry, direction, canvasElements, background);
    if (!patch) {
      source.current.pop();
      syncHistoryAvailability();
      setFeedback(
        "Lớp đã bị xóa, khóa hoặc thay đổi. Đã bỏ thao tác không còn an toàn.",
      );
      return;
    }
    const request = replay ?? {
      entry,
      direction,
      patch,
      command: {
        ...patch.values,
        commandId: crypto.randomUUID(),
        expectedVersion: pageVersion,
        confirmed: true,
      },
    };
    setAppearanceBusy(true);
    setSaving(true);
    const lease = patch.lease
      ? new ElementEditLeaseClient(bookId, pageId, entry.elementId)
      : null;
    let timer: number | undefined;
    try {
      if (lease) {
        const acquired = await lease.acquire();
        if (acquired.kind !== "acquired" || !lease.heldToken) {
          setFeedback("Không thể lấy quyền sửa lớp. Lịch sử vẫn được giữ.");
          return;
        }
        timer = window.setInterval(
          () => void lease.renew().catch(() => false),
          5_000,
        );
      }
      pendingAppearance.current = request;
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/${patch.path}`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            ...request.command,
            ...(lease ? { leaseToken: lease.heldToken } : {}),
          }),
        },
      );
      if (!response.ok && ![400, 401, 403, 404, 409].includes(response.status))
        throw new Error("Unconfirmed Canvas change");
      pendingAppearance.current = null;
      setAppearancePending(false);
      if (response.ok) {
        source.current.pop();
        const destination = direction === "undo" ? redoHistory : undoHistory;
        destination.current = [...destination.current, entry].slice(-100);
        syncHistoryAvailability();
        if (entry.change.kind === "background") setBackgroundSelection(null);
        setFeedback(
          direction === "undo"
            ? "Đã hoàn tác thay đổi Canvas."
            : "Đã làm lại thay đổi Canvas.",
        );
      } else {
        setFeedback(
          response.status === 409
            ? "Trang vừa thay đổi. Kiểm tra lại sau khi đồng bộ."
            : "Không thể áp dụng lịch sử với quyền hoặc nội dung hiện tại.",
        );
      }
      await onSaved().catch(() => undefined);
    } catch {
      if (pendingAppearance.current) {
        setAppearancePending(true);
        setFeedback(
          "Chưa xác nhận được thay đổi. Hãy thử lại đúng lệnh lịch sử.",
        );
      } else {
        setFeedback("Không thể kiểm tra quyền sửa lớp. Lịch sử vẫn được giữ.");
      }
    } finally {
      window.clearInterval(timer);
      if (lease) await lease.release().catch(() => false);
      setAppearanceBusy(false);
      setSaving(false);
    }
  };

  const changeSlotPhoto = async (request: SlotPhotoRequest) => {
    if (slotSaving || hasUnsubmittedDrafts || pointerDrag.current) return;
    const reverse = request.direction !== "replace";
    const source = request.direction === "undo" ? undoHistory : redoHistory;
    const previous = source.current.at(-1);
    if (
      reverse &&
      (previous?.kind !== "slot-photo" ||
        previous.commandId !== request.reverseCommandId)
    )
      return;
    setSlotSaving(true);
    setFeedback("");
    const result = await submitSlotPhoto(bookId, pageId, request);
    try {
      if (result === "unconfirmed") {
        setPendingSlot(request);
        setFeedback(
          "Chưa xác nhận được ảnh. Hãy thử lại đúng thao tác đã gửi.",
        );
        return;
      }
      if (result === "busy") {
        setFeedback("Ô đang được chỉnh sửa ở phiên khác. Hãy thử lại sau.");
        return;
      }
      setPendingSlot(null);
      if (result !== "saved") {
        setFeedback(
          result === "conflict"
            ? "Ô hoặc trang đã thay đổi. Hãy kiểm tra lại sau khi đồng bộ."
            : "Không thể dùng ảnh này. Kiểm tra quyền sửa ô và quyền xem ảnh của người đọc.",
        );
        await onSaved().catch(() => undefined);
        return;
      }
      const entry: SlotHistoryEntry = {
        kind: "slot-photo",
        commandId: request.commandId,
        elementId: request.elementId,
      };
      if (request.direction === "replace") {
        recordHistory(entry);
      } else {
        const destination =
          request.direction === "undo" ? redoHistory : undoHistory;
        source.current.pop();
        destination.current = [...destination.current, entry].slice(-100);
        syncHistoryAvailability();
      }
      setFeedback(
        request.direction === "replace"
          ? "Đã cập nhật ảnh trong ô."
          : request.direction === "undo"
            ? "Đã hoàn tác thay đổi ảnh."
            : "Đã làm lại thay đổi ảnh.",
      );
      await onSaved().catch(() => undefined);
    } finally {
      setSlotSaving(false);
    }
  };

  const applyHistory = async (direction: "undo" | "redo") => {
    if (editorBusy) return;
    const source =
      direction === "undo" ? undoHistory.current : redoHistory.current;
    const entry = source.at(-1);
    if (!entry) return;
    if (entry.kind === "slot-photo") {
      await changeSlotPhoto({
        elementId: entry.elementId,
        direction,
        expectedVersion: pageVersion,
        commandId: crypto.randomUUID(),
        reverseCommandId: entry.commandId,
      });
      return;
    }
    if (entry.kind === "appearance") {
      await applyAppearance(entry, direction);
      return;
    }
    if (entry.kind === "copy") {
      if (hasUnsubmittedDrafts) {
        setFeedback(
          "Hãy lưu hoặc bỏ chỉnh sửa chưa lưu trước khi áp dụng lịch sử bản sao.",
        );
        return;
      }
      await applyCopyHistory(entry, direction);
      return;
    }
    if (entry.kind === "image-style") {
      await submitImageStyle(false, { entry, direction });
      return;
    }
    setSaving(true);
    setFeedback("");
    let historyLayoutLease: ElementEditLeaseClient | null = null;
    let historyLeaseRenewal: number | null = null;
    try {
      const currentResponse = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}`,
        {
          cache: "no-store",
          credentials: "same-origin",
        },
      );
      if (!currentResponse.ok) {
        setFeedback(
          currentResponse.status === 403 || currentResponse.status === 404
            ? "Quyền sửa trang đã thay đổi. Tải lại trạng thái trang trước khi tiếp tục."
            : "Không thể kiểm tra trạng thái mới nhất của trang.",
        );
        return;
      }
      const result = (await currentResponse.json()) as {
        book?: {
          pages?: Array<{
            id?: unknown;
            version?: unknown;
            content?: { elements?: unknown };
          }>;
        };
      };
      const page = result.book?.pages?.find(
        (candidate) => candidate.id === pageId,
      );
      const currentValues = page?.content?.elements;
      if (
        !page ||
        typeof page.version !== "number" ||
        !Array.isArray(currentValues)
      ) {
        setFeedback("Không thể đọc trang hiện tại để hoàn tác an toàn.");
        return;
      }
      if (entry.kind === "delete" || entry.kind === "create") {
        if (hasUnsubmittedDrafts || pointerDrag.current) {
          setFeedback(
            "Hãy lưu hoặc bỏ bản nháp trước khi áp dụng lịch sử lớp.",
          );
          return;
        }
        if (
          !matchesLayerHistory(entry, direction, currentValues, page.version)
        ) {
          source.pop();
          syncHistoryAvailability();
          setFeedback(
            "Lớp đã thay đổi ở nơi khác. Không thể áp dụng lịch sử cũ một cách an toàn.",
          );
          await onSaved();
          return;
        }
        await submitLayerRequest({
          entry,
          direction,
          expectedVersion: page.version,
          commandId: crypto.randomUUID(),
        });
        return;
      }
      const currentElement = getElements(currentValues).find(
        (element) => element.id === entry.elementId,
      );
      if (!currentElement) {
        setFeedback(
          "Lớp đã bị xóa ở nơi khác; thao tác lịch sử này không còn áp dụng được.",
        );
        source.pop();
        syncHistoryAvailability();
        await onSaved();
        return;
      }
      const currentSnapshot = snapshotElement(currentElement);
      if (!matchesCanvasHistoryTarget(currentSnapshot, entry, direction)) {
        setFeedback(
          "Lớp đã được thay đổi ở nơi khác. Không thể áp dụng lịch sử cũ một cách an toàn.",
        );
        source.pop();
        syncHistoryAvailability();
        await onSaved();
        setLayouts({});
        setRotations({});
        return;
      }
      const target = direction === "undo" ? entry.before : entry.after;
      if (
        entry.kind === "layout" ||
        entry.kind === "crop" ||
        entry.kind === "transform" ||
        entry.kind === "state"
      ) {
        historyLayoutLease = new ElementEditLeaseClient(
          bookId,
          pageId,
          entry.elementId,
        );
        const acquired = await historyLayoutLease.acquire();
        if (acquired.kind !== "acquired") {
          setFeedback(
            acquired.kind === "busy"
              ? "Lớp đang được chỉnh sửa ở phiên khác. Lịch sử vẫn được giữ."
              : "Không thể lấy quyền sửa lớp để áp dụng lịch sử. Lịch sử vẫn được giữ.",
          );
          return;
        }
        historyLeaseRenewal = window.setInterval(() => {
          void historyLayoutLease?.renew().catch(() => undefined);
        }, 5_000);
        if (!historyLayoutLease.heldToken) {
          setFeedback("Quyền sửa lớp đã hết hiệu lực. Lịch sử vẫn được giữ.");
          return;
        }
      }
      const command = {
        commandId: crypto.randomUUID(),
        expectedVersion: page.version,
        confirmed: true,
      };
      const endpoint =
        entry.kind === "layout"
          ? `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(entry.elementId)}/layout`
          : entry.kind === "crop"
            ? `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(entry.elementId)}/crop`
            : entry.kind === "transform"
              ? `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(entry.elementId)}/transform`
              : `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(entry.elementId)}/state`;
      const body =
        entry.kind === "layout"
          ? {
              ...command,
              layout: target.layout,
              leaseToken: historyLayoutLease!.heldToken,
            }
          : entry.kind === "crop"
            ? {
                ...command,
                crop: target.crop ?? null,
                leaseToken: historyLayoutLease!.heldToken,
              }
            : entry.kind === "transform"
              ? {
                  ...command,
                  rotation: target.rotation,
                  layerAction: `set:${target.layerOrder}`,
                  leaseToken: historyLayoutLease!.heldToken,
                }
              : {
                  ...command,
                  hidden: target.hidden,
                  locked: target.locked,
                  leaseToken: historyLayoutLease!.heldToken,
                };
      const response = await fetch(endpoint, {
        method: "PATCH",
        credentials: "same-origin",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(body),
      });
      if (!response.ok) {
        if (response.status === 409) {
          await onSaved();
          setLayouts({});
          setRotations({});
          setFeedback(
            "Trang vừa thay đổi trong lúc hoàn tác. Đã tải lại; hãy kiểm tra lớp rồi thử lại.",
          );
        } else {
          setFeedback(
            response.status === 403 || response.status === 404
              ? "Quyền sửa trang đã thay đổi. Tải lại trạng thái trang trước khi tiếp tục."
              : "Không thể lưu thao tác hoàn tác. Lịch sử vẫn được giữ để thử lại.",
          );
        }
        return;
      }
      await onSaved();
      // A successful history command is already durable. The parent defers
      // its refresh until saving ends. Recreating drafts here would leave the
      // editor dirty against the old props and prevent that refresh forever.
      if (entry.kind === "layout")
        setSavedLayouts((current) => ({
          ...current,
          [entry.elementId]: target.layout,
        }));
      source.pop();
      if (direction === "undo")
        redoHistory.current = [...redoHistory.current, entry].slice(-100);
      else undoHistory.current = [...undoHistory.current, entry].slice(-100);
      syncHistoryAvailability();
      setFeedback(
        direction === "undo"
          ? "Đã hoàn tác thay đổi Canvas."
          : "Đã làm lại thay đổi Canvas.",
      );
    } catch {
      setFeedback("Không thể kết nối để kiểm tra hoặc lưu lịch sử Canvas.");
    } finally {
      if (historyLeaseRenewal !== null)
        window.clearInterval(historyLeaseRenewal);
      if (historyLayoutLease)
        void historyLayoutLease.release().catch(() => undefined);
      setSaving(false);
    }
  };

  const submitSticker = async (emoji: string, retry = false) => {
    if (imageStyleSaving || imageStylePending) return;
    if (
      saving ||
      transformSaving ||
      stateSaving ||
      stickerSaving ||
      textElementSaving ||
      textEditSaving ||
      (!retry &&
        (pending ||
          transformPending ||
          statePending ||
          stickerPending ||
          textElementPending ||
          textEditPending))
    )
      return;
    const replace = !retry && selected?.type === "sticker";
    const command: StickerCommand | null = retry
      ? pendingStickerRequest.current
      : {
          commandId: crypto.randomUUID(),
          expectedVersion: pageVersion,
          elementId: replace ? selected.id : crypto.randomUUID(),
          emoji,
          confirmed: true,
          ...(replace ? { replace: true } : {}),
        };
    if (!command) return;
    if (!retry) {
      originalSticker.current = replace ? selected.emoji : undefined;
      pendingStickerRequest.current = command;
    }
    setStickerSaving(true);
    setFeedback("");
    try {
      const { replace: isReplacement, ...requestBody } = command;
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/stickers`,
        {
          method: isReplacement ? "PATCH" : "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(requestBody),
        },
      );
      if (!response.ok) {
        if (
          response.status === 409 ||
          response.status === 403 ||
          response.status === 404 ||
          response.status === 400
        ) {
          pendingStickerRequest.current = null;
          setStickerPending(false);
          setFeedback(
            response.status === 409
              ? "Trang đã thay đổi ở nơi khác. Tải lại trước khi sửa sticker."
              : response.status === 403 || response.status === 404
                ? "Quyền sửa trang đã thay đổi. Tải lại trạng thái trang trước khi tiếp tục."
                : "Sticker không hợp lệ.",
          );
        } else {
          setStickerPending(true);
          setFeedback(
            "Chưa xác nhận được lần lưu sticker. Thử lại đúng thao tác đã gửi để kiểm tra trạng thái.",
          );
        }
        return;
      }
      pendingStickerRequest.current = null;
      setStickerPending(false);
      setSelectedId(command.elementId);
      if (!isReplacement)
        recordHistory({
          kind: "create",
          elementId: command.elementId,
          createdVersion: command.expectedVersion + 1,
        });
      const before = originalSticker.current;
      if (isReplacement && before && before !== command.emoji) {
        recordHistory({
          kind: "appearance",
          elementId: command.elementId,
          change: { kind: "sticker", before, after: command.emoji },
        });
      }
      setFeedback(
        isReplacement ? "Đã thay sticker." : "Đã thêm sticker vào trang.",
      );
      await onSaved();
    } catch {
      setStickerPending(true);
      setFeedback(
        "Kết nối bị gián đoạn. Có thể thử lại đúng lệnh lưu sticker.",
      );
    } finally {
      setStickerSaving(false);
    }
  };

  const submitTextElement = async (retry = false) => {
    if (imageStyleSaving || imageStylePending) return;
    if (
      saving ||
      transformSaving ||
      stateSaving ||
      stickerSaving ||
      textElementSaving ||
      textEditSaving ||
      (!retry &&
        (pending ||
          transformPending ||
          statePending ||
          stickerPending ||
          textElementPending ||
          textEditPending))
    )
      return;
    const command = retry
      ? pendingTextElementRequest.current
      : {
          commandId: crypto.randomUUID(),
          expectedVersion: pageVersion,
          elementId: crypto.randomUUID(),
          text: newText,
          confirmed: true as const,
        };
    if (!command) return;
    if (!retry) pendingTextElementRequest.current = command;
    setTextElementSaving(true);
    setFeedback("");
    try {
      const textElementUrl = `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/text-elements`;
      const sendTextElement = (value: TextElementCommand) =>
        fetch(textElementUrl, {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(value),
        });
      let requestCommand = command;
      let response = await sendTextElement(requestCommand);
      for (let rebase = 0; response.status === 409 && rebase < 2; rebase += 1) {
        const current = await readCurrentLayoutTarget(
          bookId,
          pageId,
          requestCommand.elementId,
        );
        if (!current || current.version <= requestCommand.expectedVersion)
          break;
        requestCommand = {
          ...requestCommand,
          commandId: crypto.randomUUID(),
          expectedVersion: current.version,
        };
        pendingTextElementRequest.current = requestCommand;
        response = await sendTextElement(requestCommand);
      }
      if (!response.ok) {
        if (
          response.status === 409 ||
          response.status === 403 ||
          response.status === 404 ||
          response.status === 400
        ) {
          pendingTextElementRequest.current = null;
          setTextElementPending(false);
          setFeedback(
            response.status === 409
              ? "Trang đã thay đổi ở nơi khác. Tải lại trước khi thêm văn bản."
              : response.status === 403 || response.status === 404
                ? "Quyền sửa trang đã thay đổi. Tải lại trạng thái trang trước khi tiếp tục."
                : "Không thể thêm văn bản này.",
          );
        } else {
          setTextElementPending(true);
          setFeedback(
            "Chưa xác nhận được lần thêm văn bản. Thử lại đúng thao tác đã gửi để kiểm tra trạng thái.",
          );
        }
        return;
      }
      pendingTextElementRequest.current = null;
      setTextElementPending(false);
      setSelectedId(command.elementId);
      recordHistory({
        kind: "create",
        elementId: command.elementId,
        createdVersion: command.expectedVersion + 1,
      });
      setNewText("Văn bản mới");
      setFeedback("Đã thêm văn bản vào trang.");
      await onSaved();
    } catch {
      setTextElementPending(true);
      setFeedback(
        "Kết nối bị gián đoạn. Có thể thử lại đúng lệnh thêm văn bản.",
      );
    } finally {
      setTextElementSaving(false);
    }
  };

  const submitShape = async (shape: PhotobookShape, retry = false) => {
    if (imageStyleSaving || imageStylePending) return;
    if (
      saving ||
      transformSaving ||
      stateSaving ||
      stickerSaving ||
      textElementSaving ||
      textEditSaving ||
      shapeSaving ||
      (!retry &&
        (pending ||
          transformPending ||
          statePending ||
          stickerPending ||
          textElementPending ||
          textEditPending ||
          shapePending))
    )
      return;
    const command = retry
      ? pendingShapeRequest.current
      : {
          commandId: crypto.randomUUID(),
          expectedVersion: pageVersion,
          elementId: crypto.randomUUID(),
          shape,
          ...newShapeStyle,
          confirmed: true as const,
        };
    if (!command) return;
    if (!retry) pendingShapeRequest.current = command;
    setShapeSaving(true);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/shapes`,
        {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(command),
        },
      );
      if (!response.ok) {
        if ([400, 403, 404, 409].includes(response.status)) {
          pendingShapeRequest.current = null;
          setShapePending(false);
          setFeedback(
            response.status === 409
              ? "Trang đã thay đổi ở nơi khác. Tải lại trước khi thêm hình."
              : "Không thể thêm hình với quyền hoặc kiểu hiện tại.",
          );
        } else {
          setShapePending(true);
          setFeedback(
            "Chưa xác nhận được lần thêm hình. Thử lại đúng thao tác đã gửi.",
          );
        }
        return;
      }
      pendingShapeRequest.current = null;
      setShapePending(false);
      setSelectedId(command.elementId);
      recordHistory({
        kind: "create",
        elementId: command.elementId,
        createdVersion: command.expectedVersion + 1,
      });
      setFeedback("Đã thêm hình vào trang.");
      await onSaved();
    } catch {
      setShapePending(true);
      setFeedback("Kết nối bị gián đoạn. Có thể thử lại đúng lệnh thêm hình.");
    } finally {
      setShapeSaving(false);
    }
  };

  const submitImageStyle = async (
    retry = false,
    history?: PendingImageStyle["history"],
  ) => {
    if (
      imageStyleSaving ||
      (!retry && (editorBusy || pointerDrag.current !== null))
    )
      return;
    if (!retry) {
      if (history) {
        const { entry, direction } = history;
        const draft = imageStyleDrafts[entry.elementId];
        const element = canvasElements.find(
          (item) => item.id === entry.elementId,
        );
        if (
          draft &&
          (!element ||
            JSON.stringify(draft) !==
              JSON.stringify(canonicalImageStyle(element)))
        ) {
          setFeedback(
            "Ảnh đang có kiểu ảnh chưa lưu. Lưu hoặc bỏ chỉnh sửa này trước khi hoàn tác.",
          );
          return;
        }
        const expected = direction === "undo" ? entry.after : entry.before;
        const target = direction === "undo" ? entry.before : entry.after;
        if (!expected.imageStyle || !target.imageStyle) return;
        pendingImageStyleRequest.current = {
          elementId: entry.elementId,
          command: {
            commandId: crypto.randomUUID(),
            expectedVersion: pageVersion,
            ...target.imageStyle,
            confirmed: true,
          },
          baseline: expected.imageStyle,
          before: expected,
          sent: false,
          history,
        };
      } else {
        if (
          selected?.type !== "image" ||
          selected.locked ||
          JSON.stringify(selectedImageStyle) ===
            JSON.stringify(canonicalImageStyle(selected))
        )
          return;
        pendingImageStyleRequest.current = {
          elementId: selected.id,
          command: {
            commandId: crypto.randomUUID(),
            expectedVersion: pageVersion,
            ...selectedImageStyle,
            confirmed: true,
          },
          baseline: canonicalImageStyle(selected),
          before: snapshotElement(selected),
          sent: false,
        };
      }
    }
    const request = pendingImageStyleRequest.current;
    if (!request) return;
    setImageStyleSaving(true);
    setFeedback("");
    const lease = new ElementEditLeaseClient(bookId, pageId, request.elementId);
    let renewalTimer: number | null = null;
    let released = false;
    const release = async () => {
      if (released) return;
      released = true;
      if (renewalTimer !== null) window.clearInterval(renewalTimer);
      await lease.release().catch(() => false);
    };
    try {
      const acquired = await lease.acquire();
      if (acquired.kind !== "acquired") {
        setImageStylePending(true);
        setFeedback(
          acquired.kind === "busy"
            ? "Ảnh đang được chỉnh sửa ở phiên khác. Kiểu ảnh của bạn vẫn được giữ."
            : "Không thể xác nhận quyền sửa ảnh. Kiểu ảnh của bạn vẫn được giữ.",
        );
        return;
      }
      renewalTimer = window.setInterval(() => {
        void lease.renew().catch(() => false);
      }, 5_000);
      // A deleted image can still be leased for recovery. Confirm the image
      // is live before retrying a style command, without rebasing a sent request.
      const current = await readCurrentLayoutTarget(
        bookId,
        pageId,
        request.elementId,
      );
      if (!current || (request.sent && current.element?.type !== "image")) {
        setImageStylePending(true);
        setFeedback(
          current
            ? "Không thể xác nhận quyền sửa ảnh. Ảnh đã bị gỡ. Bản chỉnh sửa vẫn được giữ."
            : "Không thể kiểm tra kiểu ảnh mới nhất. Bản chỉnh sửa vẫn được giữ.",
        );
        return;
      }
      if (!request.sent) {
        const latest = current.element;
        if (
          !latest ||
          latest.type !== "image" ||
          latest.locked ||
          JSON.stringify(parsePhotobookImageStyle(latest)) !==
            JSON.stringify(request.baseline)
        ) {
          pendingImageStyleRequest.current = null;
          setImageStylePending(false);
          setFeedback(
            "Kiểu ảnh đã thay đổi ở nơi khác. Bản chỉnh sửa của bạn được giữ để kiểm tra.",
          );
          await onSaved().catch(() => undefined);
          return;
        }
        request.command = {
          ...request.command,
          expectedVersion: current.version,
        };
        request.before = snapshotElement(latest);
      }
      request.sent = true;
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(request.elementId)}/image-style`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            ...request.command,
            leaseToken: lease.heldToken,
          }),
        },
      );
      if (!response.ok) {
        if ([400, 403, 404, 409].includes(response.status)) {
          pendingImageStyleRequest.current = null;
          setImageStylePending(false);
          setFeedback(
            response.status === 409
              ? "Trang đã thay đổi ở nơi khác. Kiểm tra lại trước khi lưu kiểu ảnh."
              : "Không thể lưu kiểu ảnh với quyền hoặc giá trị hiện tại.",
          );
        } else {
          setImageStylePending(true);
          setFeedback(
            "Chưa xác nhận được lần lưu kiểu ảnh. Thử lại đúng thao tác đã gửi.",
          );
        }
        return;
      }
      pendingImageStyleRequest.current = null;
      setImageStylePending(false);
      setImageStyleDrafts((current) => {
        const next = { ...current };
        delete next[request.elementId];
        return next;
      });
      setSavedImageStyles((current) => ({
        ...current,
        [request.elementId]: {
          version: pageVersion,
          style: parsePhotobookImageStyle(request.command),
        },
      }));
      if (request.history) {
        const { entry, direction } = request.history;
        const source =
          direction === "undo" ? undoHistory.current : redoHistory.current;
        if (source.at(-1) === entry) {
          source.pop();
          if (direction === "undo")
            redoHistory.current = [...redoHistory.current, entry].slice(-100);
          else
            undoHistory.current = [...undoHistory.current, entry].slice(-100);
          syncHistoryAvailability();
        }
      } else {
        recordHistory({
          elementId: request.elementId,
          kind: "image-style",
          before: request.before,
          after: {
            ...request.before,
            imageStyle: parsePhotobookImageStyle(request.command),
          },
        });
      }
      setFeedback(
        request.history
          ? request.history.direction === "undo"
            ? "Đã hoàn tác kiểu ảnh."
            : "Đã làm lại kiểu ảnh."
          : "Đã lưu kiểu ảnh.",
      );
      await release();
      await onSaved().catch(() => {
        setFeedback(
          "Kiểu ảnh đã được lưu. Chưa tải được trang mới nhất; hãy tải lại để kiểm tra.",
        );
      });
    } catch {
      setImageStylePending(true);
      setFeedback(
        "Kết nối bị gián đoạn. Có thể thử lại đúng lệnh lưu kiểu ảnh.",
      );
    } finally {
      await release();
      setImageStyleSaving(false);
    }
  };
  const submitShapeStyle = async (retry = false) => {
    if (imageStyleSaving || imageStylePending) return;
    if (
      !retry &&
      (selected?.type !== "shape" ||
        selected.locked ||
        JSON.stringify(selectedShapeStyle) ===
          JSON.stringify({
            fillColor: selected.fillColor,
            borderColor: selected.borderColor,
            borderWidth: selected.borderWidth,
            opacity: selected.opacity,
          }))
    )
      return;
    if (
      saving ||
      transformSaving ||
      stateSaving ||
      shapeSaving ||
      shapeStyleSaving ||
      (!retry &&
        (pending ||
          transformPending ||
          statePending ||
          shapePending ||
          shapeStylePending))
    )
      return;
    const elementId = retry
      ? pendingShapeStyleRequest.current?.elementId
      : selected?.id;
    const command = retry
      ? pendingShapeStyleRequest.current?.command
      : selected
        ? {
            commandId: crypto.randomUUID(),
            expectedVersion: pageVersion,
            ...selectedShapeStyle,
            confirmed: true as const,
          }
        : null;
    if (!elementId || !command) return;
    if (!retry && selected) {
      pendingShapeStyleRequest.current = {
        elementId,
        command,
        baseline: {
          fillColor: selected.fillColor ?? "#F4C7D9",
          borderColor: selected.borderColor ?? "#7C3F5C",
          borderWidth: selected.borderWidth ?? 0,
          opacity: selected.opacity ?? 1,
        },
        sent: false,
      };
    }
    setShapeStyleSaving(true);
    setFeedback("");
    const lease = new ElementEditLeaseClient(bookId, pageId, elementId);
    let renewalTimer: number | null = null;
    let leaseReleased = false;
    const releaseLease = async () => {
      if (leaseReleased) return;
      leaseReleased = true;
      if (renewalTimer !== null) window.clearInterval(renewalTimer);
      await lease.release().catch(() => false);
    };
    try {
      const acquired = await lease.acquire();
      if (acquired.kind !== "acquired") {
        setShapeStylePending(true);
        setFeedback(
          acquired.kind === "busy"
            ? "Hình đang được chỉnh sửa ở phiên khác. Kiểu dáng vẫn được giữ."
            : "Không thể xác nhận quyền sửa hình. Kiểu dáng vẫn được giữ.",
        );
        return;
      }
      renewalTimer = window.setInterval(() => {
        void lease.renew();
      }, 5_000);
      const request = pendingShapeStyleRequest.current;
      if (!request) return;
      if (!request.sent) {
        const current = await readCurrentLayoutTarget(
          bookId,
          pageId,
          elementId,
        );
        if (!current) {
          setShapeStylePending(true);
          setFeedback(
            "Không thể kiểm tra kiểu hình mới nhất. Bản chỉnh sửa vẫn được giữ.",
          );
          return;
        }
        const latest = current.element;
        const baseline = request.baseline;
        if (
          !latest ||
          latest.type !== "shape" ||
          latest.locked ||
          (latest.fillColor ?? "#F4C7D9") !== baseline.fillColor ||
          (latest.borderColor ?? "#7C3F5C") !== baseline.borderColor ||
          (latest.borderWidth ?? 0) !== baseline.borderWidth ||
          (latest.opacity ?? 1) !== baseline.opacity
        ) {
          pendingShapeStyleRequest.current = null;
          setShapeStylePending(false);
          setFeedback(
            "Kiểu hình đã thay đổi ở nơi khác. Bản chỉnh sửa của bạn được giữ. Bỏ thay đổi kiểu chữ để đọc lại trang.",
          );
          return;
        }
        request.command = {
          ...request.command,
          expectedVersion: current.version,
        };
      }
      request.sent = true;
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(elementId)}/style`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            ...request.command,
            leaseToken: lease.heldToken,
          }),
        },
      );
      if (!response.ok) {
        if ([400, 403, 404, 409].includes(response.status)) {
          pendingShapeStyleRequest.current = null;
          setShapeStylePending(false);
          setFeedback(
            response.status === 409
              ? "Trang đã thay đổi ở nơi khác. Tải lại trước khi lưu hình."
              : "Không thể lưu kiểu hình với quyền hoặc giá trị hiện tại.",
          );
        } else {
          setShapeStylePending(true);
          setFeedback(
            "Chưa xác nhận được lần lưu hình. Thử lại đúng thao tác đã gửi.",
          );
        }
        return;
      }
      pendingShapeStyleRequest.current = null;
      setShapeStylePending(false);
      setShapeStyleDrafts((current) => {
        const next = { ...current };
        delete next[elementId];
        return next;
      });
      const { fillColor, borderColor, borderWidth, opacity } = request.command;
      recordHistory({
        kind: "appearance",
        elementId,
        change: {
          kind: "style",
          before: request.baseline,
          after: { fillColor, borderColor, borderWidth, opacity },
        },
      });
      setFeedback("Đã lưu kiểu hình.");
      await releaseLease();
      await onSaved();
    } catch {
      setShapeStylePending(true);
      setFeedback("Kết nối bị gián đoạn. Có thể thử lại đúng lệnh lưu hình.");
    } finally {
      await releaseLease();
      setShapeStyleSaving(false);
    }
  };

  const submitBackground = async (
    choice: PhotobookBackground | null,
    retry = false,
  ) => {
    if (imageStyleSaving || imageStylePending) return;
    if (backgroundSaving || (!retry && backgroundPending)) return;
    const command = retry
      ? pendingBackgroundRequest.current
      : {
          commandId: crypto.randomUUID(),
          expectedVersion: pageVersion,
          background: choice,
          confirmed: true as const,
        };
    if (!command) return;
    if (!retry) {
      originalBackground.current = (background ??
        null) as PhotobookBackground | null;
      pendingBackgroundRequest.current = command;
    }
    setBackgroundSaving(true);
    setFeedback("");
    try {
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/background`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify(command),
        },
      );
      if (!response.ok) {
        if ([400, 403, 404, 409].includes(response.status)) {
          pendingBackgroundRequest.current = null;
          setBackgroundPending(false);
          setFeedback(
            response.status === 409
              ? "Trang đã thay đổi ở nơi khác. Tải lại trước khi lưu nền."
              : "Không thể lưu nền với quyền hoặc giá trị hiện tại.",
          );
        } else {
          setBackgroundPending(true);
          setFeedback(
            "Chưa xác nhận được lần lưu nền. Thử lại đúng thao tác đã gửi.",
          );
        }
        return;
      }
      pendingBackgroundRequest.current = null;
      setBackgroundPending(false);
      const before = originalBackground.current;
      if (!sameBackground(before, command.background)) {
        recordHistory({
          kind: "appearance",
          elementId: pageId,
          change: { kind: "background", before, after: command.background },
        });
      }
      setBackgroundSelection(null);
      setFeedback(
        command.background ? "Đã lưu nền trang." : "Đã xóa nền tùy chỉnh.",
      );
      await onSaved();
    } catch {
      setBackgroundPending(true);
      setFeedback("Kết nối bị gián đoạn. Có thể thử lại đúng lệnh lưu nền.");
    } finally {
      setBackgroundSaving(false);
    }
  };

  const submitTypographyEdit = async (retry = false) => {
    if (imageStyleSaving || imageStylePending) return;
    if (
      !retry &&
      (selected?.type !== "text" ||
        selected.locked ||
        JSON.stringify(selectedTypography) ===
          JSON.stringify(selected.typography))
    )
      return;
    if (
      saving ||
      transformSaving ||
      stateSaving ||
      textEditSaving ||
      typographySaving ||
      (!retry &&
        (pending ||
          transformPending ||
          statePending ||
          textEditPending ||
          typographyPending))
    )
      return;
    const elementId = retry
      ? pendingTypographyRequest.current?.elementId
      : selected?.id;
    const command = retry
      ? pendingTypographyRequest.current?.command
      : selected
        ? {
            commandId: crypto.randomUUID(),
            expectedVersion: pageVersion,
            ...selectedTypography,
            confirmed: true as const,
          }
        : null;
    if (!elementId || !command) return;
    if (!retry && selected?.type === "text") {
      pendingTypographyRequest.current = {
        elementId,
        command,
        baseline:
          typographyDrafts[selected.id]?.baseline ??
          selected.typography ??
          DEFAULT_PHOTOBOOK_TYPOGRAPHY,
        sent: false,
      };
    }
    setTypographySaving(true);
    setFeedback("");
    const lease = new ElementEditLeaseClient(bookId, pageId, elementId);
    let renewalTimer: number | null = null;
    let leaseReleased = false;
    const releaseLease = async () => {
      if (leaseReleased) return;
      leaseReleased = true;
      if (renewalTimer !== null) window.clearInterval(renewalTimer);
      await lease.release().catch(() => false);
    };
    try {
      const acquired = await lease.acquire();
      if (acquired.kind !== "acquired") {
        setTypographyPending(true);
        setFeedback(
          acquired.kind === "busy"
            ? "Lớp văn bản đang được chỉnh sửa ở phiên khác. Kiểu chữ vẫn được giữ."
            : "Không thể xác nhận quyền sửa lớp văn bản. Kiểu chữ vẫn được giữ.",
        );
        return;
      }
      renewalTimer = window.setInterval(() => {
        void lease.renew();
      }, 5_000);
      const request = pendingTypographyRequest.current;
      if (!request) return;
      if (!request.sent) {
        const current = await readCurrentLayoutTarget(
          bookId,
          pageId,
          elementId,
        );
        if (!current) {
          setTypographyPending(true);
          setFeedback(
            "Không thể kiểm tra kiểu chữ mới nhất. Bản chỉnh sửa vẫn được giữ.",
          );
          return;
        }
        const latest = current.element;
        const typography =
          latest?.type === "text"
            ? (latest.typography ?? DEFAULT_PHOTOBOOK_TYPOGRAPHY)
            : null;
        const baseline = request.baseline;
        if (
          !latest ||
          latest.locked ||
          !typography ||
          typography.fontFamily !== baseline.fontFamily ||
          typography.fontSize !== baseline.fontSize ||
          typography.color !== baseline.color ||
          typography.textAlign !== baseline.textAlign
        ) {
          pendingTypographyRequest.current = null;
          setTypographyPending(false);
          setFeedback(
            "Kiểu chữ đã thay đổi ở nơi khác. Bản chỉnh sửa của bạn được giữ; hãy kiểm tra trước khi lưu.",
          );
          return;
        }
        request.command = {
          ...request.command,
          expectedVersion: current.version,
        };
      }
      request.sent = true;
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(elementId)}/typography`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            ...request.command,
            leaseToken: lease.heldToken,
          }),
        },
      );
      if (!response.ok) {
        if ([400, 403, 404, 409].includes(response.status)) {
          pendingTypographyRequest.current = null;
          setTypographyPending(false);
          setFeedback(
            response.status === 409
              ? "Trang đã thay đổi ở nơi khác. Tải lại trước khi lưu kiểu chữ."
              : response.status === 400
                ? "Kiểu chữ không hợp lệ. Hãy chọn lại các giá trị được hỗ trợ."
                : "Quyền sửa trang đã thay đổi. Tải lại trạng thái trang trước khi tiếp tục.",
          );
        } else {
          setTypographyPending(true);
          setFeedback(
            "Chưa xác nhận được lần lưu kiểu chữ. Thử lại đúng thao tác đã gửi.",
          );
        }
        return;
      }
      pendingTypographyRequest.current = null;
      setTypographyPending(false);
      discardTypography(elementId);
      const { fontFamily, fontSize, color, textAlign } = request.command;
      recordHistory({
        kind: "appearance",
        elementId,
        change: {
          kind: "typography",
          before: request.baseline,
          after: { fontFamily, fontSize, color, textAlign },
        },
      });
      setFeedback("Đã lưu kiểu chữ.");
      await releaseLease();
      await onSaved();
    } catch {
      setTypographyPending(true);
      setFeedback(
        "Kết nối bị gián đoạn. Có thể thử lại đúng lệnh lưu kiểu chữ.",
      );
    } finally {
      await releaseLease();
      setTypographySaving(false);
    }
  };

  const submitImageCrop = async (retry = false, reset = false) => {
    if (imageStyleSaving || imageStylePending) return;
    if (
      !retry &&
      (selected?.type !== "image" ||
        selected.locked ||
        !selectedImageCrop ||
        JSON.stringify(selectedImageCrop) === JSON.stringify(selected.crop))
    )
      return;
    if (
      saving ||
      transformSaving ||
      stateSaving ||
      imageCropSaving ||
      (!retry &&
        (pending || transformPending || statePending || imageCropPending))
    )
      return;
    const elementId = retry
      ? pendingImageCropRequest.current?.elementId
      : selected?.id;
    const crop = retry
      ? pendingImageCropRequest.current?.command.crop
      : reset
        ? null
        : selectedImageCrop;
    const command = retry
      ? pendingImageCropRequest.current?.command
      : selected
        ? {
            commandId: crypto.randomUUID(),
            expectedVersion: pageVersion,
            crop: crop ?? null,
            confirmed: true as const,
          }
        : null;
    if (!elementId || !command) return;
    const element = canvasElements.find((item) => item.id === elementId);
    if (!element || element.type !== "image") {
      setFeedback(
        "Lớp ảnh không còn khả dụng. Bản nháp được giữ để kiểm tra lại.",
      );
      return;
    }
    const before = retry
      ? pendingImageCropRequest.current?.before
      : snapshotElement(element);
    if (!before) return;
    if (!retry)
      pendingImageCropRequest.current = { elementId, command, before };
    setImageCropSaving(true);
    setFeedback("");
    const lease = new ElementEditLeaseClient(bookId, pageId, elementId);
    let renewalTimer: number | null = null;
    try {
      const acquired = await lease.acquire();
      if (acquired.kind !== "acquired") {
        setFeedback(
          acquired.kind === "busy"
            ? "Lớp ảnh đang được chỉnh sửa ở phiên khác. Bản nháp vẫn được giữ."
            : "Không thể xác nhận quyền sửa lớp ảnh. Bản nháp vẫn được giữ.",
        );
        return;
      }
      renewalTimer = window.setInterval(() => {
        void lease.renew();
      }, 5_000);
      const response = await fetch(
        `/api/photobooks/${encodeURIComponent(bookId)}/pages/${encodeURIComponent(pageId)}/elements/${encodeURIComponent(elementId)}/crop`,
        {
          method: "PATCH",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ ...command, leaseToken: lease.heldToken }),
        },
      );
      if (!response.ok) {
        if ([400, 403, 404, 409].includes(response.status)) {
          pendingImageCropRequest.current = null;
          setImageCropPending(false);
          if (response.status === 409) await onSaved();
          setFeedback(
            response.status === 409
              ? "Trang đã thay đổi ở nơi khác. Tải lại trước khi lưu khung cắt."
              : response.status === 400
                ? "Giá trị cắt ảnh không hợp lệ. Hãy chỉnh lại trong giới hạn cho phép."
                : "Quyền sửa ảnh đã thay đổi. Tải lại trạng thái trang trước khi tiếp tục.",
          );
        } else {
          setImageCropPending(true);
          setFeedback(
            "Chưa xác nhận được lần lưu khung cắt. Có thể thử lại đúng lệnh đã gửi.",
          );
        }
        return;
      }
      pendingImageCropRequest.current = null;
      setImageCropPending(false);
      setImageCropDrafts((current) => {
        const next = { ...current };
        delete next[elementId];
        return next;
      });
      const afterCrop = crop ?? { zoom: 1, x: 0, y: 0 };
      recordHistory({
        elementId,
        kind: "crop",
        before,
        after: { ...before, crop: afterCrop },
      });
      setFeedback("Đã lưu khung cắt ảnh.");
      await onSaved();
    } catch {
      setImageCropPending(true);
      setFeedback(
        "Kết nối bị gián đoạn. Có thể thử lại đúng lệnh lưu khung cắt.",
      );
    } finally {
      if (renewalTimer !== null) window.clearInterval(renewalTimer);
      await lease.release().catch(() => false);
      setImageCropSaving(false);
    }
  };

  const discardPendingEdit = async (
    kind: "layout" | "transform" | "crop" | "image-style",
  ) => {
    if (saving || transformSaving || imageCropSaving || imageStyleSaving)
      return;
    const request =
      kind === "layout"
        ? pendingRequest.current
        : kind === "transform"
          ? pendingTransformRequest.current
          : kind === "crop"
            ? pendingImageCropRequest.current
            : pendingImageStyleRequest.current;
    if (!request) return;
    if (
      !window.confirm(
        "Thao tác đã gửi có thể đã được lưu. Bỏ bản nháp đang chờ xác nhận của thao tác này và đồng bộ dữ liệu đã lưu? Các bản nháp khác sẽ tiếp tục được giữ.",
      )
    )
      return;
    const elementId = request.elementId;
    if (kind === "layout") {
      pendingRequest.current = null;
      pendingLayoutHistory.current = null;
      const remainingLayouts = { ...layouts };
      delete remainingLayouts[elementId];
      latestLayouts.current = remainingLayouts;
      setLayouts(remainingLayouts);
      setPending(false);
    } else if (kind === "transform") {
      pendingTransformRequest.current = null;
      pendingTransformHistory.current = null;
      setRotations((current) => {
        const remaining = { ...current };
        delete remaining[elementId];
        return remaining;
      });
      setTransformPending(false);
    } else if (kind === "image-style") {
      const history = pendingImageStyleRequest.current?.history;
      if (history) {
        undoHistory.current = undoHistory.current.filter(
          (entry) => entry !== history.entry,
        );
        redoHistory.current = redoHistory.current.filter(
          (entry) => entry !== history.entry,
        );
        syncHistoryAvailability();
      }
      pendingImageStyleRequest.current = null;
      setImageStyleDrafts((current) => {
        const remaining = { ...current };
        delete remaining[elementId];
        return remaining;
      });
      setSavedImageStyles((current) => {
        const remaining = { ...current };
        delete remaining[elementId];
        return remaining;
      });
      setImageStylePending(false);
    } else {
      pendingImageCropRequest.current = null;
      setImageCropDrafts((current) => {
        const remaining = { ...current };
        delete remaining[elementId];
        return remaining;
      });
      setImageCropPending(false);
    }
    setFeedback(
      "Đã bỏ bản nháp chờ xác nhận của thao tác này. Trang sẽ đồng bộ khi các bản nháp còn lại được xử lý.",
    );
    await onSaved();
  };

  const changeViewportZoom = (nextZoom: number) => {
    setViewportZoom(
      Math.max(0.5, Math.min(2, Math.round(nextZoom * 100) / 100)),
    );
  };

  const startCanvasNavigation = (event: React.PointerEvent<HTMLDivElement>) => {
    const canvas = canvasRef.current;
    if (!canvas) return;
    navigationPointers.current.set(event.pointerId, {
      x: event.clientX,
      y: event.clientY,
    });
    if (navigationPointers.current.size >= 2) {
      const drag = pointerDrag.current;
      if (drag) {
        pointerDrag.current = null;
        latestLayouts.current = {
          ...latestLayouts.current,
          [drag.elementId]: drag.layout,
        };
        setLayouts(latestLayouts.current);
        releaseDragLease(drag);
      }
      panGesture.current = null;
      const [first, second] = [...navigationPointers.current.values()];
      pinchGesture.current = {
        distance: Math.max(
          1,
          Math.hypot(second.x - first.x, second.y - first.y),
        ),
        zoom: viewportZoom,
      };
      canvas.setPointerCapture(event.pointerId);
      event.preventDefault();
      return;
    }
    if (event.target !== event.currentTarget) return;
    panGesture.current = {
      pointerId: event.pointerId,
      x: event.clientX,
      y: event.clientY,
      panX: viewportPan.x,
      panY: viewportPan.y,
    };
    canvas.setPointerCapture(event.pointerId);
    event.preventDefault();
  };

  const moveCanvasNavigation = (event: React.PointerEvent<HTMLDivElement>) => {
    if (!navigationPointers.current.has(event.pointerId)) return;
    navigationPointers.current.set(event.pointerId, {
      x: event.clientX,
      y: event.clientY,
    });
    const activePinch = pinchGesture.current;
    if (activePinch && navigationPointers.current.size >= 2) {
      const [first, second] = [...navigationPointers.current.values()];
      changeViewportZoom(
        (activePinch.zoom *
          Math.hypot(second.x - first.x, second.y - first.y)) /
          activePinch.distance,
      );
      return;
    }
    const activePan = panGesture.current;
    if (activePan?.pointerId === event.pointerId) {
      setViewportPan({
        x: activePan.panX + event.clientX - activePan.x,
        y: activePan.panY + event.clientY - activePan.y,
      });
    }
  };

  const finishCanvasNavigation = (
    event: React.PointerEvent<HTMLDivElement>,
  ) => {
    navigationPointers.current.delete(event.pointerId);
    if (navigationPointers.current.size < 2) pinchGesture.current = null;
    if (panGesture.current?.pointerId === event.pointerId)
      panGesture.current = null;
    if (navigationPointers.current.size === 1) {
      const [pointerId, point] = [...navigationPointers.current.entries()][0];
      panGesture.current = {
        pointerId,
        x: point.x,
        y: point.y,
        panX: viewportPan.x,
        panY: viewportPan.y,
      };
    }
  };

  const releaseDragLease = (drag: PointerDrag) => {
    if (drag.renewTimer !== null) window.clearInterval(drag.renewTimer);
    activeDragLeases.current.delete(drag.lease);
    void drag.lease.release().catch(() => undefined);
  };

  const stopDragAfterLeaseLoss = (drag: PointerDrag) => {
    if (pointerDrag.current !== drag) return;
    pointerDrag.current = null;
    latestLayouts.current = {
      ...latestLayouts.current,
      [drag.elementId]: drag.layout,
    };
    setLayouts(latestLayouts.current);
    setFeedback(
      "Quyền kéo lớp đã hết hiệu lực. Bản nháp trước khi kéo vẫn được giữ.",
    );
    releaseDragLease(drag);
  };

  const startPointer = (
    event: React.PointerEvent<HTMLElement>,
    element: LayoutElement,
    mode: PointerDrag["mode"],
  ) => {
    if (imageStyleSaving || imageStylePending) return;
    if (
      saving ||
      pending ||
      transformSaving ||
      transformPending ||
      stateSaving ||
      statePending ||
      textEditSaving ||
      textEditPending ||
      element.locked ||
      pointerDrag.current !== null ||
      (event.pointerType !== "touch" && event.button !== 0)
    )
      return;
    const canvas = canvasRef.current;
    if (!canvas) return;
    const layout = layouts[element.id] ?? element.layout ?? element.fallback;
    event.preventDefault();
    setSelectedId(element.id);
    const lease = new ElementEditLeaseClient(bookId, pageId, element.id);
    const drag: PointerDrag = {
      pointerId: event.pointerId,
      elementId: element.id,
      mode,
      x: event.clientX,
      y: event.clientY,
      rect: canvas.getBoundingClientRect(),
      layout,
      moved: false,
      lease,
      ready: false,
      acquiring: false,
      captureTarget: event.currentTarget,
      renewTimer: null,
      lastX: event.clientX,
      lastY: event.clientY,
      finished: false,
    };
    pointerDrag.current = drag;
    activeDragLeases.current.add(lease);
    drag.captureTarget.setPointerCapture(event.pointerId);
  };

  const acquireDragLease = (drag: PointerDrag) => {
    drag.acquiring = true;
    void drag.lease
      .acquire()
      .then((result) => {
        if (pointerDrag.current !== drag) {
          releaseDragLease(drag);
          return;
        }
        if (result.kind !== "acquired") {
          pointerDrag.current = null;
          releaseDragLease(drag);
          if (drag.captureTarget.hasPointerCapture(drag.pointerId))
            drag.captureTarget.releasePointerCapture(drag.pointerId);
          setFeedback(
            result.kind === "busy"
              ? "Lớp này đang được chỉnh sửa ở phiên khác. Hãy thử lại sau."
              : "Không thể lấy quyền kéo lớp. Hãy kiểm tra quyền và kết nối rồi thử lại.",
          );
          return;
        }
        drag.ready = true;
        drag.renewTimer = window.setInterval(() => {
          void drag.lease
            .renew()
            .then((renewed) => {
              if (!renewed) stopDragAfterLeaseLoss(drag);
            })
            .catch(() => stopDragAfterLeaseLoss(drag));
        }, 5_000);
        applyPointerPosition(drag, drag.lastX, drag.lastY);
        if (drag.finished) commitPointerDrag(drag);
      })
      .catch(() => {
        if (pointerDrag.current === drag) {
          pointerDrag.current = null;
          setFeedback("Không thể kết nối để lấy quyền kéo lớp. Hãy thử lại.");
        }
        releaseDragLease(drag);
      });
  };

  const applyPointerPosition = (drag: PointerDrag, x: number, y: number) => {
    const deltaX = (x - drag.x) / drag.rect.width;
    const deltaY = (y - drag.y) / drag.rect.height;
    if (!drag.moved && Math.hypot(x - drag.x, y - drag.y) < 3) return;
    drag.moved = true;
    const next =
      drag.mode === "move"
        ? {
            ...drag.layout,
            x: Math.max(-1, Math.min(2, drag.layout.x + deltaX)),
            y: Math.max(-1, Math.min(2, drag.layout.y + deltaY)),
          }
        : {
            ...drag.layout,
            width: Math.max(0.02, Math.min(2, drag.layout.width + deltaX)),
            height: Math.max(0.02, Math.min(2, drag.layout.height + deltaY)),
          };
    latestLayouts.current = {
      ...latestLayouts.current,
      [drag.elementId]: next,
    };
    setLayouts(latestLayouts.current);
  };

  const movePointer = (event: React.PointerEvent<HTMLDivElement>) => {
    const drag = pointerDrag.current;
    if (!drag || event.pointerId !== drag.pointerId || drag.finished) return;
    drag.lastX = event.clientX;
    drag.lastY = event.clientY;
    if (
      !drag.ready &&
      !drag.acquiring &&
      Math.hypot(drag.lastX - drag.x, drag.lastY - drag.y) >= 3
    )
      acquireDragLease(drag);
    if (drag.ready) applyPointerPosition(drag, drag.lastX, drag.lastY);
  };

  const commitPointerDrag = (drag: PointerDrag) => {
    if (pointerDrag.current !== drag) return;
    pointerDrag.current = null;
    if (!drag.moved) {
      releaseDragLease(drag);
      return;
    }
    const element = canvasElements.find((item) => item.id === drag.elementId);
    const layout = latestLayouts.current[drag.elementId] ?? drag.layout;
    if (element && validLayout(layout)) {
      void submitLayout(
        element,
        layout,
        false,
        pageVersion,
        true,
        drag.lease,
      ).finally(() => releaseDragLease(drag));
    } else {
      releaseDragLease(drag);
    }
  };

  const finishPointer = (event: React.PointerEvent<HTMLDivElement>) => {
    const drag = pointerDrag.current;
    if (!drag || event.pointerId !== drag.pointerId) return;
    drag.lastX = event.clientX;
    drag.lastY = event.clientY;
    drag.finished = true;
    if (
      !drag.acquiring &&
      !drag.ready &&
      Math.hypot(drag.lastX - drag.x, drag.lastY - drag.y) >= 3
    )
      acquireDragLease(drag);
    if (!drag.acquiring && !drag.ready) {
      pointerDrag.current = null;
      releaseDragLease(drag);
      return;
    }
    if (drag.ready) {
      applyPointerPosition(drag, drag.lastX, drag.lastY);
      commitPointerDrag(drag);
    }
  };

  const cancelPointer = (event: React.PointerEvent<HTMLDivElement>) => {
    const drag = pointerDrag.current;
    if (!drag || event.pointerId !== drag.pointerId) return;
    pointerDrag.current = null;
    latestLayouts.current = {
      ...latestLayouts.current,
      [drag.elementId]: drag.layout,
    };
    setLayouts(latestLayouts.current);
    releaseDragLease(drag);
  };

  const changeSelected = (field: keyof Layout, value: string) => {
    if (!selected || !selectedLayout) return;
    const numeric = Number(value);
    if (!Number.isFinite(numeric)) return;
    const nextLayout = { ...selectedLayout, [field]: numeric / 100 };
    const baseline = selected.layout ?? selected.fallback;
    const next = { ...latestLayouts.current };
    if (
      nextLayout.x === baseline.x &&
      nextLayout.y === baseline.y &&
      nextLayout.width === baseline.width &&
      nextLayout.height === baseline.height
    ) {
      delete next[selected.id];
    } else {
      next[selected.id] = nextLayout;
    }
    latestLayouts.current = next;
    setLayouts(next);
  };

  return (
    <section
      className={styles.section}
      aria-labelledby={`advanced-layout-${pageId}`}
    >
      <h2 id={`advanced-layout-${pageId}`}>
        {simple ? "Chỉnh sửa theo mẫu" : "Bố cục nâng cao"}
      </h2>
      <div className={styles.historyActions}>
        <button
          type="button"
          disabled={editorDirty}
          onClick={() => {
            setSelectedId(null);
            setMobileToolsOpen(false);
            setFeedback("");
            onModeChange(!simple);
          }}
        >
          {simple ? "Mở bố cục nâng cao" : "Chỉnh sửa theo mẫu"}
        </button>
      </div>
      {pendingSlot && (
        <div className={styles.historyActions}>
          <button
            type="button"
            disabled={slotSaving}
            onClick={() => void changeSlotPhoto(pendingSlot)}
          >
            Thử lại đúng lệnh đổi ảnh
          </button>
          <button
            type="button"
            disabled={slotSaving}
            onClick={() => {
              if (
                !window.confirm(
                  "Ảnh có thể đã được lưu. Bỏ lệnh chờ và đồng bộ trang?",
                )
              )
                return;
              if (pendingSlot.direction !== "replace") {
                const stack =
                  pendingSlot.direction === "undo" ? undoHistory : redoHistory;
                stack.current = stack.current.filter(
                  (item) =>
                    item.kind !== "slot-photo" ||
                    item.commandId !== pendingSlot.reverseCommandId,
                );
                syncHistoryAvailability();
              }
              setPendingSlot(null);
              void onSaved();
            }}
          >
            Bỏ lệnh chờ đổi ảnh
          </button>
        </div>
      )}
      {!simple && (
        <>
          <p className={styles.help}>
            Chọn chữ, ảnh hoặc sticker để di chuyển bằng cách kéo. Kéo nút ở góc
            để đổi kích thước; vị trí có thể tràn khỏi mép trang.
          </p>

          <CanvasCopyControls
            bookId={bookId}
            pageId={pageId}
            elements={elements}
            selectedId={selectedId}
            clipboard={clipboard}
            onClipboardChange={onClipboardChange}
            disabled={editorDirty}
            onBusyChange={setCopyBusy}
            onSaved={onSaved}
            onInserted={(elementId, commandId, copiedElement) => {
              const snapshot = snapshotElement(copiedElement);
              recordHistory({
                elementId,
                kind: "copy",
                before: snapshot,
                after: snapshot,
                copyCommandId: commandId,
                copyHistoryVersion: 1,
              });
              setSelectedId(elementId);
            }}
          />
        </>
      )}
      {copyHistoryPending && (
        <>
          <button
            type="button"
            disabled={saving}
            onClick={() => void applyCopyHistory()}
          >
            Thử lại đúng lệnh lịch sử bản sao
          </button>
          <button
            type="button"
            disabled={saving}
            onClick={() => {
              if (
                !window.confirm(
                  "Kết quả lưu có thể đã được áp dụng. Bỏ lịch sử đang chờ và đồng bộ trang?",
                )
              )
                return;
              const entry = pendingCopyHistory.current?.entry;
              undoHistory.current = undoHistory.current.filter(
                (item) => item !== entry,
              );
              redoHistory.current = redoHistory.current.filter(
                (item) => item !== entry,
              );
              pendingCopyHistory.current = null;
              setCopyHistoryPending(false);
              syncHistoryAvailability();
              void onSaved();
            }}
          >
            Bỏ lịch sử đang chờ và đồng bộ
          </button>
        </>
      )}
      {layerPending && (
        <>
          <button
            type="button"
            disabled={saving}
            onClick={() => {
              if (pendingLayer.current)
                void submitLayerRequest(pendingLayer.current);
            }}
          >
            Thử lại đúng lệnh thay đổi lớp
          </button>
          <button
            type="button"
            disabled={saving}
            onClick={() => {
              if (
                !window.confirm(
                  "Thay đổi có thể đã được lưu. Bỏ lệnh đang chờ và đồng bộ trang?",
                )
              )
                return;
              const request = pendingLayer.current;
              if (!request) return;
              if (request.direction !== "delete") {
                const stack =
                  request.direction === "undo" ? undoHistory : redoHistory;
                stack.current = stack.current.filter(
                  (item) => item !== request.entry,
                );
              }
              pendingLayer.current = null;
              setLayerPending(false);
              syncHistoryAvailability();
              void onSaved();
            }}
          >
            Bỏ lệnh thay đổi lớp đang chờ
          </button>
        </>
      )}
      {appearancePending && (
        <>
          <button
            type="button"
            disabled={saving}
            onClick={() => {
              const request = pendingAppearance.current;
              if (request)
                void applyAppearance(request.entry, request.direction);
            }}
          >
            Thử lại đúng lệnh lịch sử kiểu và nền
          </button>
          <button
            type="button"
            disabled={saving}
            onClick={() => {
              if (
                !window.confirm(
                  "Lệnh có thể đã được lưu. Bỏ thao tác đang chờ và đồng bộ trang?",
                )
              )
                return;
              const request = pendingAppearance.current;
              if (!request) return;
              const stack =
                request.direction === "undo" ? undoHistory : redoHistory;
              stack.current = stack.current.filter(
                (item) => item !== request.entry,
              );
              pendingAppearance.current = null;
              setAppearancePending(false);
              syncHistoryAvailability();
              void onSaved();
            }}
          >
            Bỏ lệnh lịch sử kiểu và nền đang chờ
          </button>
        </>
      )}
      <div
        inert={
          pendingSlot !== null ||
          slotSaving ||
          copyBusy ||
          copyHistoryPending ||
          appearancePending ||
          appearanceBusy ||
          layerBusy ||
          layerPending
        }
        style={{ display: "contents" }}
      >
        <div
          className={styles.historyActions}
          role="group"
          aria-label="Lịch sử Canvas"
        >
          <button
            type="button"
            aria-label="Hoàn tác Canvas"
            onClick={() => void applyHistory("undo")}
            disabled={
              !allowsHistory(historyAvailability.undo) ||
              editorBusy ||
              saving ||
              pending ||
              transformSaving ||
              transformPending ||
              stateSaving ||
              statePending ||
              stickerSaving ||
              stickerPending ||
              textElementSaving ||
              textElementPending ||
              textEditSaving ||
              textEditPending
            }
          >
            Hoàn tác
          </button>
          <button
            type="button"
            aria-label="Làm lại Canvas"
            onClick={() => void applyHistory("redo")}
            disabled={
              !allowsHistory(historyAvailability.redo) ||
              editorBusy ||
              saving ||
              pending ||
              transformSaving ||
              transformPending ||
              stateSaving ||
              statePending ||
              stickerSaving ||
              stickerPending ||
              textElementSaving ||
              textElementPending ||
              textEditSaving ||
              textEditPending
            }
          >
            Làm lại
          </button>
        </div>
        {simple && (
          <>
            <SimpleSlots
              slots={slots}
              selectedId={selectedId}
              disabled={editorDirty}
              onSelect={setSelectedId}
              orientation={orientation}
              background={background}
              elements={elements.map((value) =>
                canvasTextId &&
                isElement(value) &&
                value.id === canvasTextId &&
                liveText?.value !== undefined
                  ? { ...value, text: liveText.value }
                  : value,
              )}
            />
            {selectedSlot?.kind === "photo" && (
              <PhotobookPageMedia
                key={selectedSlot.id}
                bookId={bookId}
                pageId={pageId}
                pageVersion={pageVersion}
                elements={elements}
                canEdit={!editorDirty}
                onPlaced={onSaved}
                slot={{
                  label: selectedSlot.label,
                  onChoose: (mediaId, variantId) =>
                    changeSlotPhoto({
                      direction: "replace",
                      commandId: crypto.randomUUID(),
                      elementId: selectedSlot.id,
                      mediaId,
                      variantId,
                      expectedVersion: pageVersion,
                    }),
                }}
              />
            )}
          </>
        )}
        <div className={styles.mobileTools} style={advancedOnly}>
          <button
            ref={mobileToolsToggleRef}
            type="button"
            className={styles.mobileToolsToggle}
            aria-controls={`advanced-tools-${pageId}`}
            aria-expanded={mobileToolsOpen}
            onClick={() => setMobileToolsOpen((open) => !open)}
            onKeyDown={(event) => {
              if (event.key === "Escape" && mobileToolsOpen) {
                setMobileToolsOpen(false);
                mobileToolsToggleRef.current?.focus();
              }
            }}
          >
            {mobileToolsOpen ? "Đóng công cụ" : "Công cụ chỉnh sửa"}
          </button>
          <div
            id={`advanced-tools-${pageId}`}
            className={`${styles.mobileToolsContent} ${mobileToolsOpen ? styles.mobileToolsContentOpen : ""}`}
            role="region"
            aria-label="Công cụ tạo nội dung"
            onKeyDown={(event) => {
              if (event.key === "Escape" && mobileToolsOpen) {
                setMobileToolsOpen(false);
                mobileToolsToggleRef.current?.focus();
              }
            }}
          >
            <div className={styles.mobileToolsHeader}>
              <h3>Công cụ chỉnh sửa</h3>
              <button
                type="button"
                className={styles.mobileToolsClose}
                onClick={() => {
                  setMobileToolsOpen(false);
                  mobileToolsToggleRef.current?.focus();
                }}
              >
                Đóng
              </button>
            </div>

            <div
              className={styles.stickerLibrary}
              role="group"
              aria-label={
                selected?.type === "sticker"
                  ? "Thay sticker đang chọn"
                  : "Thư viện sticker cơ bản"
              }
            >
              <h3>
                {selected?.type === "sticker"
                  ? "Thay sticker đang chọn"
                  : "Sticker cơ bản"}
              </h3>
              {selected?.type === "sticker" && (
                <p>
                  Vị trí, kích thước và thứ tự lớp của sticker được giữ nguyên.
                </p>
              )}
              <div className={styles.stickerChoices}>
                {STICKERS.map((sticker) => (
                  <button
                    type="button"
                    key={sticker.emoji}
                    aria-label={`${selected?.type === "sticker" ? "Thay sticker đang chọn bằng" : "Thêm sticker"} ${sticker.label}`}
                    onClick={() => void submitSticker(sticker.emoji)}
                    disabled={
                      saving ||
                      transformSaving ||
                      stateSaving ||
                      stickerSaving ||
                      textElementSaving ||
                      textEditSaving ||
                      pending ||
                      transformPending ||
                      statePending ||
                      stickerPending ||
                      textElementPending ||
                      textEditPending
                    }
                  >
                    <span aria-hidden="true">{sticker.emoji}</span>
                    <span>{sticker.label}</span>
                  </button>
                ))}
              </div>
            </div>
            <div
              className={styles.stickerLibrary}
              role="group"
              aria-label="Thư viện hình cơ bản"
            >
              <h3>Hình cơ bản</h3>
              <div className={styles.controls}>
                <label>
                  Màu nền
                  <input
                    aria-label="Màu nền hình mới"
                    type="color"
                    value={newShapeStyle.fillColor}
                    onChange={(event) =>
                      setNewShapeStyle((current) => ({
                        ...current,
                        fillColor: event.target.value,
                      }))
                    }
                  />
                </label>
                <label>
                  Màu viền
                  <input
                    aria-label="Màu viền hình mới"
                    type="color"
                    value={newShapeStyle.borderColor}
                    onChange={(event) =>
                      setNewShapeStyle((current) => ({
                        ...current,
                        borderColor: event.target.value,
                      }))
                    }
                  />
                </label>
                <label>
                  Độ dày viền
                  <input
                    aria-label="Độ dày viền hình mới"
                    type="number"
                    min={0}
                    max={24}
                    step={1}
                    value={newShapeStyle.borderWidth}
                    onChange={(event) =>
                      setNewShapeStyle((current) => ({
                        ...current,
                        borderWidth: Number(event.target.value),
                      }))
                    }
                  />
                </label>
                <label>
                  Độ mờ (%)
                  <input
                    aria-label="Độ mờ hình mới"
                    type="range"
                    min={0}
                    max={100}
                    value={Math.round(newShapeStyle.opacity * 100)}
                    onChange={(event) =>
                      setNewShapeStyle((current) => ({
                        ...current,
                        opacity: Number(event.target.value) / 100,
                      }))
                    }
                  />
                </label>
              </div>
              <div className={styles.stickerChoices}>
                <button
                  type="button"
                  onClick={() => void submitShape("rectangle")}
                  disabled={
                    shapeSaving ||
                    shapePending ||
                    saving ||
                    pending ||
                    stateSaving ||
                    statePending
                  }
                >
                  Thêm hình chữ nhật
                </button>
                <button
                  type="button"
                  onClick={() => void submitShape("ellipse")}
                  disabled={
                    shapeSaving ||
                    shapePending ||
                    saving ||
                    pending ||
                    stateSaving ||
                    statePending
                  }
                >
                  Thêm hình elip
                </button>
              </div>
            </div>
            <div
              className={styles.stickerLibrary}
              role="group"
              aria-label="Thêm văn bản tự do"
            >
              <label>
                Nội dung văn bản mới
                <textarea
                  value={newText}
                  onChange={(event) => setNewText(event.target.value)}
                  disabled={
                    textElementSaving ||
                    textElementPending ||
                    textEditSaving ||
                    textEditPending
                  }
                />
              </label>
              <button
                type="button"
                onClick={() => void submitTextElement()}
                disabled={
                  saving ||
                  transformSaving ||
                  stateSaving ||
                  stickerSaving ||
                  textElementSaving ||
                  textEditSaving ||
                  pending ||
                  transformPending ||
                  statePending ||
                  stickerPending ||
                  textElementPending ||
                  textEditPending
                }
              >
                {textElementSaving ? "Đang thêm văn bản…" : "Thêm văn bản"}
              </button>
            </div>
            <div
              className={styles.stickerLibrary}
              role="group"
              aria-label="Nền trang"
            >
              <label>
                Màu nền trang
                <input
                  type="color"
                  value={backgroundDraftColor}
                  aria-label="Chọn màu nền trang"
                  disabled={backgroundSaving}
                  onChange={(event) => {
                    const color = event.target.value.toUpperCase();
                    setBackgroundSelection({
                      version: pageVersion,
                      background:
                        backgroundDraft?.type === "pattern"
                          ? { ...backgroundDraft, color }
                          : { type: "background", color },
                    });
                  }}
                />
              </label>
              <button
                type="button"
                onClick={() => void submitBackground(backgroundDraft)}
                disabled={
                  backgroundSaving || backgroundPending || !backgroundDraft
                }
              >
                {backgroundSaving ? "Đang lưu nền…" : "Lưu nền trang"}
              </button>
              <div role="group" aria-label="Mẫu nền trang">
                {(
                  [
                    ["dots", "Chấm"],
                    ["grid", "Lưới"],
                    ["stripes", "Sọc"],
                  ] as const
                ).map(([pattern, label]) => (
                  <button
                    type="button"
                    key={pattern}
                    aria-pressed={
                      backgroundDraft?.type === "pattern" &&
                      backgroundDraft.pattern === pattern
                    }
                    onClick={() =>
                      setBackgroundSelection({
                        version: pageVersion,
                        background: {
                          type: "pattern",
                          pattern,
                          color: backgroundDraftColor,
                          backgroundColor: "#FFFDF8",
                        },
                      })
                    }
                    disabled={backgroundSaving}
                  >
                    Nền {label.toLowerCase()}
                  </button>
                ))}
              </div>
              {!simple &&
                selected?.type === "image" &&
                typeof selected.mediaId === "string" && (
                  <button
                    type="button"
                    onClick={() =>
                      setBackgroundSelection({
                        version: pageVersion,
                        background: {
                          type: "image",
                          mediaId: selected.mediaId!,
                        },
                      })
                    }
                    disabled={backgroundSaving}
                  >
                    Dùng ảnh đang chọn làm nền
                  </button>
                )}
              <button
                type="button"
                onClick={() => void submitBackground(null)}
                disabled={
                  backgroundSaving || backgroundPending || !backgroundDraft
                }
              >
                Xóa nền tùy chỉnh
              </button>
              {backgroundPending && (
                <button
                  type="button"
                  onClick={() => void submitBackground(null, true)}
                  disabled={backgroundSaving}
                >
                  Thử lại lệnh lưu nền
                </button>
              )}
            </div>
          </div>
        </div>
        <div
          className={styles.canvasNavigation}
          style={advancedOnly}
          role="group"
          aria-label="Điều hướng Canvas"
        >
          <button
            type="button"
            aria-label="Thu nhỏ Canvas"
            onClick={() => changeViewportZoom(viewportZoom - 0.1)}
            disabled={viewportZoom <= 0.5}
          >
            −
          </button>
          <output aria-live="polite" aria-label="Mức thu phóng Canvas">
            {Math.round(viewportZoom * 100)}%
          </output>
          <button
            type="button"
            aria-label="Phóng to Canvas"
            onClick={() => changeViewportZoom(viewportZoom + 0.1)}
            disabled={viewportZoom >= 2}
          >
            +
          </button>
          <button
            type="button"
            aria-label="Vừa trang Canvas"
            onClick={() => {
              setViewportZoom(1);
              setViewportPan({ x: 0, y: 0 });
            }}
          >
            Vừa trang
          </button>
        </div>
        <div className={styles.canvasViewport} style={advancedOnly}>
          <div
            ref={canvasRef}
            className={`${styles.canvas} ${orientation === "landscape" ? styles.landscape : styles.portrait}`}
            aria-label="Canvas bố cục trang"
            style={{
              ...photobookBackgroundStyle(backgroundDraft),
              transform: `translate(${viewportPan.x}px, ${viewportPan.y}px) scale(${viewportZoom})`,
            }}
            onPointerDown={startCanvasNavigation}
            onPointerMove={(event) => {
              movePointer(event);
              moveCanvasNavigation(event);
            }}
            onPointerUp={(event) => {
              finishPointer(event);
              finishCanvasNavigation(event);
            }}
            onPointerCancel={(event) => {
              cancelPointer(event);
              finishCanvasNavigation(event);
            }}
          >
            {visibleElements.map((element) => {
              const layout =
                layouts[element.id] ?? element.layout ?? element.fallback;
              const active = selectedId === element.id;
              return (
                <div
                  key={element.id}
                  className={`${styles.element} ${active ? styles.selected : ""}`}
                  style={{
                    left: `${layout.x * 100}%`,
                    top: `${layout.y * 100}%`,
                    width: `${layout.width * 100}%`,
                    height: `${layout.height * 100}%`,
                    transform: `rotate(${rotations[element.id] ?? element.rotation}deg)`,
                    transformOrigin: "center",
                    zIndex: element.layerOrder + 1,
                  }}
                  data-element-id={element.id}
                  data-element-type={element.type}
                  aria-label={
                    element.type === "text"
                      ? `Văn bản: ${element.text}`
                      : element.type === "sticker"
                        ? `Sticker: ${STICKERS.find((sticker) => sticker.emoji === element.emoji)?.label ?? element.emoji}`
                        : element.type === "shape"
                          ? `Hình ${element.shape === "ellipse" ? "elip" : "chữ nhật"}`
                          : "Ảnh trong bố cục"
                  }
                  onFocus={() => setSelectedId(element.id)}
                  onPointerDown={(event) =>
                    startPointer(event, element, "move")
                  }
                >
                  {element.type === "text" ? (
                    <span
                      className={styles.textElement}
                      style={
                        typographyDrafts[element.id]?.value ??
                        element.typography
                      }
                    >
                      {element.id === canvasTextId
                        ? (liveText?.value ?? element.text)
                        : element.text}
                    </span>
                  ) : element.type === "sticker" ? (
                    <span
                      className={styles.sticker}
                      role="img"
                      aria-label={`Sticker ${element.emoji}`}
                    >
                      {element.emoji}
                    </span>
                  ) : element.type === "shape" ? (
                    <span
                      className={`${styles.shape} ${element.shape === "ellipse" ? styles.ellipse : ""}`}
                      data-shape-kind={element.shape}
                      style={{
                        backgroundColor: element.fillColor,
                        borderColor: element.borderColor,
                        borderWidth: `${element.borderWidth}px`,
                        opacity: element.opacity,
                      }}
                    />
                  ) : (
                    <span
                      className={styles.imageFrame}
                      data-image-frame
                      style={photobookImageFrameStyle(
                        imageStyleDrafts[element.id] ??
                          canonicalImageStyle(element),
                      )}
                    >
                      <Image
                        src={
                          element.variantId
                            ? `/api/media/variants/${encodeURIComponent(element.variantId)}`
                            : `/api/media/preview/${encodeURIComponent(element.mediaId ?? "")}`
                        }
                        alt=""
                        fill
                        unoptimized
                        draggable={false}
                        style={photobookImageCropStyle(
                          imageCropDrafts[element.id] ?? element.crop,
                        )}
                      />
                    </span>
                  )}
                  {active && (
                    <button
                      type="button"
                      className={styles.resizeHandle}
                      aria-label="Đổi kích thước phần tử đã chọn"
                      onPointerDown={(event) => {
                        event.stopPropagation();
                        startPointer(event, element, "resize");
                      }}
                      onClick={(event) => event.stopPropagation()}
                    />
                  )}
                </div>
              );
            })}
          </div>
        </div>
        <div
          className={styles.layers}
          style={advancedOnly}
          role="group"
          aria-label="Các lớp trên trang"
        >
          <h3>Các lớp trên trang</h3>
          {[...canvasElements].reverse().map((element) => (
            <div
              className={styles.layerRow}
              key={element.id}
              role="group"
              aria-label={`Lớp ${element.type === "text" ? "văn bản" : element.type === "sticker" ? "sticker" : element.type === "shape" ? "hình" : "Ảnh"}`}
              data-element-id={element.id}
            >
              <button
                type="button"
                aria-pressed={selectedId === element.id}
                onClick={() => setSelectedId(element.id)}
                disabled={
                  saving || transformSaving || stateSaving || statePending
                }
              >
                {element.type === "text"
                  ? element.text || "Văn bản"
                  : element.type === "sticker"
                    ? `Sticker · ${STICKERS.find((sticker) => sticker.emoji === element.emoji)?.label ?? element.emoji}`
                    : element.type === "shape"
                      ? `Hình · ${element.shape === "ellipse" ? "elip" : "chữ nhật"}`
                      : "Ảnh"}
                {element.hidden ? " · Đang ẩn" : ""}
                {element.locked ? " · Đã khóa" : ""}
              </button>
              <div className={styles.layerActions}>
                {element.type !== "image" && (
                  <button
                    type="button"
                    aria-label="Xóa lớp Canvas"
                    onClick={() => void deleteCanvasElement(element)}
                    disabled={
                      saving ||
                      element.locked ||
                      (element.type === "text" &&
                        elements.some(
                          (value) =>
                            isElement(value) &&
                            value.id === element.id &&
                            value.role !== "canvas",
                        ))
                    }
                  >
                    Xóa
                  </button>
                )}
                <button
                  type="button"
                  aria-label={element.hidden ? "Hiện lớp" : "Ẩn lớp"}
                  onClick={() =>
                    void submitElementState(
                      element,
                      !element.hidden,
                      element.locked,
                    )
                  }
                  disabled={
                    saving ||
                    transformSaving ||
                    stateSaving ||
                    statePending ||
                    pending ||
                    transformPending
                  }
                >
                  {element.hidden ? "Hiện" : "Ẩn"}
                </button>
                <button
                  type="button"
                  aria-label={element.locked ? "Mở khóa lớp" : "Khóa lớp"}
                  onClick={() =>
                    void submitElementState(
                      element,
                      element.hidden,
                      !element.locked,
                    )
                  }
                  disabled={
                    saving ||
                    transformSaving ||
                    stateSaving ||
                    statePending ||
                    pending ||
                    transformPending
                  }
                >
                  {element.locked ? "Mở khóa" : "Khóa"}
                </button>
              </div>
            </div>
          ))}
        </div>
        {canvasTextId && selected && (
          <fieldset
            className={styles.controls}
            disabled={saving || transformSaving || stateSaving}
          >
            <legend>Chỉnh sửa nội dung văn bản</legend>
            <label>
              Nội dung lớp văn bản
              <textarea
                rows={4}
                value={liveText?.value ?? selected.text ?? ""}
                readOnly={!liveText?.ready}
                onBlur={() => liveText?.history?.stopCapturing()}
                onChange={(event) => liveText?.change(event.target.value)}
              />
            </label>
            <p
              role="status"
              data-canvas-text-status={
                textEditPending
                  ? "error"
                  : textEditSaving
                    ? "saving"
                    : liveText?.ready
                      ? "saved"
                      : "connecting"
              }
            >
              {textEditPending
                ? "Chưa xác nhận được thay đổi."
                : liveText?.denied
                  ? "Không thể sửa lớp này. Hãy tải lại trang."
                  : liveText?.offline
                    ? "Đã mất kết nối. Bản nháp được giữ trên thiết bị này."
                    : textEditSaving
                      ? "Đang lưu văn bản…"
                      : liveText?.ready
                        ? "Đã lưu văn bản."
                        : "Đang đồng bộ văn bản…"}
            </p>
            <button
              type="button"
              disabled={!liveText?.ready || !liveText.history?.canUndo()}
              onClick={() => liveText?.history?.undo()}
            >
              Hoàn tác chữ của tôi
            </button>
            <button
              type="button"
              disabled={!liveText?.ready || !liveText.history?.canRedo()}
              onClick={() => liveText?.history?.redo()}
            >
              Làm lại chữ của tôi
            </button>
          </fieldset>
        )}
        {!simple && selected?.type === "image" && (
          <fieldset
            className={styles.controls}
            disabled={editorBusy || selected.locked}
          >
            <legend>Kiểu ảnh</legend>
            <label>
              Độ mờ ảnh (%)
              <input
                type="range"
                min={0}
                max={100}
                step={1}
                value={Math.round(selectedImageStyle.opacity * 100)}
                onChange={(event) =>
                  setImageStyleDrafts((current) => ({
                    ...current,
                    [selected.id]: {
                      ...selectedImageStyle,
                      opacity: Number(event.target.value) / 100,
                    },
                  }))
                }
              />
              <output>{Math.round(selectedImageStyle.opacity * 100)}%</output>
            </label>
            <label>
              Màu viền ảnh
              <input
                type="color"
                value={selectedImageStyle.borderColor}
                onChange={(event) =>
                  setImageStyleDrafts((current) => ({
                    ...current,
                    [selected.id]: {
                      ...selectedImageStyle,
                      borderColor: event.target.value.toUpperCase(),
                    },
                  }))
                }
              />
            </label>
            <label>
              Độ dày viền ảnh (px)
              <input
                type="number"
                min={0}
                max={24}
                step={1}
                value={selectedImageStyle.borderWidth}
                onChange={(event) =>
                  setImageStyleDrafts((current) => ({
                    ...current,
                    [selected.id]: {
                      ...selectedImageStyle,
                      borderWidth: Number(event.target.value),
                    },
                  }))
                }
              />
            </label>
            <button
              type="button"
              onClick={() => void submitImageStyle()}
              disabled={
                JSON.stringify(selectedImageStyle) ===
                JSON.stringify(canonicalImageStyle(selected))
              }
            >
              {imageStyleSaving ? "Đang lưu kiểu ảnh…" : "Lưu kiểu ảnh"}
            </button>
            <button
              type="button"
              onClick={() =>
                setImageStyleDrafts((current) => {
                  const next = { ...current };
                  delete next[selected.id];
                  return next;
                })
              }
              disabled={imageStyleDrafts[selected.id] === undefined}
            >
              Bỏ chỉnh sửa kiểu ảnh
            </button>
          </fieldset>
        )}
        {!simple && selected?.type === "image" && selectedImageCrop && (
          <fieldset
            className={styles.controls}
            disabled={
              saving ||
              pending ||
              transformSaving ||
              transformPending ||
              stateSaving ||
              statePending ||
              imageCropSaving ||
              selected.locked
            }
          >
            <legend>Cắt ảnh trong khung</legend>
            <p className={styles.help}>
              Chỉ thay đổi cách ảnh được căn trong trang sách; ảnh gốc và biến
              thể M02 không bị sửa.
            </p>
            <label>
              Thu phóng (%)
              <input
                type="range"
                min={100}
                max={300}
                step={10}
                value={Math.round(selectedImageCrop.zoom * 100)}
                onChange={(event) =>
                  setImageCropDrafts((current) => ({
                    ...current,
                    [selected.id]: {
                      ...selectedImageCrop,
                      zoom: Number(event.target.value) / 100,
                    },
                  }))
                }
              />
              <output>{Math.round(selectedImageCrop.zoom * 100)}%</output>
            </label>
            <label>
              Căn ngang
              <input
                type="range"
                min={-100}
                max={100}
                step={1}
                value={Math.round(selectedImageCrop.x * 100)}
                onChange={(event) =>
                  setImageCropDrafts((current) => ({
                    ...current,
                    [selected.id]: {
                      ...selectedImageCrop,
                      x: Number(event.target.value) / 100,
                    },
                  }))
                }
              />
            </label>
            <label>
              Căn dọc
              <input
                type="range"
                min={-100}
                max={100}
                step={1}
                value={Math.round(selectedImageCrop.y * 100)}
                onChange={(event) =>
                  setImageCropDrafts((current) => ({
                    ...current,
                    [selected.id]: {
                      ...selectedImageCrop,
                      y: Number(event.target.value) / 100,
                    },
                  }))
                }
              />
            </label>
            <button
              type="button"
              onClick={() => void submitImageCrop()}
              disabled={
                imageCropSaving ||
                imageCropPending ||
                JSON.stringify(selectedImageCrop) ===
                  JSON.stringify(selected.crop)
              }
            >
              {imageCropSaving ? "Đang lưu khung cắt…" : "Lưu khung cắt"}
            </button>
            <button
              type="button"
              onClick={() => void submitImageCrop(false, true)}
              disabled={
                imageCropSaving ||
                imageCropPending ||
                JSON.stringify(selected.crop) ===
                  JSON.stringify({ zoom: 1, x: 0, y: 0 })
              }
            >
              Đặt lại khung cắt
            </button>
            {imageCropPending && (
              <button
                type="button"
                onClick={() => void submitImageCrop(true)}
                disabled={imageCropSaving}
              >
                Thử lại đúng lệnh lưu
              </button>
            )}
          </fieldset>
        )}
        {!simple && selected?.type === "shape" && (
          <fieldset
            className={styles.controls}
            disabled={
              saving ||
              transformSaving ||
              stateSaving ||
              shapeSaving ||
              shapeStyleSaving ||
              selected.locked
            }
          >
            <legend>Kiểu hình đã chọn</legend>
            <label>
              Màu nền
              <input
                aria-label="Màu nền hình đã chọn"
                type="color"
                value={selectedShapeStyle.fillColor}
                onChange={(event) =>
                  setShapeStyleDrafts((current) => ({
                    ...current,
                    [selected.id]: {
                      ...selectedShapeStyle,
                      fillColor: event.target.value,
                    },
                  }))
                }
              />
            </label>
            <label>
              Màu viền
              <input
                aria-label="Màu viền hình đã chọn"
                type="color"
                value={selectedShapeStyle.borderColor}
                onChange={(event) =>
                  setShapeStyleDrafts((current) => ({
                    ...current,
                    [selected.id]: {
                      ...selectedShapeStyle,
                      borderColor: event.target.value,
                    },
                  }))
                }
              />
            </label>
            <label>
              Độ dày viền
              <input
                aria-label="Độ dày viền hình đã chọn"
                type="number"
                min={0}
                max={24}
                step={1}
                value={selectedShapeStyle.borderWidth}
                onChange={(event) =>
                  setShapeStyleDrafts((current) => ({
                    ...current,
                    [selected.id]: {
                      ...selectedShapeStyle,
                      borderWidth: Number(event.target.value),
                    },
                  }))
                }
              />
            </label>
            <label>
              Độ mờ (%)
              <input
                aria-label="Độ mờ hình đã chọn"
                type="range"
                min={0}
                max={100}
                value={Math.round(selectedShapeStyle.opacity * 100)}
                onChange={(event) =>
                  setShapeStyleDrafts((current) => ({
                    ...current,
                    [selected.id]: {
                      ...selectedShapeStyle,
                      opacity: Number(event.target.value) / 100,
                    },
                  }))
                }
              />
            </label>
            <button
              type="button"
              onClick={() => void submitShapeStyle()}
              disabled={
                JSON.stringify(selectedShapeStyle) ===
                  JSON.stringify({
                    fillColor: selected.fillColor,
                    borderColor: selected.borderColor,
                    borderWidth: selected.borderWidth,
                    opacity: selected.opacity,
                  }) ||
                shapeStyleSaving ||
                shapeStylePending
              }
            >
              {shapeStyleSaving ? "Đang lưu kiểu hình…" : "Lưu kiểu hình"}
            </button>
          </fieldset>
        )}
        {selected?.type === "text" && (
          <fieldset
            className={styles.controls}
            disabled={
              saving ||
              transformSaving ||
              stateSaving ||
              textEditSaving ||
              typographySaving ||
              typographyPending ||
              selected.locked
            }
          >
            <legend>Kiểu chữ</legend>
            <label>
              Phông chữ
              <select
                value={selectedTypography.fontFamily}
                onChange={(event) =>
                  editTypography({
                    fontFamily: event.target
                      .value as PhotobookTypography["fontFamily"],
                  })
                }
              >
                {PHOTOBOOK_FONT_FAMILIES.map((family) => (
                  <option value={family} key={family}>
                    {family}
                  </option>
                ))}
              </select>
            </label>
            <label>
              Cỡ chữ (px)
              <input
                type="number"
                min={8}
                max={96}
                step={1}
                value={selectedTypography.fontSize}
                onChange={(event) =>
                  editTypography({ fontSize: Number(event.target.value) })
                }
              />
            </label>
            <label>
              Màu chữ
              <input
                type="color"
                value={selectedTypography.color}
                onChange={(event) =>
                  editTypography({ color: event.target.value })
                }
              />
            </label>
            <label>
              Căn lề
              <select
                value={selectedTypography.textAlign}
                onChange={(event) =>
                  editTypography({
                    textAlign: event.target
                      .value as PhotobookTypography["textAlign"],
                  })
                }
              >
                <option value="left">Trái</option>
                <option value="center">Giữa</option>
                <option value="right">Phải</option>
                <option value="justify">Đều</option>
              </select>
            </label>
            <button
              type="button"
              onClick={() => void submitTypographyEdit()}
              disabled={
                JSON.stringify(selectedTypography) ===
                  JSON.stringify(selected.typography) ||
                pending ||
                transformPending ||
                statePending ||
                textEditPending
              }
            >
              {typographySaving ? "Đang lưu kiểu chữ…" : "Lưu kiểu chữ"}
            </button>
            {typographyDrafts[selected.id] && (
              <button
                type="button"
                onClick={() => {
                  if (!window.confirm("Bỏ thay đổi kiểu chữ và đọc lại trang?"))
                    return;
                  discardTypography(selected.id);
                  setFeedback("");
                  void onSaved();
                }}
              >
                Bỏ thay đổi kiểu chữ
              </button>
            )}
          </fieldset>
        )}
        {!simple && selected && selectedLayout && (
          <fieldset
            className={styles.controls}
            disabled={
              saving ||
              pending ||
              transformSaving ||
              transformPending ||
              stateSaving ||
              statePending ||
              textEditSaving ||
              textEditPending ||
              selected.locked
            }
          >
            <legend>
              {selected.type === "text"
                ? "Vị trí và kích thước chữ"
                : selected.type === "sticker"
                  ? "Vị trí và kích thước sticker"
                  : selected.type === "shape"
                    ? "Vị trí và kích thước hình"
                    : "Vị trí và kích thước ảnh"}
            </legend>
            {(["x", "y", "width", "height"] as const).map((field) => (
              <label key={field}>
                {field === "x"
                  ? "X"
                  : field === "y"
                    ? "Y"
                    : field === "width"
                      ? "Rộng"
                      : "Cao"}{" "}
                (%)
                <input
                  type="number"
                  min={field === "width" || field === "height" ? 2 : -100}
                  max={field === "width" || field === "height" ? 200 : 200}
                  step={1}
                  value={Math.round(selectedLayout[field] * 100)}
                  onChange={(event) =>
                    changeSelected(field, event.target.value)
                  }
                />
              </label>
            ))}
            <button
              type="button"
              onClick={() => void submitLayout(selected, selectedLayout)}
              disabled={
                saving ||
                pending ||
                transformSaving ||
                transformPending ||
                !validLayout(selectedLayout)
              }
            >
              {saving ? "Đang lưu…" : "Lưu bố cục"}
            </button>
          </fieldset>
        )}
        {!simple && selected && selectedRotation !== null && (
          <fieldset
            className={styles.controls}
            disabled={
              saving ||
              pending ||
              transformSaving ||
              transformPending ||
              stateSaving ||
              statePending ||
              textEditSaving ||
              textEditPending ||
              selected.locked
            }
          >
            <legend>Góc xoay và thứ tự lớp</legend>
            <label>
              Góc xoay (°)
              <input
                type="number"
                min={-180}
                max={180}
                step={1}
                value={selectedRotation}
                onChange={(event) => {
                  const rotation = Number(event.target.value);
                  if (Number.isFinite(rotation))
                    setRotations((current) => {
                      const next = { ...current };
                      if (rotation === selected.rotation)
                        delete next[selected.id];
                      else next[selected.id] = rotation;
                      return next;
                    });
                }}
              />
            </label>
            <button
              type="button"
              onClick={() =>
                void submitTransform(selected, selectedRotation, "none")
              }
              disabled={
                saving ||
                pending ||
                transformSaving ||
                transformPending ||
                selectedRotation < -180 ||
                selectedRotation > 180
              }
            >
              {transformSaving ? "Đang lưu…" : "Lưu xoay"}
            </button>
            <button
              type="button"
              onClick={() =>
                void submitTransform(selected, selectedRotation, "front")
              }
              disabled={
                selected.layerOrder >= elements.length - 1 ||
                saving ||
                pending ||
                transformSaving ||
                transformPending
              }
            >
              Đưa lên đầu lớp
            </button>
            <button
              type="button"
              onClick={() =>
                void submitTransform(selected, selectedRotation, "forward")
              }
              disabled={
                selected.layerOrder >= elements.length - 1 ||
                saving ||
                pending ||
                transformSaving ||
                transformPending
              }
            >
              Đưa lên một lớp
            </button>
            <button
              type="button"
              onClick={() =>
                void submitTransform(selected, selectedRotation, "backward")
              }
              disabled={
                selected.layerOrder <= 0 ||
                saving ||
                pending ||
                transformSaving ||
                transformPending
              }
            >
              Đưa xuống một lớp
            </button>
            <button
              type="button"
              onClick={() =>
                void submitTransform(selected, selectedRotation, "back")
              }
              disabled={
                selected.layerOrder <= 0 ||
                saving ||
                pending ||
                transformSaving ||
                transformPending
              }
            >
              Đưa ra sau cùng
            </button>
          </fieldset>
        )}
        {pending && (
          <button
            type="button"
            onClick={() => void discardPendingEdit("layout")}
            disabled={saving || transformSaving || imageCropSaving}
          >
            Bỏ bản nháp bố cục chờ xác nhận
          </button>
        )}
        {transformPending && (
          <button
            type="button"
            onClick={() => void discardPendingEdit("transform")}
            disabled={saving || transformSaving || imageCropSaving}
          >
            Bỏ bản nháp xoay/lớp chờ xác nhận
          </button>
        )}
        {imageCropPending && (
          <button
            type="button"
            onClick={() => void discardPendingEdit("crop")}
            disabled={saving || transformSaving || imageCropSaving}
          >
            Bỏ bản nháp khung cắt chờ xác nhận
          </button>
        )}
        {pending && selected && (
          <button
            type="button"
            onClick={() =>
              void submitLayout(
                selected,
                selectedLayout ?? selected.fallback,
                true,
              )
            }
            disabled={saving || transformSaving}
          >
            Thử lại lần lưu bố cục
          </button>
        )}
        {transformPending && selected && (
          <button
            type="button"
            onClick={() =>
              void submitTransform(
                selected,
                pendingTransformRequest.current?.rotation ??
                  selectedRotation ??
                  selected.rotation,
                "none",
                true,
              )
            }
            disabled={saving || transformSaving}
          >
            Thử lại lần lưu xoay/lớp
          </button>
        )}
        {statePending && selected && (
          <button
            type="button"
            onClick={() =>
              void submitElementState(
                selected,
                pendingStateRequest.current?.hidden ?? selected.hidden,
                pendingStateRequest.current?.locked ?? selected.locked,
                true,
              )
            }
            disabled={saving || transformSaving || stateSaving}
          >
            Thử lại lần lưu khóa/hiển thị
          </button>
        )}
        {stickerPending && (
          <button
            type="button"
            onClick={() =>
              void submitSticker(
                pendingStickerRequest.current?.emoji ?? "",
                true,
              )
            }
            disabled={stickerSaving}
          >
            Thử lại lần lưu sticker
          </button>
        )}
        {textElementPending && (
          <button
            type="button"
            onClick={() => void submitTextElement(true)}
            disabled={textElementSaving}
          >
            Thử lại lần thêm văn bản
          </button>
        )}
        {liveText?.failed.map((item) => (
          <div key={item.key} role="alert">
            <label>
              Văn bản chưa xác nhận
              <textarea readOnly value={item.draft} />
            </label>
            <button
              type="button"
              onClick={item.retry}
              disabled={liveText.offline}
            >
              Thử lại lần lưu văn bản
            </button>
            <button type="button" onClick={item.discard}>
              Bỏ bản nháp chưa xác nhận
            </button>
          </div>
        ))}
        {typographyPending && selected && (
          <button
            type="button"
            onClick={() => void submitTypographyEdit(true)}
            disabled={typographySaving}
          >
            Thử lại lần lưu kiểu chữ
          </button>
        )}
        {shapePending && (
          <button
            type="button"
            onClick={() => void submitShape("rectangle", true)}
            disabled={shapeSaving}
          >
            Thử lại lần thêm hình
          </button>
        )}
        {shapeStylePending && (
          <button
            type="button"
            onClick={() => void submitShapeStyle(true)}
            disabled={shapeStyleSaving}
          >
            Thử lại lần lưu kiểu hình
          </button>
        )}
        {imageStylePending && (
          <button
            type="button"
            onClick={() => void discardPendingEdit("image-style")}
            disabled={imageStyleSaving}
          >
            Bỏ yêu cầu kiểu ảnh đang chờ và đồng bộ
          </button>
        )}
        {imageStylePending && (
          <button
            type="button"
            onClick={() => void submitImageStyle(true)}
            disabled={imageStyleSaving}
          >
            Thử lại lần lưu kiểu ảnh
          </button>
        )}
      </div>
      {feedback && (
        <p role="status" className={styles.feedback}>
          {feedback}
        </p>
      )}
    </section>
  );
}
