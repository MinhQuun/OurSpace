import { describe, expect, it } from "vitest";
import {
  isAllowedTarget,
  isInteractionMode,
  isReactionType,
  isSafeInternalHref,
  normalizeCommentBody,
  tokenizeSafeText,
} from "./sanitize";

describe("couple-interaction sanitize", () => {
  it("accepts only the 6 approved reaction types", () => {
    for (const id of [
      "love",
      "adore",
      "haha",
      "touched",
      "celebrate",
      "special",
    ]) {
      expect(isReactionType(id)).toBe(true);
    }
    expect(isReactionType("like")).toBe(false);
    expect(isReactionType("angry")).toBe(false);
    expect(isReactionType("")).toBe(false);
  });

  it("accepts only the 4 interaction modes", () => {
    for (const mode of [
      "both",
      "reactions_only",
      "comments_only",
      "read_only",
    ]) {
      expect(isInteractionMode(mode)).toBe(true);
    }
    expect(isInteractionMode("public")).toBe(false);
  });

  it("enforces the M01-M08 allowlist and rejects unapproved targets", () => {
    expect(isAllowedTarget("M01", "page")).toBe(true);
    expect(isAllowedTarget("M01", "layer")).toBe(false);
    expect(isAllowedTarget("M04", "booking")).toBe(false);
    expect(isAllowedTarget("M06", "task")).toBe(false);
    expect(isAllowedTarget("M07", "settlement")).toBe(false);
    expect(isAllowedTarget("M08", "time_capsule")).toBe(true);
    expect(isAllowedTarget("M08", "capsule_item")).toBe(false);
    expect(isAllowedTarget("M08", "surprise_draft")).toBe(false);
  });

  it("normalizes comment text and rejects blank or whitespace-only bodies", () => {
    expect(normalizeCommentBody("")).toBeNull();
    expect(normalizeCommentBody("   \n\t  ")).toBeNull();
    expect(normalizeCommentBody("Chào em ❤️\r\nHôm nay vui quá!")).toBe(
      "Chào em ❤️\nHôm nay vui quá!",
    );
    expect(normalizeCommentBody("a".repeat(10001))).toBeNull();
  });

  it("renders only http/https links and leaves script/HTML as plain text", () => {
    const htmlAttempt = tokenizeSafeText(
      '<script>alert(1)</script> javascript:alert(2) https://example.com/a.',
    );
    expect(htmlAttempt).toEqual([
      {
        kind: "text",
        value: "<script>alert(1)</script> javascript:alert(2) ",
      },
      {
        kind: "link",
        value: "https://example.com/a",
        href: "https://example.com/a",
      },
      { kind: "text", value: "." },
    ]);
  });

  it("validates safe internal hrefs", () => {
    expect(isSafeInternalHref("/photobooks/123?pageId=456")).toBe(true);
    expect(isSafeInternalHref("//evil.example")).toBe(false);
    expect(isSafeInternalHref("javascript:alert(1)")).toBe(false);
    expect(isSafeInternalHref("/foo\\bar")).toBe(false);
  });
});
