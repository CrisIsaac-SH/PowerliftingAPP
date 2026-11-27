import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { stripTypeScriptTypes } from "node:module";

const source = readFileSync(new URL("./index.ts", import.meta.url), "utf8");
const pure = source.split("// HTTP handler:")[0].replace(/^import[^\n]*\n/gm, "");
const { normalizeCoachPlan } = await import(`data:text/javascript;base64,${Buffer.from(stripTypeScriptTypes(pure)).toString("base64")}`);

test("conserva tres días y recorta un cuarto sin inventar sesiones", () => {
  const session = (exercise: string) => ({ focus: exercise, lifts: [{ exercise, sets: 3, reps: 5, rpe: 7 }] });
  const plan = { title: "Plan de banca", days: [session("bench"), session("squat"), session("deadlift"), session("bench")] };
  assert.deepEqual(normalizeCoachPlan(plan).plan.days, plan.days.slice(0, 3));
  assert.equal(normalizeCoachPlan({ ...plan, days: plan.days.slice(0, 2) }).reason, "days tiene 2 elementos; se esperan 3");
});
test("un título largo no impide una propuesta válida y título vacío se rechaza", () => {
  const days = Array.from({ length: 3 }, () => ({ focus: "Banca", lifts: [{ exercise: "bench", sets: 3, reps: 5, rpe: 7 }] }));
  assert.equal(normalizeCoachPlan({ title: "B".repeat(130), days }).plan.title.length, 100);
  assert.equal(normalizeCoachPlan({ title: "", days }).reason, "title vacío");
  days[0].lifts[0].sets = 9;
  assert.match(normalizeCoachPlan({ title: "Banca", days }).reason, /days\[0\].lifts/);
});
