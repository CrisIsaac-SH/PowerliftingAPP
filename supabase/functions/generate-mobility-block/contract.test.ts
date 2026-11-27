import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { stripTypeScriptTypes } from "node:module";

// Se verifica el contrato del propio index.ts sin iniciar Deno ni consumir APIs.
const source = readFileSync(new URL("./index.ts", import.meta.url), "utf8");
const contract = source.split("// HTTP handler:")[0].replace(/^import[^\n]*\n/gm, "");
const compiled = stripTypeScriptTypes(contract);
const { validateBlock, blockValidationError, normalizeBlock } = await import(`data:text/javascript;base64,${Buffer.from(compiled).toString("base64")}`);

test("el archivo desplegable no depende de imports locales", () => {
  assert.doesNotMatch(source, /from\s+["']\.\.?\//);
  assert.match(source, /Deno\.serve/);
});

function proposal(count = 5) {
  return { title: "Auxiliares para squat", items: Array.from({ length: count }, (_, i) => ({
    name: `Ejercicio ${i}`, sets: 3, reps: 8, reps_max: 12, duration_seconds: null,
    rest_seconds: 90, muscles: "Cuádriceps", equipment: ["dumbbells"], instructions: "Controla el descenso.",
  })) };
}
test("auxiliares requieren cinco o seis ejercicios y equipo disponible", () => {
  assert.equal(validateBlock(proposal(), "accessory", ["bodyweight", "dumbbells"]), true);
  assert.equal(validateBlock(proposal(4), "accessory", ["dumbbells"]), false);
  assert.equal(validateBlock(proposal(), "accessory", ["bodyweight"]), false);
});
test("rechaza duplicados y dosis incoherentes", () => {
  const duplicate = proposal(); duplicate.items[1].name = duplicate.items[0].name;
  assert.equal(validateBlock(duplicate, "accessory", ["dumbbells"]), false);
  const dosage = proposal(); dosage.items[0].reps_max = 5;
  assert.equal(validateBlock(dosage, "accessory", ["dumbbells"]), false);
});
test("estiramiento permite tiempo pero no tiempo y repeticiones simultáneos", () => {
  const block = JSON.parse(JSON.stringify(proposal(3)));
  for (const item of block.items) { item.reps = null; item.reps_max = null; item.duration_seconds = 30; }
  assert.equal(validateBlock(block, "stretching", ["dumbbells"]), true);
  block.items[0].reps = 10;
  assert.equal(validateBlock(block, "stretching", ["dumbbells"]), false);
});
test("diagnostica el campo sin registrar el contenido de los ejercicios", () => {
  const block = proposal(); block.items[2].rest_seconds = 200;
  assert.equal(blockValidationError(block, "accessory", ["dumbbells"]), "items[2].rest_seconds: 200");
});
test("normaliza únicamente reps_max nulo y equipo vacío", () => {
  const block = proposal();
  block.items[0].reps_max = null;
  block.items[0].equipment = [];
  normalizeBlock(block);
  assert.equal(block.items[0].reps_max, 8);
  assert.deepEqual(block.items[0].equipment, ["bodyweight"]);
  assert.equal(validateBlock(block, "accessory", ["bodyweight", "dumbbells"]), true);
  block.items[0].rest_seconds = 200;
  normalizeBlock(block);
  assert.equal(validateBlock(block, "accessory", ["bodyweight", "dumbbells"]), false);
});
