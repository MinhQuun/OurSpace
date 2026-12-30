import { defineConfig, devices } from "@playwright/test";

const baseURL = process.env.STAGE14_APP_URL;
if (!baseURL || !/^http:\/\/127\.0\.0\.1:\d+$/.test(baseURL)) {
  throw new Error(
    "Run scripts/run_stage14_e2e.mjs to start the isolated Stage 14 test stack.",
  );
}

export default defineConfig({
  testDir: "../../e2e/cross-module",
  workers: 1,
  retries: 0,
  forbidOnly: Boolean(process.env.CI),
  expect: { timeout: 15_000 },
  projects: [
    { name: "desktop", use: { ...devices["Desktop Chrome"] } },
    { name: "mobile", use: { ...devices["Pixel 7"] } },
  ],
  use: { baseURL, trace: "off" },
});
