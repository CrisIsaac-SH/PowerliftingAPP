import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

// Archivo autónomo: copiar COMPLETO en index.ts del Dashboard de Supabase.
// No requiere archivos locales adicionales.
export const equipmentOptions = ["bodyweight", "dumbbells", "barbell", "bench", "band", "cable", "machine"];
export const kinds = ["warmup", "accessory", "stretching"];
export const lifts = ["squat", "bench", "deadlift"];

export const schema = {
  type: "object", additionalProperties: false, required: ["title", "items"],
  properties: {
    title: { type: "string" },
    items: {
      type: "array",
      items: {
        type: "object", additionalProperties: false,
        required: ["name", "sets", "reps", "reps_max", "duration_seconds", "rest_seconds", "muscles", "equipment", "instructions"],
        properties: {
          name: { type: "string" }, sets: { type: "integer" },
          reps: { type: ["integer", "null"] }, reps_max: { type: ["integer", "null"] },
          duration_seconds: { type: ["integer", "null"] }, rest_seconds: { type: "integer" },
          muscles: { type: "string" }, equipment: { type: "array", items: { type: "string", enum: equipmentOptions } },
          instructions: { type: "string" },
        },
      },
    },
  },
};

export function blockValidationError(value: unknown, kind: string, availableEquipment: string[]): string | null {
  if (!value || typeof value !== "object") return "block: no es un objeto";
  const block = value as Record<string, unknown>;
  if (typeof block.title !== "string" || !block.title.trim() || block.title.length > 160) return "title: ausente o demasiado largo";
  if (!Array.isArray(block.items)) return "items: no es una lista";
  if (block.items.length < (kind === "accessory" ? 5 : 3) || block.items.length > 6) return `items: cantidad ${block.items.length}`;
  const names = new Set<string>();
  for (const [index, item] of block.items.entries()) {
    const path = `items[${index}]`;
    if (!item || typeof item !== "object") return `${path}: no es un objeto`;
    if (typeof item.name !== "string" || !item.name.trim() || item.name.length > 120 ||
      typeof item.instructions !== "string" || !item.instructions.trim() || item.instructions.length > 600 ||
      typeof item.muscles !== "string" || !item.muscles.trim() || item.muscles.length > 160) return `${path}: texto ausente o demasiado largo`;
    const name = item.name.toLowerCase().trim();
    if (names.has(name)) return `${path}: nombre duplicado`;
    names.add(name);
    if (!Number.isInteger(item.sets) || item.sets < 1 || item.sets > (kind === "accessory" ? 4 : 3)) return `${path}.sets: ${item.sets}`;
    if (!Number.isInteger(item.rest_seconds) || item.rest_seconds < 15 || item.rest_seconds > 180) return `${path}.rest_seconds: ${item.rest_seconds}`;
    if (!Array.isArray(item.equipment) || !item.equipment.length ||
      item.equipment.some((key: unknown) => typeof key !== "string" || !availableEquipment.includes(key))) return `${path}.equipment: no disponible`;
    const repetitions = Number.isInteger(item.reps) && item.reps >= 5 && item.reps <= 20 &&
      Number.isInteger(item.reps_max) && item.reps_max >= item.reps && item.reps_max <= 20 && item.duration_seconds === null;
    const timed = item.reps === null && item.reps_max === null && Number.isInteger(item.duration_seconds) &&
      item.duration_seconds >= 15 && item.duration_seconds <= 60;
    if (kind === "accessory" ? !repetitions : !(repetitions || timed)) return `${path}: reps=${item.reps}, reps_max=${item.reps_max}, duration_seconds=${item.duration_seconds}`;
  }
  return null;
}

export function validateBlock(value: unknown, kind: string, availableEquipment: string[]): boolean {
  return blockValidationError(value, kind, availableEquipment) === null;
}

