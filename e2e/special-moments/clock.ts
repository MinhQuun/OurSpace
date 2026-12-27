import type { Pool } from "pg";

// Never change the clock in the normal local database. Only the DB owner
// in the disposable Playwright fixture can install this test implementation.
export async function moveClock(db: Pool, phase: "after" | "reset") {
  const name = (await db.query("SELECT current_database() AS name")).rows[0].name;
  if (!/^ourspace_m08_e2e_[0-9a-f]+$/.test(name) || name !== process.env.OURSPACE_E2E_DATABASE)
    throw new Error("Run python scripts/m08_browser_tests.py for an isolated database");
  const time = phase === "after" ? "clock_timestamp()+interval '2 hours'" : "clock_timestamp()";
  await db.query(`CREATE OR REPLACE FUNCTION app_internal.m08_now() RETURNS timestamptz
    LANGUAGE sql VOLATILE SET search_path=pg_catalog,pg_temp AS $$ SELECT ${time} $$`);
}
