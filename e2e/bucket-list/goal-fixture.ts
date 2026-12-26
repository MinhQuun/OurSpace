import { expect, type Page } from "@playwright/test";
import { btn, commit, post, endpoint } from "./fixture";
import type { Item } from "@/modules/bucket-list/model";

export async function getItem(page: Page, id: string): Promise<Item> {
  const response = await page.request.get(endpoint + "?id=" + id);
  expect(response.status()).toBe(200);
  return (await response.json())[0];
}
export async function addGoal(
  page: Page,
  fields: Record<string, unknown> = {},
) {
  const response = await post(page, {
    op: "goal.create",
    method: "checklist",
    title: "Cùng chuẩn bị",
    criteria: "Hoàn thành mọi việc trong phạm vi",
    activate: true,
    ...fields,
  });
  expect(response.status()).toBe(200);
  const { id } = await response.json();
  await viewGoal(page, id);
  return id as string;
}
export async function viewGoal(page: Page, id: string) {
  await page.goto("/bucket-list?id=" + id);
  await expect(page.locator("article h2")).toBeVisible();
}
export async function shareGoal(page: Page, role = "editor") {
  await page.getByLabel("Quyền của Nam").selectOption(role);
  await commit(page, "Chia sẻ với Nam");
}
export async function prepareTask(page: Page, title: string, assign = false) {
  const summary = page.locator("summary").filter({ hasText: "Thêm công việc" });
  await summary.click();
  const form = page
    .locator("form")
    .filter({ has: btn(page, "Thêm công việc") });
  await form.getByLabel("Tên công việc").fill(title);
  if (assign) await form.getByLabel("Nam").check();
  return form;
}
export async function addTask(page: Page, title: string) {
  await prepareTask(page, title);
  await commit(page, "Thêm công việc");
  await expect(btn(page, "Hoàn thành " + title)).toBeVisible();
}