// Las respuestas con esquema estricto pueden variar en detalles no peligrosos.
// No se inventan ejercicios, pesos, series ni tiempos: solo se completa un
// máximo de reps omitido y se normaliza el marcador de "sin material".
export function normalizeBlock(value: unknown): unknown {
  if (!value || typeof value !== "object" || !Array.isArray((value as { items?: unknown }).items)) return value;
  const block = value as { items: Record<string, unknown>[] };
  for (const item of block.items) {
    if (!item || typeof item !== "object") continue;
    if (Number.isInteger(item.reps) && item.reps_max === null && item.duration_seconds === null) {
      item.reps_max = item.reps;
    }
    if (Array.isArray(item.equipment) && item.equipment.length === 0) item.equipment = ["bodyweight"];
  }
  return block;
}

export const systemPrompt = `Eres un preparador físico de powerlifting. Responde en español con el JSON solicitado.
El campo kind distingue tres bloques DIFERENTES:
- accessory: 5 o 6 ejercicios auxiliares variados para apoyar el movimiento principal, NO un calentamiento. 2 a 4 series, intervalo de 6 a 15 repeticiones, descanso de 60 a 120 segundos. No incluyas el levantamiento principal de competición ni duplicados con otro nombre. Indica músculos trabajados y una instrucción técnica breve. No asumas debilidades o lesiones del atleta.
- warmup: 3 a 6 ejercicios de movilidad dinámica y activación antes del movimiento. 1 a 3 series, 5 a 15 reps o 15 a 60 segundos, descanso de 15 a 45 segundos. Sin cargas pesadas.
- stretching: 3 a 6 ejercicios de movilidad suave y estiramiento posterior. 1 a 3 series, 15 a 60 segundos o 5 a 15 reps controladas, descanso de 15 a 45 segundos.
Enfoques: squat: cuádriceps, glúteos, estabilidad del tronco y cadena posterior; bench: pecho, tríceps y estabilidad escapular; deadlift: espalda, dorsal, glúteos, isquiotibiales y tronco. Incluye variantes apropiadas al equipo disponible, sin prescribir una sesión completa de máximos.
Usa SOLO el equipo enumerado en equipment. bodyweight indica sin material. Si un ejercicio requiere banco y mancuernas, incluye ambos en equipment. No inventes máquinas disponibles.
Para dosis por repeticiones usa reps como mínimo y reps_max como máximo (pueden ser iguales) y duration_seconds nulo. Para dosis por tiempo usa reps y reps_max nulos.
No generes imágenes, enlaces, cargas en kg, porcentajes de 1RM, diagnósticos ni promesas de resultado. El peso de un auxiliar no puede inferirse del récord de squat/bench/deadlift. Instrucciones breves, sin texto adicional.`;

// HTTP handler: el contrato anterior es puro y se verifica sin llamar servicios.
const functionVersion = "2026-11-26-soreness-v4";

const cors = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};
function json(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), { status, headers: {
    ...cors, "Content-Type": "application/json", "X-Function-Version": functionVersion,
  } });
}

