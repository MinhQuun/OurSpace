import { defineConfig, devices } from "@playwright/test";
import { randomBytes } from "node:crypto";
import { readFileSync } from "node:fs";

export default defineConfig({
  testDir: "./e2e",
  workers: 1,
  projects: [
    {
      name: "http",
      testMatch: "account-platform/identity/auth-http.spec.ts",
    },
    {
      name: "desktop",
      testMatch: [
        "account-platform/identity/auth-ui.spec.ts",
        "account-platform/profile/profile.spec.ts",
        "account-platform/profile/partner-profile.spec.ts",
        "account-platform/profile/couple-profile.spec.ts",
        "account-platform/profile/sharing.spec.ts",
        "account-platform/preferences/preferences.spec.ts",
        "account-platform/export/export.spec.ts",
        "account-platform/identity/mfa-ui.spec.ts",
        "account-platform/identity/recovery-ui.spec.ts",
        "account-platform/identity/pairing-ui.spec.ts",
        "account-platform/identity/security-activity.spec.ts",
        "account-platform/permissions/permissions.spec.ts",
        "account-platform/permissions/privacy-center.spec.ts",
        "account-platform/home/home-personalization.spec.ts",
        "account-platform/notifications/notifications.spec.ts",
      ],
      use: { ...devices["Desktop Chrome"] },
    },
    {
      name: "mobile",
      testMatch: [
        "account-platform/identity/auth-ui.spec.ts",
        "account-platform/profile/profile.spec.ts",
        "account-platform/profile/partner-profile.spec.ts",
        "account-platform/profile/couple-profile.spec.ts",
        "account-platform/profile/sharing.spec.ts",
        "account-platform/preferences/preferences.spec.ts",
        "account-platform/export/export.spec.ts",
        "account-platform/identity/mfa-ui.spec.ts",
        "account-platform/identity/recovery-ui.spec.ts",
        "account-platform/identity/pairing-ui.spec.ts",
        "account-platform/identity/security-activity.spec.ts",
        "account-platform/permissions/permissions.spec.ts",
        "account-platform/permissions/privacy-center.spec.ts",
        "account-platform/home/home-personalization.spec.ts",
        "account-platform/notifications/notifications.spec.ts",
      ],
      use: { ...devices["Pixel 7"] },
    },
  ],
  forbidOnly: Boolean(process.env.CI),
  retries: 0,
  use: { baseURL: "http://127.0.0.1:3102", trace: "off" },
  webServer: {
    command: "npm run start -- --port 3102",
    url: "http://127.0.0.1:3102/api/health",
    reuseExistingServer: false,
    timeout: 60000,
    env: {
      RECOVERY_COOKIE_KEY: randomBytes(32).toString("base64url"),
      APP_ORIGIN: "http://127.0.0.1:3102",
      SUPABASE_AUTH_URL: "http://127.0.0.1:55433",
      DATABASE_URL: `postgresql://ourspace_runtime:${readFileSync(".local/runtime-db-password", "utf8").trim()}@127.0.0.1:55432/${process.env.OURSPACE_E2E_DATABASE ?? "ourspace"}`,
    },
  },
});
