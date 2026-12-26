import { expect, it } from "vitest";
import type { Item } from "../model";
import {
  canConfirmGoal,
  confirmedRole,
  checklistSummary,
  progress,
  parseNumber,
  overdue,
  type Goal,
} from "./model";
it("distinguishes unknown and zero, caps only the bar", () => {
  expect(progress(null, 12)).toBeNull();
  expect(progress(0, 12)?.label).toBe("0/12");
  expect(progress(12, 0)).toBeNull();
  expect(progress(14, 12)).toEqual({
    label: "14/12",
    percent: 100,
    ready: true,
  });
  expect(progress(11.999, 12)?.ready).toBe(false);
});
it("requires ungrouped numbers", () => {
  expect(parseNumber("0")).toBe(0);
  expect(parseNumber("")).toBeNull();
  expect(parseNumber("1,5")).toBe(1.5);
  expect(parseNumber("1.000,2")).toBeNaN();
  expect(parseNumber("1e800")).toBeNaN();
});
it("compares civil dates only for active goals", () => {
  const goal = { state: "active", deadline_date: "2026-02-01" } as Goal;
  expect(overdue(goal, "2026-02-01")).toBe(false);
  expect(overdue(goal, "2026-02-02")).toBe(true);
  expect(overdue({ ...goal, state: "paused" }, "2026-02-02")).toBe(false);
});

it("requires an eligible actor and the current confirmation version", () => {
  const active = {
    state: "active",
    confirmation_mode: "both",
    definition: 3,
    ready: true,
    confirmations: [{ role: "partner", definition: 2 }],
  } as Goal;
  const editor = { role: "editor" } as Item;
  expect(canConfirmGoal(editor, active)).toBe(true);
  expect(
    canConfirmGoal(editor, { ...active, confirmation_mode: "owner" }),
  ).toBe(false);
  expect(canConfirmGoal({ ...editor, role: "contributor" }, active)).toBe(
    false,
  );
  expect(canConfirmGoal({ ...editor, role: "viewer" }, active)).toBe(false);
  expect(canConfirmGoal({ ...editor, frozen: true }, active)).toBe(false);
  expect(canConfirmGoal(editor, { ...active, ready: false })).toBe(false);
  expect(confirmedRole(active, "partner")).toBe(false);
  expect(confirmedRole({ ...active, definition: 2 }, "partner")).toBe(true);
});
it("does not display a percentage without eligible tasks", () => {
  expect(
    checklistSummary({ checklist: { eligible: 0, total: 3 } } as Goal),
  ).toBeNull();
  expect(
    checklistSummary({ checklist: { eligible: 3, done: 2 } } as Goal)?.done,
  ).toBe(2);
});
