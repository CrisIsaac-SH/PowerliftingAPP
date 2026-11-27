# Propuesta IA y asignación del coach

## Causa del error anterior

`CoachPlanWorkoutScreen` esperaba dos segundos y trataba de insertar `coach_id` y `ai_prompt_used` en `workouts`. Estas columnas no existen en el esquema compartido; `PGRST204` es la respuesta de PostgREST. No hace falta añadirlas: se eliminó la simulación y se usa `training_programs` + `program_day_templates` + `template_sets` + `workouts`/`sets` planificados.

## Qué se implementó

- Se mantienen las tarjetas de atletas vinculados y disponibles en `coach_home_screen.dart`. Ahora ambas consultan `profiles.avatar_path` y muestran la foto existente; las marcas de tarjetas excluyen sets `planned`.
- Al tocar un atleta vinculado se abre el asistente. El botón **Generar propuesta** invoca `generate-coach-program`, sin escribir en las tablas. El coach revisa tres tarjetas: lunes/miércoles/viernes, uno o dos básicos por día, series, repeticiones, RPE y peso sugerido en kg/lb. Si no hay historial completado, la carga queda **A definir**.
- **Asignar al atleta** usa `TrainingService.createProgram`: programa activo de 4 semanas, tres plantillas semanales y sesiones fechadas materializadas. Cancelar/descartar no escribe nada. Cambiar el prompt invalida el preview anterior.
- En sidebar > Mis Entrenamientos > Plan del Coach, el atleta abre el programa, ve objetivo, fechas, días y series. Solo al ejecutar series se consideran completadas. La pestaña Historial muestra workouts completados. La agenda `TrainHubScreen` sigue mostrando lo previsto para hoy.
- Los programas creados por el editor manual (`CoachProgramEditorScreen`) siguen disponibles, con las mismas tablas.

## Preparación en Supabase

1. Confirmar en el proyecto de `lib/main.dart` que las migraciones `20261110_training_architecture.sql` y `20261111_workout_context.sql` ya se aplicaron. El esquema compartido contiene las tablas; verificar también las **políticas RLS** de `training_programs`, plantillas, `workouts`, `sets` y `coach_athletes`.
2. Edge Functions > crear una función con nombre exacto **`generate-coach-program`** y pegar íntegramente `supabase/functions/generate-coach-program/index.ts` en un único archivo. Deploy. No reutilizar ni reemplazar `analyze-set`, `generate-mobility-block` o `generate-workout`.
3. Usa `OPENAI_API_KEY` del mismo proyecto; no se incluye en Flutter. La función valida la sesión y la vinculación coach-atleta antes de consultar el historial; trabaja con series completadas. OpenAI elige estructura, pero el servidor calcula porcentajes del 1RM histórico y redondea a discos de 2.5 kg. No usa marcas declaradas como resultados realizados.
4. Probar como coach con atleta vinculado: generar, revisar, descartar (sin filas nuevas); repetir y asignar. Verificar `training_programs`, `program_day_templates`, `template_sets`, `workouts` origin coach y `sets` planned. Iniciar sesión como atleta y abrir Mis Entrenamientos > Plan del Coach; comprobar también la fecha programada en Entrenar. Completar una serie y revisar Historial.

## Contrato y límites

Entrada autenticada: `{"athlete_id":"<uuid>","instruction":"mejorar press banca"}`. La salida es `title`, `duration_weeks: 4`, `request_id` y `days` con `weekday` (1,3,5), `focus` y `lifts` (`exercise`, `sets`, `reps`, `rpe`, `target_weight_kg` opcional). Se exigen tres días y 1–2 movimientos por día, 2–4 series, 2–8 reps y RPE 6–8. El coach sigue siendo responsable de revisar y ajustar futuras prescripciones. No se genera un programa a partir de un prompt sin confirmar.

## Diagnóstico

- `404 NOT_FOUND`: función aún no desplegada con el nombre correcto en ese proyecto.
- `403 Atleta no vinculado`: falta fila `coach_athletes` para el coach autenticado.
- `502`: consultar logs de `generate-coach-program` por `request_id` y verificar acceso a OpenAI.
- Error al **asignar** tras preview: revisar RLS y tablas de arquitectura de entrenamiento; `TrainingService.createProgram` realiza varias escrituras secuenciales. Si alguna falla, revisar el estado del programa en Supabase antes de volver a asignar para no duplicarlo.
- Foto ausente en coach: comprobar migración `20261126_avatar_leaderboard.sql`, `profiles.avatar_path`, bucket `athlete-avatars` y actualizar tarjetas al volver al panel.
- Entrenamiento no aparece hoy: el programa se programa desde el próximo lunes (o hoy si es lunes); el calendario diario solo muestra la fecha correspondiente. En Mis Entrenamientos puede verse el plan completo.

## Archivos

`lib/screens/coach_plan_workout_screen.dart`, `lib/services/coach_program_ai_service.dart`, `lib/screens/coach_home_screen.dart`, `lib/screens/workout.dart`, `supabase/functions/generate-coach-program/index.ts`.

Solo cambios locales en el repositorio. Despliegue y comprobación con cuentas reales pendientes de ejecutar en Supabase; sin commit ni push.

Verificación local: `flutter test --no-pub` pasó (83 pruebas, incluidas dos del planificador), el análisis dirigido de planificador, vista del atleta, servicio y test no tiene incidencias, y `node --experimental-strip-types --check supabase/functions/generate-coach-program/index.ts` pasó. La interacción autenticada, RLS y respuesta real de OpenAI siguen pendientes de comprobar tras desplegar en Supabase. `git diff --check` señala únicamente un espacio final en `android/app/src/main/AndroidManifest.xml`, archivo previamente modificado por el usuario que esta implementación no tocó.

## Corrección para `Días no válidos`

Los logs de la primera versión mostraron `500` con `Error: Días no válidos` para un objetivo como «mejorar press banca». La función llegó a OpenAI, pero su respuesta no pasó la validación local de exactamente tres días o título válido. No es una falla de la tabla ni del teléfono y no se debe añadir `ai_prompt_used` a `workouts`.

Se aclaró en el prompt que debe generar lunes/miércoles/viernes aunque el objetivo sea un solo levantamiento. El normalizador recorta un cuarto día y títulos excesivamente largos y vuelve a solicitar una única vez si hay menos de tres días o una sesión fuera de rango. Si vuelve a fallar, registra en Logs `generate-coach-program INVALID_DAYS` con `request_id` y `reason` (sin registrar el objetivo privado del coach). Una prueba puede consumir hasta dos llamadas OpenAI; no reintentar repetidamente si aparece este error. Reemplazar **todo** el `index.ts` de la función en el Dashboard, pulsar Deploy y hacer una prueba nueva; `contract.test.ts` es solo local y no se despliega. El botón del coach es rojo como el resto de la app.
