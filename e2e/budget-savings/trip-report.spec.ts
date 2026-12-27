import {
  test,
  expect,
  createTripApi,
  postTrip,
  origin,
} from "../travel-planner/fixture";
import type { Page } from "@playwright/test";
import { randomUUID } from "node:crypto";
test("AC-M07-42 Trip + Activity + Booking · hoàn tiền, tải lại và quyền xem", async ({
  page,
  pair,
}) => {
  test.setTimeout(90000);
  const tripId = await createTripApi(page, {
    title: "Chuyến A",
    status: "planning",
    dateCertainty: "unknown",
  });
  const second = await createTripApi(page, {
    title: "Chuyến B",
    status: "planning",
    dateCertainty: "unknown",
  });
  async function trip(data: { op: string } & Record<string, unknown>) {
    const result = await postTrip(page, { tripId, ...data });
    expect(result.status(), data.op).toBe(200);
    return (await result.json()).id;
  }
  const activity = await trip({ op: "activity.save", title: "Dã ngoại" });
  const booking = await trip({
    op: "service.save",
    title: "Vé",
    kind: "booking",
    service_type: "flight",
  });
  const args = {
    op: "expense.create",
    title: "Vé máy bay",
    currency: "VND",
    date: "2026-12-01",
    payer: "self",
    confirmed: true,
  };
  const expense = await trip({ ...args, amount: "600000" });
  await trip({ ...args, tripId: second, title: "Taxi", amount: "400000" });
  for (const source of [activity, booking])
    await trip({ op: "expense.link", expense, source, confirmed: true });
  const accountId = pair.accounts[0];
  const refund = await page.request.post(origin + "/api/budget-savings", {
    headers: { origin },
    data: {
      commandId: randomUUID(),
      op: "refund.create",
      expenseId: expense,
      amount: "100000",
      date: "2026-12-12",
      refundedTo: accountId,
      reason: "Hủy một vé",
      allocations: [{ accountId, amount: "100000" }],
    },
  });
  expect(refund.status()).toBe(200);
  const report = async (p: Page) => {
    await p.goto("/budget-savings");
    await p.getByRole("button", { name: "Báo cáo & Khôi phục" }).click();
    await expect(
      p.getByRole("combobox", { name: "Chuyến đi", exact: true }),
    ).toBeVisible();
  };
  for (let i = 0; i < 2; i++) {
    await report(page);
    await page
      .getByRole("combobox", { name: "Chuyến đi", exact: true })
      .selectOption(tripId);
    await expect(page.getByText("VND · 1 khoản đã xác nhận")).toBeVisible();
    await expect(page.getByText("Chi gốc trong kỳ · 600.000")).toBeVisible();
    await expect(
      page.getByText(/Giá trị hiện tại của các khoản gốc · 500\.000/),
    ).toBeVisible();
    await expect(page.getByText("Khoản chi trong kỳ (1)")).toBeVisible();
    await expect(page.getByText(/Taxi/)).toHaveCount(0);
    await page
      .getByRole("combobox", { name: "Chuyến đi", exact: true })
      .selectOption(second);
    await expect(page.getByText("Chi gốc trong kỳ · 400.000")).toBeVisible();
  }
  await report(pair.other);
  await expect(
    pair.other.getByText(/Vé máy bay|Chuyến A|600\.000|500\.000/),
  ).toHaveCount(0);
});
