import {
  INTERACTION_MODES,
  REACTION_TYPES,
  SOURCE_MODULE_TARGETS,
  type InteractionMode,
  type InteractionSourceModule,
  type InteractionTargetRef,
  type ReactionTypeId,
} from "./types";

const UUID_REGEX =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export const MAX_COMMENT_LENGTH = 10000;

export function isUuid(value: unknown): value is string {
  return typeof value === "string" && UUID_REGEX.test(value);
}

export function isReactionType(value: unknown): value is ReactionTypeId {
  return (
    typeof value === "string" && REACTION_TYPES.some((item) => item.id === value)
  );
}

export function isInteractionMode(value: unknown): value is InteractionMode {
  return (
    typeof value === "string" &&
    INTERACTION_MODES.some((item) => item.id === value)
  );
}

export function isAllowedTarget(
  sourceModule: unknown,
  targetType: unknown,
): sourceModule is InteractionSourceModule {
  if (typeof sourceModule !== "string" || typeof targetType !== "string") {
    return false;
  }
  if (!Object.hasOwn(SOURCE_MODULE_TARGETS, sourceModule)) {
    return false;
  }
  const allowed =
    SOURCE_MODULE_TARGETS[sourceModule as InteractionSourceModule] as readonly string[];
  return allowed.includes(targetType);
}

export function parseTargetRef(
  sourceModule: unknown,
  targetType: unknown,
  targetId: unknown,
): InteractionTargetRef | null {
  if (!isAllowedTarget(sourceModule, targetType) || !isUuid(targetId)) {
    return null;
  }
  return {
    sourceModule,
    targetType: targetType as string,
    targetId,
  };
}

/**
 * Normalize comment text: strip CR characters while keeping newlines, emoji, and Vietnamese diacritics.
 * Returns null if blank/whitespace-only or exceeds MAX_COMMENT_LENGTH.
 */
export function normalizeCommentBody(raw: unknown): string | null {
  if (typeof raw !== "string") return null;
  const normalized = raw.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
  if (normalized.length > MAX_COMMENT_LENGTH) return null;
  if (normalized.trim().length === 0) return null;
  return normalized;
}

export type TextSegment =
  | { kind: "text"; value: string }
  | { kind: "link"; value: string; href: string };

const URL_PATTERN = /\bhttps?:\/\/[^\s<>"'`)\]]+/gi;

/**
 * Safely tokenize comment text into plain text and safe http/https links ONLY.
 * Rejects javascript:, data:, vbscript:, HTML tags, or embedded scripts.
 * UI renders these segments as React nodes without dangerouslySetInnerHTML.
 */
export function tokenizeSafeText(text: string): TextSegment[] {
  const segments: TextSegment[] = [];
  let lastIndex = 0;
  URL_PATTERN.lastIndex = 0;
  let match: RegExpExecArray | null;
  while ((match = URL_PATTERN.exec(text)) !== null) {
    const rawUrl = match[0];
    const start = match.index;
    if (start > lastIndex) {
      segments.push({ kind: "text", value: text.slice(lastIndex, start) });
    }
    const cleaned = rawUrl.replace(/[.,;:!?]+$/, "");
    const trailing = rawUrl.slice(cleaned.length);
    try {
      const parsed = new URL(cleaned);
      if (parsed.protocol === "https:" || parsed.protocol === "http:") {
        segments.push({ kind: "link", value: cleaned, href: parsed.toString() });
        if (trailing) {
          segments.push({ kind: "text", value: trailing });
        }
      } else {
        segments.push({ kind: "text", value: rawUrl });
      }
    } catch {
      segments.push({ kind: "text", value: rawUrl });
    }
    lastIndex = start + rawUrl.length;
  }
  if (lastIndex < text.length) {
    segments.push({ kind: "text", value: text.slice(lastIndex) });
  }
  return segments;
}

/**
 * Validate internal navigation hrefs returned by resolvers or notification redirects.
 * Only relative single-slash paths without protocol-relative "//" or backslashes are allowed.
 */
export function isSafeInternalHref(href: unknown): href is string {
  if (typeof href !== "string") return false;
  if (!href.startsWith("/") || href.startsWith("//") || href.includes("\\")) {
    return false;
  }
  return /^\/[a-zA-Z0-9/_?=&#%-]+$/.test(href);
}
