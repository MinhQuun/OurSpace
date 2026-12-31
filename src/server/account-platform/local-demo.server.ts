import { createHmac } from "node:crypto";

// Opt-in for the local Docker fixtures only. Never send the key to the browser.
export function localDemoEnabled() {
  return (
    process.env.NODE_ENV === "development" &&
    process.env.APP_ORIGIN === "http://127.0.0.1:3100" &&
    process.env.SUPABASE_AUTH_URL === "http://127.0.0.1:55433" &&
    /^[a-f0-9]{64}$/.test(process.env.OURSPACE_LOCAL_DEMO_KEY ?? "")
  );
}

export function loginCredentials(identifier: string, password: string) {
  const alias = /^huit\.(admin|test)$/i.exec(identifier.trim());
  if (
    !alias ||
    !localDemoEnabled() ||
    password.length < 8 ||
    password.length > 1024
  )
    return { email: identifier, password };

  const email = alias[1].toLowerCase() + "@ourspace.test";
  // GoTrue still verifies the per-account password and issues the session.
  return {
    email,
    password: createHmac("sha256", process.env.OURSPACE_LOCAL_DEMO_KEY!)
      .update(JSON.stringify([email, password]))
      .digest("base64url"),
  };
}
