import { expect, type Page } from "@playwright/test";
import { randomUUID } from "node:crypto";
import { origin } from "../travel-planner/fixture";
export { test } from "../travel-planner/fixture";

export const endpoint = origin + "/api/bucket-list";
export const post = (page: Page, fields: Record<string, unknown>) =>
  page.request.post(endpoint, {
    headers: { origin },
    data: { commandId: randomUUID(), ...fields },
  });
export async function create(page: Page, kind: string, title: string) {
  const res = await post(page, { op: "create", kind, title });
  expect(res.status()).toBe(200);
  return (await res.json()).id as string;
}
export const btn = (page: Page, name: string) =>
  page.getByRole("button", { name, exact: true });
export async function commit(page: Page, name: string) {
  const response = page.waitForResponse(
    (r) => r.url() === endpoint && r.request().method() === "POST",
  );
  await btn(page, name).click();
  const result = await response;
  expect(result.status()).toBe(200);
  await expect(page.getByRole("status")).toHaveText("Đã lưu");
  await expect(page.locator("main > fieldset")).not.toHaveAttribute("disabled");
  return (await result.json()).id as string;
}
