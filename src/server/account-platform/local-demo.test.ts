import { afterEach, beforeEach, expect, test, vi } from "vitest";
import { localDemoEnabled, loginCredentials } from "./local-demo.server";

beforeEach(() => {
  vi.stubEnv("NODE_ENV", "development");
  vi.stubEnv("APP_ORIGIN", "http://127.0.0.1:3100");
  vi.stubEnv("SUPABASE_AUTH_URL", "http://127.0.0.1:55433");
  vi.stubEnv("OURSPACE_LOCAL_DEMO_KEY", "a".repeat(64));
});

afterEach(() => {
  vi.unstubAllEnvs();
});

test.each([
  ["NODE_ENV", "production"],
  ["APP_ORIGIN", "https://example.com"],
  ["SUPABASE_AUTH_URL", "https://example.com"],
  ["OURSPACE_LOCAL_DEMO_KEY", ""],
])("disables local demo for %s=%s", (key, value) => {
  vi.stubEnv(key, value);
  expect(localDemoEnabled()).toBe(false);
  expect(loginCredentials("HUIT.test", "example1")).toEqual({
    email: "HUIT.test",
    password: "example1",
  });
});

test("only the two local aliases are mapped and the password depends on both inputs", () => {
  const testLogin = loginCredentials("HUIT.test", "example1");
  expect(testLogin.email).toBe("test@ourspace.test");
  const admin = loginCredentials("HUIT.admin", "example1");
  expect(admin.email).toBe("admin@ourspace.test");
  expect(testLogin.password).not.toBe(admin.password);
  expect(loginCredentials("HUIT.test", "example2").password).not.toBe(
    testLogin.password,
  );
  for (const email of [
    "demo@example.com",
    "HUIT.other",
    "test@ourspace.test",
  ]) {
    expect(loginCredentials(email, "example1")).toEqual({
      email,
      password: "example1",
    });
  }
});
