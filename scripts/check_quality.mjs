// Check the expanded workflow before accepting a split Quality run.
import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { load } from "js-yaml";

const { jobs } = load(readFileSync(".github/workflows/quality.yml", "utf8"));
const workers = ["static-checks", "postgres", "e2e-content", "e2e-business", "e2e-security"];
assert.deepEqual(Object.keys(jobs).sort(), ["verify", ...workers].sort());
assert.deepEqual(jobs.postgres.strategy.matrix, { shard: [1, 2, 3, 4] });
assert.deepEqual(jobs.verify.needs.toSorted(), workers.toSorted());
assert.equal(jobs.verify.if, "always()");

const commands = [];
for (const id of workers) {
  const job = jobs[id];
  assert(!job.needs && !job.if && !job["continue-on-error"], id);
  if (id !== "postgres") assert(!job.strategy, id);
  assert(jobs.verify.steps[0].run.includes('test "${{ needs.' + id + '.result }}" = success'), id);
  for (const step of job.steps) {
    if (!step.run || step.if === "always()") continue;
    assert(!step.if && !step["continue-on-error"], step.run);
    commands.push(step.run);
  }
}

const probe = "Photobook CI failure propagation probe";
const media = "npx playwright test --config config/playwright/media.config.ts ";
const checks = [
  "npm run lint", "npm run typecheck", "npm test", "npm run test:requirements",
  "npm run test:recovery:artifact", "python scripts/audit_repository.py",
  "npm audit --omit=dev --audit-level=high",
  "python scripts/quality_postgres.py ${{ matrix.shard }}",
  "npm run test:e2e", "npm run test:database", "npm run test:auth-env",
  "npm run test:auth", "npm run test:auth-http",
  ...["01", "05", "08", "09", "10"].map((id) => `npm run test:m${id}:recovery`),
  "python scripts/m08_browser_tests.py", "python scripts/m09_browser_tests.py",
];
const gates = commands.filter((cmd) =>
  /^(npm (test|run (test|lint|typecheck)|audit)|python scripts\/(audit|quality|m\d+_))/.test(cmd)
);
assert.deepEqual(gates.sort(), checks.sort());
assert.equal(commands.filter((cmd) => cmd.includes(`--grep="${probe}"`)).length, 1);

// Listing tests starts no servers and executes no test bodies. Project is part
// of the identity, so desktop and mobile intentionally count separately.
function list(args, executable = process.execPath) {
  const prefix = executable === "python" ? [] : [
    "node_modules/@playwright/test/cli.js", "test", "--config", "config/playwright/media.config.ts",
  ];
  const output = execFileSync(executable, [
    ...prefix, ...args, "--list", "--reporter=json",
  ], { encoding: "utf8", maxBuffer: 8 * 1024 * 1024 });
  function ids(suite) {
    return [
      ...suite.specs.flatMap((spec) => spec.tests.map((t) => t.projectName + ":" + spec.id)),
      ...(suite.suites ?? []).flatMap(ids),
    ];
  }
  return JSON.parse(output).suites.flatMap(ids);
}

// Quality #806 selected M01 and M03–09 from the media config.
// M08/M09 wrappers own isolated databases during execution.
const expected = list(["e2e/(photobooks|food-places|travel-planner|couple-calendar|bucket-list|budget-savings|special-moments|couple-interaction)/", "--grep-invert", probe]);
const actual = commands.filter((cmd) => cmd.startsWith(media)).flatMap((cmd) => {
  const args = cmd.slice(media.length).replace(` --grep-invert="${probe}"`, "");
  const flags = cmd.includes("--grep-invert") ? ["--grep-invert", probe] : [];
  return list([...args.split(" "), ...flags]);
});
for (const script of ["scripts/m08_browser_tests.py", "scripts/m09_browser_tests.py"]) {
  actual.push(...list([script], "python"));
}
assert.equal(new Set(actual).size, actual.length, "Duplicate Playwright test");
assert.deepEqual(actual.sort(), expected.sort());
console.log(`8 workers, ${checks.length} single-run gates, ${actual.length} unique media project/test pairs + 1 failure probe`);
