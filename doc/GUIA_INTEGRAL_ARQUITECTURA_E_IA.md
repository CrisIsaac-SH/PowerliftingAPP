# Guía integral de arquitectura, Edge Functions y evolución

> Referencia del **código local disponible**, revisada el 26-11-2026. Antes de concluir que una función en producción tiene este comportamiento, comparar su versión desplegada en Supabase con el `index.ts` local. Esta guía no ejecuta migraciones ni despliega funciones. Las claves privadas, sesiones y tokens nunca se copian a esta documentación.

Este documento prevalece como **inventario actual** frente a los `.md` anteriores, que registran etapas históricas y pueden describir contratos previos (por ejemplo, un `generate-mobility-block` sin `soreness`, o `analyze-set` como ausente antes de que apareciera su `index.ts` local). Se mantiene el historial de decisiones, pero para modificar una funcionalidad se empieza por los archivos reales indicados aquí.

## Índice

1. [Mapa de la aplicación y responsabilidades](#1-mapa-de-la-aplicación-y-responsabilidades)
2. [Entidades y persistencia](#2-entidades-y-persistencia)
3. [Actores, registro y navegación](#3-actores-registro-y-navegación)
4. [Edge Functions: inventario y contratos](#4-edge-functions-inventario-y-contratos)
5. [Algoritmos de carga y significado de IA](#5-algoritmos-de-carga-y-significado-de-ia)
6. [Secuencias de ejecución y escritura](#6-secuencias-de-ejecución-y-escritura)
7. [Autorización, secretos y despliegue](#7-autorización-secretos-y-despliegue)
8. [Evolución, errores encontrados y decisiones](#8-evolución-errores-encontrados-y-decisiones)
9. [Diagnóstico por síntoma](#9-diagnóstico-por-síntoma)
10. [Pruebas y cambios futuros](#10-pruebas-y-cambios-futuros)

## 1. Mapa de la aplicación y responsabilidades

La aplicación es Flutter/Dart con Supabase Auth + PostgreSQL y Edge Functions Deno/TypeScript. `lib/main.dart` inicializa Supabase y el `WeightUnitController` (`provider`), aplica tema oscuro rojo y abre `LoginScreen`. Las pantallas de `lib/screens/` hacen navegación, formularios y consultas; `lib/services/` coordina operaciones; `lib/utils/` alberga cálculos biomecánicos y de carga. **No existe una sola capa de repositorios que encapsule todas las consultas:** varias pantallas hablan directamente con Supabase.

| Responsabilidad | Implementación principal | Qué persiste |
| --- | --- | --- |
| Registro/login y rol | `login_screen.dart`, `auth_service.dart`, `complete_profile.dart`, `app_shell.dart` | Auth y `profiles` |
| Cuestionario inicial | `athlete_onboarding_screen.dart` | `athlete_assessments`; `profiles.onboarding_required` |
| Inicio atleta y métricas | `home_screen.dart` | Lee `workouts`, `sets`, metas semanales |
| Agenda actual | `train_hub_screen.dart`, `training_agenda_service.dart` | `workouts`/`sets` para principales; `mobility_blocks` para movilidad |
| Sesión/registro | `workout_composer_screen.dart`, `record_set_screen.dart` | `sets`, `workouts`, métricas IA; video opcional en S3 |
| Análisis de pose local | `ai_coach/pose_detector_view.dart`, `utils/rep_counter.dart`, `utils/form_safety.dart` | Devuelve `ai_metrics` a `record_set_screen.dart` |
| Coach y programa | `coach_home_screen.dart`, `coach_plan_workout_screen.dart`, `coach_program_editor_screen.dart`, `coach_program_ai_service.dart`, `training_service.dart` | `training_programs`, plantillas, `workouts`, `sets`, metas |
| Plan e historial atleta | `workout.dart`, `history_screen.dart`, `workout_detail_screen.dart` | Muestran plan frente a series realizadas |
| Fotos y ranking | `athlete_avatar_service.dart`, `widgets/athlete_avatar.dart`, `leaderboard_screen.dart` | Storage `athlete-avatars`, `profiles.avatar_path`; ranking RPC |

```mermaid
flowchart LR
  A[Atleta] --> UI[Flutter]
  C[Coach] --> UI
  UI --> AUTH[Supabase Auth]
  UI --> DB[(PostgreSQL + RLS)]
  UI --> S3[(S3 / MinIO: videos)]
  UI --> MOB[generate-mobility-block]
  UI --> COACH[generate-coach-program]
  UI --> ANALYZE[analyze-set]
  MOB --> OAI[OpenAI Responses API]
  COACH --> OAI
  ANALYZE --> OAI
  MOB --> AUTH
  COACH --> AUTH
  ANALYZE --> DB
  UI --> ML[ML Kit: landmarks en dispositivo]
  ML --> REP[RepCounter + FormSafety]
  REP --> UI
```

**Dos usos distintos de «IA»:** ML Kit y reglas locales analizan postura durante la grabación; OpenAI genera texto estructurado para bloques accesorios, programas del coach y feedback posterior a una serie. Las cargas de entrenamiento no se delegan sin validar a un modelo de lenguaje.

## 2. Entidades y persistencia

### 2.1 Identidad, clasificación y datos privados

| Tabla | Datos relevantes y relación | Consumidor |
| --- | --- | --- |
| `auth.users` | Identidad autenticada (`id` UUID) | Supabase Auth |
| `profiles` | `id` = usuario, `full_name`, `is_coach`, `weight_unit`, `avatar_path`, `onboarding_required` | Login, UI y foto |
| `athlete_assessments` | PK/FK `athlete_id`; experiencia, sedentarismo, ejercicio previo, familiaridad, días, equipo; `declared_sq_kg`, `declared_bp_kg`, `declared_dl_kg` | Sugerencias iniciales; **no** es historial |
| `coach_athletes` | Relación `coach_id` ↔ `athlete_id` | Tarjetas, autorización del coach |

`profiles.max_sq/max_bp/max_dl` existen en el esquema compartido, pero **no son la fuente del ranking**. Las marcas declaradas del cuestionario tampoco generan una fila artificial en `sets`. `weight_unit` cambia la presentación; pesos persistidos y referencias se expresan en kg.

### 2.2 Ejercicio, entrenamiento y planificación

| Entidad | Significado |
| --- | --- |
| `exercises` | Catálogo por UUID; nombres identificados como squat/sentadilla, bench/banca o deadlift/muerto. El catálogo debe contener los tres básicos para materializar un programa. |
| `workouts` | Una sesión fechada por `user_id`. `origin`: manual, ai o coach. `status` distingue planned/in_progress/completed/skipped. `program_id` enlaza al programa; `weekly_block_id` pertenece a un modelo anterior. |
| `sets` | Serie de un workout y ejercicio; `status = planned` indica prescripción, `status = completed` ejecución. Objetivos `target_weight`, `target_reps`, `target_rpe` no equivalen automáticamente a resultados. `ai_metrics` guarda el análisis de cámara. |
| `training_programs` | Programa `coach_id` → `athlete_id`, fechas, estado y `coach_notes`. |
| `program_day_templates` | Día de semana del programa (`weekday` 1–7). |
| `template_sets` | Series prescritas por ejercicio y día; peso/reps/RPE objetivo. |
| `weekly_goals` y `weekly_lift_goals` | Objetivo de sesiones por semana y carga por movimiento; `TrainingService` los actualiza al crear/editar programas. |
| `meets`, `daily_checkins` | Competencias y recuperación, utilizadas por `generate-workout` anterior. |
| `mobility_blocks` | Bloques personales de warmup/accessory/stretching; `items` JSONB, `lift`, `soreness`, `completed`, fecha y dueño. **No** cuentan como series de 1RM. |
| `weekly_blocks` | Modelo anterior de bloque de coach; `supabase_service.dart` contiene métodos para él. El asistente IA actual **no** crea aquí sus planes. |

Relaciones esenciales: `profiles` 1:N `workouts` 1:N `sets`; `exercises` 1:N `sets`; `training_programs` 1:N `program_day_templates` 1:N `template_sets`; `training_programs` 1:N `workouts`; `profiles` N:N mediante `coach_athletes`. La propuesta IA y la persistencia son pasos separados.

### 2.3 Orden de migraciones de este repositorio

1. Esquema base de Supabase: `profiles`, `workouts`, `sets`, `exercises`, `coach_athletes`, etc. **No hay una migración base completa en el repositorio**; el SQL exportado por el Dashboard que dice «for context only» no está pensado para ejecutarse literalmente.
2. `20261110_training_architecture.sql`: programas, plantillas, metas, columnas de estado/objetivos y políticas adicionales para coach.
3. `20261111_workout_context.sql`: `coach_notes`, competencias y check-ins.
4. `20261124_mobility_blocks.sql`: tabla de bloques personales e índice, RLS del propietario.
5. `20261125_accessory_blocks.sql`: permite `accessory` y añade `lift`.
6. `20261126_athlete_onboarding.sql`: evaluación y `onboarding_required`; añade `soreness` al bloque.
7. `20261126_avatar_leaderboard.sql`: bucket y políticas de avatares, columna `avatar_path` y RPC de ranking.

Confirmar cada tabla/columna/política en el **proyecto al que apunta `main.dart`** antes de desplegar la versión Flutter que la necesita. Las migraciones se ejecutan en SQL Editor o mediante un flujo controlado de CLI; no se ejecutan al arrancar Flutter.

## 3. Actores, registro y navegación

1. `LoginScreen` autentica y consulta `profiles(full_name, is_coach, onboarding_required)`. Si falta nombre abre `CompleteProfile`; si el usuario es coach abre `AppShell(isCoach: true)`; si es atleta nuevo con `onboarding_required = true`, abre `AthleteOnboardingScreen`; el resto entra a `AppShell(isCoach: false)`.
2. La migración deja a los perfiles existentes exentos (`false`) y usa `true` por defecto para perfiles creados después. `CompleteProfile` no envía al cuestionario a un perfil existente exento aunque se termine de completar su nombre.
3. En el cuestionario, un atleta con experiencia registra **tres 1RM declarados** como referencia provisional. Sin experiencia responde cinco cuestiones (sedentarismo, ejercicio previo, pesas, días disponibles y acceso a equipo). Al guardar la evaluación se actualiza el indicador del perfil; si no termina, vuelve al cuestionario al iniciar sesión.
4. `AppShell` distribuye por rol: atleta ve Home y `TrainHubScreen`; coach ve `CoachHomeScreen` y la sección Entrenar del coach. Desde el drawer de atleta se abren **Mis Entrenamientos**, QR, comunidad, ranking y cambio de unidades. La foto se cambia al tocar el avatar del encabezado.
5. `CoachHomeScreen` conserva las listas de atletas vinculados y disponibles. Muestra `avatar_path` donde exista; el vínculo en `coach_athletes` habilita el acceso del coach a su atleta.

**Fuente de verdad por sección:** `TrainHubScreen` enseña **hoy**; `WorkoutScreen` muestra programas del coach y workouts relacionados por `program_id`; `HistoryScreen` agrupa por fecha únicamente series/bloques **completados**. Ver un workout no lo completa. Una sesión futura no aparece en Hoy hasta que su fecha corresponda.

## 4. Edge Functions: inventario y contratos

**Reglas comunes:** las funciones reciben `Authorization` del cliente Flutter, usan un cliente Supabase con clave pública y ese token, validan la sesión con `auth.getUser()` y consultan según RLS. La clave privada `OPENAI_API_KEY` solo vive en secretos de Supabase. El `request_id` identifica una petición dentro de logs; los textos para el usuario son breves y los detalles se buscan en Edge Functions > Logs. Los ejemplos siguientes describen **forma y tipos**, no valores garantizados de una generación real.

### 4.1 `generate-mobility-block`: atleta → OpenAI → propuesta

**Archivo:** `supabase/functions/generate-mobility-block/index.ts` (único `index.ts`; no necesita `contract.ts`). **Invocador:** `TrainingAgendaService.generateMobility()` desde `TrainHubScreen._add()` cuando la opción es warmup, accessory o stretching.

```json
{"kind":"accessory","lift":"bench","equipment":["bodyweight","dumbbells","bench"],"soreness":2}
```

El usuario elige movimiento, equipo para auxiliares y dolor muscular 1–5 antes de la llamada. Warmup y stretching usan `bodyweight` por defecto. La función valida `kind ∈ {warmup,accessory,stretching}`, movimiento básico, equipo permitido y `soreness` entero 1–5. Usa OpenAI Responses API, `gpt-4o-mini`, `text.format: json_schema` estricto. Su prompt diferencia 5–6 auxiliares de 3–6 ejercicios de movilidad; para `soreness >= 4` pide opciones suaves. **No consulta el historial para elegir pesos accesorios ni diagnostica lesiones.**

```json
{
  "title":"Auxiliares de banca",
  "items":[{
    "name":"Ejercicio sugerido", "sets":3, "reps":8, "reps_max":12,
    "duration_seconds":null, "rest_seconds":90, "muscles":"Pecho y tríceps",
    "equipment":["dumbbells","bench"], "instructions":"Instrucción breve"
  }],
  "kind":"accessory", "lift":"bench", "soreness":2,
  "request_id":"<uuid>", "version":"2026-11-26-soreness-v4"
}
```

El ejemplo abrevia `items`: para accessory la respuesta **válida debe contener 5 o 6 elementos**. Cada auxiliar exige series 1–4, reps 5–20 con mínimo/máximo coherentes y sin duración; movilidad admite reps o tiempo 15–60 s. El validador exige nombres únicos, descanso 15–180 s y equipo disponible. `normalizeBlock` únicamente rellena `reps_max` nulo con `reps` y traduce equipo vacío a `bodyweight`; cualquier otra incoherencia se rechaza y se registra `INVALID_BLOCK` con motivo, sin registrar la rutina íntegra.

**Persistencia:** el resultado solo aparece como preview en `TrainingBlockTable`. Si el atleta confirma, `TrainingAgendaService.saveMobility()` inserta `mobility_blocks` con fecha, tipo, ejercicio, dolor e `items`; cancelar no escribe nada. El bloque se muestra en Hoy y puede marcarse `completed` al revisarlo; Historial solo incorpora los completados. No se crea una fila de `sets` ni se aumenta el 1RM por un estiramiento.

**Errores:** 400 entrada incorrecta, 401 sesión no válida, 502 rechazo OpenAI (`PROVIDER_ERROR`) o formato inválido, 503 configuración faltante, 504 timeout, 500 inesperado. El evento `OPENAI_REJECTED` registra estado/código/mensaje del proveedor sin revelar la clave. El evento `INVALID_BLOCK` indica la regla que falló. Un 502 por formato no demuestra que se haya agotado la cuota: ver el `code` de la respuesta.

### 4.2 `generate-coach-program`: coach → OpenAI → propuesta

**Archivo:** `supabase/functions/generate-coach-program/index.ts` (un solo archivo). **Invocador:** `CoachProgramAiService.suggest()` desde `CoachPlanWorkoutScreen`. La función **no inserta programas**.

```json
{"athlete_id":"<uuid-del-atleta-vinculado>","instruction":"mejorar press banca"}
```

1. Valida JSON e instrucción de 3–500 caracteres, sesión del coach y fila `coach_athletes(coach_id, athlete_id)`; sin vínculo responde 403.
2. Lee por páginas de 500 las `sets` completadas del atleta con peso positivo y 1–10 reps; identifica tres básicos en `exercises(name)`. Calcula el mejor 1RM estimado por movimiento. No toma `athlete_assessments` como resultado ejecutado.
3. Pide a OpenAI tres días con 1–2 básicos por día, 2–4 series, 2–8 reps y RPE 6–8. La instrucción del coach es contexto: no decide permisos ni cambia el esquema. Si hay cuatro días válidos toma tres; si hay menos de tres o una prescripción incoherente vuelve a pedir **una sola vez**. Registra `INVALID_DAYS` con `request_id` y `reason` si persiste el problema.
4. El servidor asigna lunes (`weekday:1`), miércoles (`3`) y viernes (`5`). **OpenAI no decide los kilos**: si existe 1RM registrado, el servidor multiplica por 78% (2–3 reps), 72% (4–5) o 65% (6–8), redondea hacia abajo a 2.5 kg y usa un mínimo de 2.5 kg; sin serie registrada devuelve `target_weight_kg: null`.

```json
{
  "title":"Énfasis en banca", "duration_weeks":4, "request_id":"<uuid>",
  "days":[
    {"weekday":1,"focus":"Banca","lifts":[{"exercise":"bench","sets":3,"reps":5,"rpe":7,"target_weight_kg":80}]},
    {"weekday":3,"focus":"Tirón","lifts":[{"exercise":"deadlift","sets":2,"reps":3,"rpe":7,"target_weight_kg":null}]},
    {"weekday":5,"focus":"Sentadilla","lifts":[{"exercise":"squat","sets":2,"reps":5,"rpe":7,"target_weight_kg":100}]}
  ]
}
```

**Guardado después de confirmar:** `CoachProgramAiService.assign()` comprueba días 1/3/5, valores y ejercicios del catálogo; convierte cada `sets` numérico en esa cantidad de `PlannedSetDraft`. `TrainingService.createProgram()` crea un programa de cuatro semanas que empieza el próximo lunes (o el mismo día si hoy es lunes) y termina 27 días después. Escribe plantillas, workouts `origin=coach/status=planned`, sets `status=planned` y metas semanales. `coach_notes` conserva la instrucción. Si se cambia el prompt, el preview anterior se descarta. El programa aparece en Mis Entrenamientos > Plan del Coach y la sesión fechada en Entrenar el día correspondiente.

**Límite operativo:** la materialización es una secuencia de operaciones PostgREST, **no una transacción atómica única**; si falla la asignación a mitad de camino, comprobar el programa y sus workouts antes de volver a pulsar Asignar, para evitar duplicados. Si se requiere atomicidad futura, mover la operación a una función SQL transaccional/RPC con las mismas validaciones de vínculo.

**Errores:** 400 entrada, 401 sesión, 403 atleta no vinculado, 502 rechazo OpenAI/`INVALID_DAYS` después del reintento, 500 excepción no clasificada (incluidos errores SQL de consulta). No confundir un preview 200 con asignación ya persistida. La UI no imprime errores técnicos al coach, pero deja detalles en consola y logs del backend.

### 4.3 `analyze-set`: feedback posterior a una serie ya guardada

**Archivo local:** `supabase/functions/analyze-set/index.ts`. **Invocador:** `RecordSetScreen._guardarSet()` después de insertar/actualizar `sets`. **No** genera programas, ni auxiliares, ni cuenta repeticiones del stream. La cámara y `RepCounter` producen previamente `ai_metrics`.

```json
{"set_id":"<uuid-de-serie-guardada>"}
```

Flutter la invoca **solo si** `ai_metrics.repetitions` es una lista no vacía y `ai_metrics.set_summary` es un mapa. La función comprueba entorno, clave de OpenAI y encabezado Bearer; construye un cliente Supabase con el token; lee `sets(id, exercise_id, weight, reps, rpe, ai_metrics)` y el nombre en `exercises`. Exige métricas, extrae `reps_detected`, `valid_reps`, `repetitions` y `set_summary`; llama a OpenAI Responses API con `gpt-4o-mini` y un esquema JSON de cuatro campos:

```json
{
  "summary":"Resumen breve basado en datos medidos",
  "strengths":["Punto sustentado por métricas"],
  "issues":["Aspecto observado"],
  "recommendations":["Sugerencia concreta"]
}
```

El prompt prohíbe inventar ángulos, asimetrías, lesiones o tendencias sin datos. Antes de guardar vuelve a leer `ai_metrics` y actualiza **el mismo JSON** con `openai_analysis`, preservando los otros campos. Respuesta de éxito: `success: true`, `set_id`, `openai_analysis`, `request_id`. Se consulta en `AiFeedbackScreen` y en el detalle de un workout. Un fallo del feedback no deshace la serie previamente guardada; el guardado y el análisis son operaciones separadas.

**Advertencia de implementación:** el archivo local comprueba que haya un encabezado Bearer, pero **no ejecuta `auth.getUser()` explícitamente** ni valida dueño de workout en código: depende del acceso por token y de RLS para SELECT/UPDATE de `sets`. Es una limitación a revisar si cambian políticas o roles. Los logs marcan pasos como `09_READING_SET`, `17_SENDING_REQUEST_TO_OPENAI` y `23_SAVING_ANALYSIS`; el error incluye `step` y `request_id`. Un 403 al guardar después de analizar orienta a políticas de actualización; 422 a métricas incompletas.

### 4.4 `generate-workout`: generador anterior basado en reglas

**Archivo:** `supabase/functions/generate-workout/index.ts`. `TrainingService.requestGeneratedWorkout()` todavía define cómo invocarlo con `{"date":"YYYY-MM-DD"}` y `saveGeneratedWorkout()` puede guardar `origin=ai` con series planned. **La búsqueda del código Flutter no encontró un botón actual que llame a esos métodos**: el menú nuevo usa cálculo Dart para un básico, `generate-mobility-block` para movilidad y `generate-coach-program` para el coach. La versión remota de `generate-workout` puede no coincidir con el archivo local; comparar antes de reutilizarla.

El archivo local valida usuario, lee `weekly_goals`/`weekly_lift_goals`, historial, `meets`, `daily_checkins` y notas de programa, calcula una fase base/volumen/fuerza/pico/competencia, elige levantamientos por objetivo o día de semana y devuelve `sets` con `exercise`, `target_weight_kg`, `target_reps`, `target_rpe`, además de `phase`, `weeks_out`, `meet`. Si un objetivo semanal de peso existe, el archivo local lo usa **antes** que el 1RM del historial; si no hay datos usa starters 20/20/40 kg. Con fatiga (`sueño < 6`, dolor `>= 4` o `feeling = mal`) reduce una serie y puede disminuir la carga; RPE alto esta semana también la reduce. Las consultas locales no revisan todos sus `error`, de modo que un fallo de lectura podría parecer ausencia de datos. Es una lógica heredada pendiente de alinear con los modelos nuevos, **no un prompt de OpenAI**. El archivo local usa `peso × (1 + reps / 30)` para más de una repetición y devuelve 401/500 en errores generales.

## 5. Algoritmos de carga y significado de IA

| Contexto | Fuente y cálculo | Autoridad del resultado |
| --- | --- | --- |
| 1RM mostrado por Flutter | `PowerliftingUtils.calcular1RM`: 1 rep = peso; más reps = `peso × (1 + reps/30)` | Estimación, no medición directa de 1RM |
| Básico añadido desde `TrainHubScreen` | Serie completed reciente (últimos 90 días, si existe); si no, histórico. `MainLiftPrescription`: rango 70–80%, inicio 75% del mejor 1RM estimado, 3×5. Redondeo hacia abajo a 2.5 kg. | Sugerencia editable |
| Atleta experimentado sin series | `athlete_assessments.declared_*_kg`: rango 60–70%, inicio 65%. **Marca declarada**, no realizada. | Referencia provisional |
| Principiante sin series | 2×5 sin peso obligatorio; después se toma carga realizada. Con dos fechas distintas de series completadas y RPE reciente <= 7, `beginnerProgress` sugiere +2.5 kg; si no, mantiene. | Progresión simple, no periodización clínica |
| Programa coach con IA | OpenAI propone movimiento/series/reps/RPE; el servidor calcula 78/72/65% según reps desde series completed, o peso nulo sin marca. | Coach revisa y confirma |
| Warmup/accesorio/stretching | OpenAI sugiere nombres/dosis/equipo. | No asigna kg de básicos a accesorios |
| Ranking | RPC `athlete_leaderboard`: mayor 1RM estimado de series completed, peso >0, reps 1–10; total = suma SQ+BP+DL; excluye marcas declaradas. | Clasificación de resultados registrados |

Todos los pesos persistidos de referencia son kg. En Flutter `WeightUnitController` transforma entrada/salida cuando el usuario elige libras. **Un entrenamiento planned tiene objetivos, no marca realizada**; no debe alimentar estimaciones ni ranking.

## 6. Secuencias de ejecución y escritura

### 6.1 Atleta crea bloque con IA

```mermaid
sequenceDiagram
  actor A as Atleta
  participant U as TrainHubScreen
  participant S as TrainingAgendaService
  participant F as generate-mobility-block
  participant O as OpenAI
  participant D as PostgreSQL
  A->>U: +, tipo, movimiento, equipo, dolor 1–5
  U->>S: generateMobility(kind,lift,equipment,soreness)
  S->>F: invoke(body) + token de sesión
  F->>F: getUser y validar datos
  F->>O: Responses API + esquema estricto
  O-->>F: JSON de ejercicios
  F->>F: normalizar y validar
  F-->>U: propuesta + request_id
  A->>U: revisar y confirmar
  U->>D: INSERT mobility_blocks
  D-->>U: bloque visible en Hoy
```

Si el usuario cancela, no hay INSERT. Marcar completado hace UPDATE del bloque; solo entonces aparece en el historial realizado.

### 6.2 Coach asigna programa

```mermaid
sequenceDiagram
  actor C as Coach
  participant U as CoachPlanWorkoutScreen
  participant F as generate-coach-program
  participant O as OpenAI
  participant S as CoachProgramAiService / TrainingService
  participant D as PostgreSQL
  actor A as Atleta
  C->>U: Escribir objetivo y generar
  U->>F: athlete_id + instruction + token
  F->>D: Verificar coach_athletes y leer sets completed
  F->>O: Tres días y estructura controlada
  O-->>F: Propuesta JSON
  F->>F: Validar, calcular kg o null
  F-->>U: Tarjetas para revisar
  C->>U: Asignar al atleta
  U->>S: draftsFromProposal + createProgram
  S->>D: training_programs, templates, workouts, sets, weekly_goals
  A->>D: Consultar programa y sesiones planned
```

### 6.3 Registrar serie con cámara y feedback

`RecordSetScreen` resuelve `exercise_id` y abre `PoseDetectorView` con el movimiento. `camera` entrega frames a ML Kit; `PoseMathUtils` obtiene ángulos; `AngleSampleGate` rechaza saltos imposibles; `RepCounter` exige setup y mide repeticiones; `FormSafety` y `FormAlertLatch` generan alertas. El preview devuelve `ai_metrics` y ruta opcional del video. Al confirmar: se crea workout manual si es nuevo (o se reutiliza el set planned), se transforma peso a kg, intenta subir video a S3, se inserta/actualiza `sets`, y solo entonces se invoca `analyze-set` si hay datos de repetición/resumen. `ai_metrics.openai_analysis` queda como feedback posterior, no como fuente de las repeticiones.

### 6.4 Visualización sin confundir planes y ejecución

`WorkoutScreen` agrupa programas de coach y workouts por `program_id` en «Plan del Coach». El atleta puede abrir un día futuro en el compositor sin que ello lo complete. `WorkoutComposerScreen` registra cada serie a través de `RecordSetScreen`; `TrainingService.completeWorkoutIfDone` marca workout completo cuando no quedan sets planned. `TrainHubScreen` carga solo fecha actual. `HistoryScreen` agrupa workouts/sets completed y bloques de movilidad completed por `date`, conservando cada `workout_id` para abrir el detalle.

## 7. Autorización, secretos y despliegue

- La clave pública del cliente configura Supabase en `main.dart`; por sí sola **no** equivale al token del usuario. Edge Functions necesitan la sesión del llamador y RLS aplicable. `OPENAI_API_KEY` solo debe configurarse en **Supabase > Edge Functions > Secrets**; si vence, OpenAI responde `401 expired_secret_key` y la función puede traducirlo a `502 PROVIDER_ERROR`.
- `generate-coach-program` exige vínculo `coach_athletes` antes de consultar datos del atleta. La UI no sustituye la protección del servidor; `TrainingService.createProgram` depende además de las políticas de escritura de `training_programs`, `workouts`, `sets` y metas.
- `mobility_blocks` usa política RLS de propietario: cada atleta gestiona sus bloques. `athlete_assessments` es de lectura/escritura del dueño. El avatar está en bucket de lectura pública `athlete-avatars` con permisos de escritura por carpeta del usuario.
- La RPC `athlete_leaderboard()` es `SECURITY DEFINER` y expone **solo** nombre, avatar y máximos calculados de series completadas a usuarios autenticados; su ejecución se revoca a `anon` y `public` en la migración. No comunica correo ni respuestas privadas.
- Migraciones `20261110_...` y `20261111_...` antes de los programas; migraciones de movilidad y onboarding antes de usar los nuevos campos; migración de avatar/ranking antes de consultar `avatar_path`/RPC. **El flujo IA del coach no requiere una columna `ai_prompt_used` en workouts.**
- Los `index.ts` de `generate-mobility-block` y `generate-coach-program` están preparados para pegarse como **un solo archivo cada uno** en el editor de Supabase. `contract.test.ts` es una prueba local, no se pega en el Dashboard. Tras pegar, hay que pulsar **Deploy** y verificar el nombre exacto y la URL de la función en el mismo proyecto. `generate-workout` y `analyze-set` son rutas separadas.

**Lista de cambios por contrato al evolucionar el sistema:** si agregas un campo a un bloque, actualiza el formulario que lo recoge, el cuerpo enviado por el servicio, validación/prompt/esquema de la función, la respuesta JSON, la columna o JSONB persistidos, la pantalla que lo muestra, la migración SQL, RLS y pruebas. Para un nuevo movimiento, revisa además `TrainingService.liftKey`, la tabla `exercises`, las reglas de cámara, los RPC del ranking y el validador de cada Edge Function; una simple edición del prompt no actualiza esos componentes.

Para una prueba de integración usar dos cuentas reales con vínculo coach-atleta. No poner tokens ni claves de OpenAI en capturas, documentación o logs compartidos.

## 8. Evolución, errores encontrados y decisiones

| Síntoma observado | Causa confirmada | Cambio / razonamiento |
| --- | --- | --- |
| `git pull` decía que sobrescribiría `pubspec.lock` y registrantes generados | Archivos locales modificados | Se protegieron temporalmente los cambios y se actualizó sin perder trabajo; el lock quedó local. Trabajo Git posterior se mantiene sin subir por petición del usuario. |
| Bandas amarillas/negras `RenderFlex overflow` en Registrar Serie | Título y estado en fila de ancho fijo | Encabezado responsive en `record_set_screen.dart`, adaptando posición al ancho. |
| Entrenar mostraba tres botones y no el plan del día | Navegación anterior no priorizaba sesiones asignadas | `TrainHubScreen` muestra workouts fechados de hoy y acceso fijo a grabación y menú +. |
| Rutinas con pesos demasiado bajos | Generador heredado usaba `weekly_lift_goals` como prioridad y starters silenciosos; podía confundir lectura fallida con datos ausentes | Nuevo flujo de básicos usa historial completado, rango explicado y marca declarada provisional; `generate-workout` heredado sigue existiendo pero no gobierna el menú actual. |
| `PGRST205` mobility_blocks | Tabla no presente o caché REST no actualizada | Migración de movilidad, permisos/RLS y `notify pgrst, 'reload schema'`. Se separó movilidad de `sets` para no contaminar 1RM. |
| `404 NOT_FOUND` al invocar `generate-mobility-block` | Función ausente en proyecto/slug consultado | Crear y desplegar función con nombre exacto, no pegar código en `analyze-set`. |
| Editor de Dashboard borraba `contract.ts` | Función dependía de import local que no permanecía en editor | Esquema, prompt y validador integrados en un único `index.ts`. |
| `502 PROVIDER_ERROR`, OpenAI `401 expired_secret_key` | Secreto de OpenAI caducado | Sustituir `OPENAI_API_KEY` en Supabase, sin publicarla en Flutter; logs con `request_id`, código/mensaje del proveedor. |
| Una generación funcionó pero otras devolvían `INVALID_PROVIDER_RESPONSE` | Validador local rechazaba detalles del JSON de OpenAI | `blockValidationError` informa campo exacto; normalización limitada de `reps_max`/equipo vacío, preservando comprobaciones de dosis y seguridad. No probar a ciegas múltiples llamadas. |
| `PGRST204 ai_prompt_used` en el botón antiguo del coach | La pantalla simulaba tres workouts e intentaba insertar una columna inexistente | Se eliminó la simulación; IA devuelve propuesta; el coach confirma y `TrainingService.createProgram` usa tablas de planificación existentes. |
| `500 Días no válidos` en primera generación coach | IA no siempre producía exactamente tres días para un objetivo de un solo movimiento | Prompt explícito para tres días, normalización de título/cuarto día y un reintento acotado; registrar `INVALID_DAYS` y motivo. Puede consumir hasta dos llamadas OpenAI. |
| Ranking ficticio / foto ausente en coach | Pantalla tenía 10 usuarios de ejemplo; tarjetas consultaban profiles sin `avatar_path` y dibujaban icono fijo | RPC de resultados completed, Storage de avatar y componente compartido en tarjetas, con icono de respaldo. |

Estas correcciones son independientes: cambiar la Edge Function de movilidad **no** arregla la simulación del coach; cambiar `analyze-set` **no** modifica el peso de una rutina; crear un workout **no** convierte una marca declarada en resultado registrado.

## 9. Diagnóstico por síntoma

**Primero identificar la capa:**

1. Si Flutter recibe `Failed host lookup`, verificar red/DNS y Project URL: la petición ni siquiera llegó a Auth.
2. Si llega `FunctionsHttpException 404` con `NOT_FOUND`, verificar slug, proyecto y Deploy: la pasarela no encontró el handler.
3. Si la función responde 401, distinguir pasarela previa al handler de `getUser()` dentro; comprobar sesión del usuario y no confundir clave pública con JWT.
4. Si responde 403 en plan de coach, verificar coach autenticado y vínculo `coach_athletes`; si el preview existe pero falla el guardado, revisar RLS de escritura y estado parcial de la materialización.
5. Si es 400, comparar `kind/lift/equipment/soreness` o `athlete_id/instruction` con el contrato y verificar que el móvil llama a la versión desplegada.
6. Si es 502, leer el `code` y buscar **el `request_id` que devuelve la función** en sus Logs. En eventos Supabase también aparece otro `metadata.request_id` del gateway: no son necesariamente el mismo identificador. `PROVIDER_ERROR` apunta a OpenAI; `INVALID_PROVIDER_RESPONSE`, `INVALID_BLOCK` e `INVALID_DAYS` a validación tras respuesta. Ver el mensaje del log antes de tocar claves o porcentajes.
7. `PGRST204` indica columna solicitada inexistente; `PGRST205` tabla no encontrada; `PGRST202` función RPC ausente. Confirmar migración y ejecutar `notify pgrst, 'reload schema';` cuando el objeto ya exista.
8. Si el atleta ve un programa pero no en Hoy, consultar fecha de `workouts` materializados. Si aparece en Hoy pero no en Historial, comprobar que realmente haya `sets.status = completed`. Si el ranking muestra menos kg que una marca declarada, ese comportamiento es intencional.

**Consultas de diagnóstico de solo lectura** (usar en proyecto correcto; sustituir UUID con uno real, sin publicar PII):

```sql
select id, coach_id, athlete_id, status, start_date, end_date
from public.training_programs where athlete_id = '<uuid-atleta>';

select id, date, origin, status, program_id
from public.workouts where user_id = '<uuid-atleta>' order by date desc;

select s.id, s.workout_id, s.status, s.weight, s.reps,
       s.target_weight, s.target_reps, e.name
from public.sets s join public.exercises e on e.id = s.exercise_id
join public.workouts w on w.id = s.workout_id
where w.user_id = '<uuid-atleta>' order by w.date desc;

select schemaname, tablename, policyname, cmd
from pg_policies where schemaname = 'public'
and tablename in ('training_programs','program_day_templates','template_sets','workouts','sets','mobility_blocks');
```

El SQL Editor suele ejecutar con privilegios elevados; una consulta allí **no verifica** que una política permita la operación desde la sesión Flutter. Repetir pruebas como atleta/coach autenticados.

## 10. Pruebas y cambios futuros

```sh
flutter test --no-pub
dart analyze lib/screens/coach_plan_workout_screen.dart lib/screens/workout.dart lib/services/coach_program_ai_service.dart
node --experimental-strip-types --test supabase/functions/generate-coach-program/contract.test.ts
node --experimental-strip-types --test supabase/functions/generate-mobility-block/contract.test.ts
node --experimental-strip-types --check supabase/functions/generate-coach-program/index.ts
```

Estas pruebas verifican utilidades, mapeo de propuestas, contrato y sintaxis; **no sustituyen** pruebas de RLS, SQL, llamadas reales a OpenAI, cámara ni uso en dispositivo. Antes de modificar un contrato: localizar su invocador, respuesta, mapeo a catálogo, tabla de destino, política RLS y pantalla que lee el resultado; después actualizar pruebas y esta guía.

Mejoras identificadas, no implementadas como parte de esta documentación: transacción SQL única para asignación de coach; límites/paginación del historial/ranking en clientes grandes; auditoría completa de errores de consultas de `generate-workout` antes de reutilizarlo; revalidación explícita de identidad y propiedad en `analyze-set`; verificación de integración de todas las funciones desplegadas frente a sus archivos locales. No interpretar estos puntos como capacidades actuales.

### Guías complementarias

- [Programa IA del coach](PROGRAMA_COACH_IA.md)
- [Onboarding, cargas e historial](ONBOARDING_CARGAS_HISTORIAL.md)
- [Bloques auxiliares y contrato](BLOQUES_AUXILIARES_IA.md)
- [Activación de movilidad en Supabase](ACTIVAR_MOVILIDAD_SUPABASE.md)
- [Solución de 404 y 502 en funciones](RESOLVER_404_BLOQUES_IA.md)
- [Avatares y ranking](AVATARES_Y_RANKING.md)