class MobilityError extends Error {
  constructor(readonly code: string, readonly status: number, message: string) {
    super(message);
  }
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: cors });
  if (req.method !== "POST") return json({ error: "Usa POST" }, 405);
  const requestId = crypto.randomUUID();
  console.info("generate-mobility-block", { request_id: requestId, version: functionVersion, method: req.method });
  try {
    const url = Deno.env.get("SUPABASE_URL");
    const key = Deno.env.get("SUPABASE_ANON_KEY") ??
      JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS") ?? "{}").default;
    if (!url || !key) throw new MobilityError("CONFIGURATION_ERROR", 503, "Falta configuración de Supabase");
    const client = createClient(url, key, {
      global: { headers: { Authorization: req.headers.get("Authorization") ?? "" } },
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data, error } = await client.auth.getUser();
    if (error || !data.user) return json({ error: "Sesión no válida", request_id: requestId }, 401);
    const body = await req.json().catch(() => null);
    if (!body || !kinds.includes(body.kind) || !lifts.includes(body.lift)) {
      return json({ error: "kind y lift no válidos", request_id: requestId }, 400);
    }
    const equipment = body.equipment ?? ["bodyweight"];
    const soreness = body.soreness;
    if (!Number.isInteger(soreness) || soreness < 1 || soreness > 5) {
      return json({ error: "Dolor muscular no válido", code: "INVALID_INPUT", request_id: requestId }, 400);
    }
    if (!Array.isArray(equipment) || !equipment.length || equipment.length > equipmentOptions.length ||
      equipment.some((key: unknown) => typeof key !== "string" || !equipmentOptions.includes(key))) {
      return json({ error: "Equipo no válido", code: "INVALID_INPUT", request_id: requestId }, 400);
    }
    const available = [...new Set<string>(["bodyweight", ...equipment])];
    const apiKey = Deno.env.get("OPENAI_API_KEY");
    if (!apiKey) throw new MobilityError("CONFIGURATION_ERROR", 503, "Falta OPENAI_API_KEY en los secretos de la función");
    const response = await fetch("https://api.openai.com/v1/responses", {
      method: "POST", signal: AbortSignal.timeout(45000),
      headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        model: "gpt-4o-mini",
        instructions: systemPrompt + (soreness >= 4
          ? "\nEl atleta declara dolor muscular alto (4–5/5). Prioriza opciones suaves, sin cargas exigentes; recomienda menos volumen y no prometas tratar lesiones."
          : "\nEl dolor muscular declarado es moderado o bajo; mantén una propuesta progresiva y controlada."),
        input: JSON.stringify({ kind: body.kind, lift: body.lift, equipment: available, soreness }),
        max_output_tokens: 2400,
        text: { format: { type: "json_schema", name: "mobility_block", strict: true, schema } },
      }),
    });
    const result = await response.json().catch(() => {
      throw new MobilityError("INVALID_PROVIDER_RESPONSE", 502, "OpenAI devolvió una respuesta no JSON");
    });
    if (!response.ok) {
      const providerCode = typeof result?.error?.code === "string" ? result.error.code : null;
      const providerType = typeof result?.error?.type === "string" ? result.error.type : null;
      const providerMessage = typeof result?.error?.message === "string" ? result.error.message : null;
      console.error("generate-mobility-block OPENAI_REJECTED", {
        request_id: requestId,
        provider_status: response.status,
        provider_code: providerCode,
        provider_type: providerType,
        provider_message: providerMessage,
        provider_request_id: response.headers.get("x-request-id"),
      });
      return json({
        error: "No pudimos preparar los ejercicios. Inténtalo de nuevo más tarde.",
        code: "PROVIDER_ERROR",
        request_id: requestId,
        version: functionVersion,
      }, 502);
    }
    if (result.status !== "completed") throw new MobilityError("INCOMPLETE_RESPONSE", 502, "Respuesta de OpenAI incompleta");
    const contents = (result.output ?? []).flatMap((item: { content?: { type: string; text?: string }[] }) => item.content ?? []);
    const text = contents.find((item: { type: string }) => item.type === "output_text")?.text;
    if (!text) throw new MobilityError("INVALID_PROVIDER_RESPONSE", 502, "OpenAI no devolvió el bloque");
    let block;
    try { block = JSON.parse(text); }
    catch { throw new MobilityError("INVALID_PROVIDER_RESPONSE", 502, "El bloque no es JSON válido"); }
    block = normalizeBlock(block);
    const validationError = blockValidationError(block, body.kind, available);
    if (validationError) {
      console.error("generate-mobility-block INVALID_BLOCK", {
        request_id: requestId, kind: body.kind, lift: body.lift,
        reason: validationError,
      });
      throw new MobilityError("INVALID_PROVIDER_RESPONSE", 502, "Estructura, dosis o equipo del bloque no válidos");
    }
    // Solo propone; Flutter persiste después de confirmar bajo RLS del usuario.
    return json({ ...block, kind: body.kind, lift: body.lift, soreness, request_id: requestId, version: functionVersion });
  } catch (error) {
    console.error("generate-mobility-block", requestId, error);
    const timeout = error instanceof Error && (error.name === "TimeoutError" || error.name === "AbortError");
    const status = timeout ? 504 : error instanceof MobilityError ? error.status : 500;
    const code = timeout ? "GENERATION_TIMEOUT" : error instanceof MobilityError ? error.code : "INTERNAL_ERROR";
    return json({ error: "No pudimos preparar los ejercicios en este momento. Inténtalo nuevamente.", code, request_id: requestId }, status);
  }
});
