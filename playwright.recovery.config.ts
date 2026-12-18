import { defineConfig, devices } from "@playwright/test";

if (process.env.OURSPACE_E2E_DATABASE_URL || !process.env.OURSPACE_RECOVERY_FIXTURE || !/^ourspace_recovery_target_[a-f0-9]{16}$/.test(process.env.OURSPACE_E2E_DATABASE ?? "")) {
  throw new Error("Run scripts/photobook_recovery_drill.mjs to prepare the isolated restored database.");
}

export default defineConfig({
  testDir: "./e2e/photobooks/recovery",
  globalSetup: "./playwright.media.global-setup.ts",
  workers: 1,
  retries: 0,
  forbidOnly: true,
  expect: { timeout: 15_000 },
  projects: [
    { name: "desktop", use: { ...devices["Desktop Chrome"] } },
    { name: "mobile", use: { ...devices["Pixel 7"] } },
  ],
  use: { baseURL: "http://127.0.0.1:3103", trace: "off" },
});
