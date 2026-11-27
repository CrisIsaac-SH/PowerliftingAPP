# Onboarding, cargas e historial diario

## Orden de activación

1. Ejecutar `supabase/migrations/20261126_athlete_onboarding.sql` en SQL Editor del proyecto configurado mediante `SUPABASE_URL` **antes de distribuir esta versión de Flutter**. La migración presupone que `mobility_blocks` ya existe; si falta, ejecutar antes `20261124_mobility_blocks.sql` y `20261125_accessory_blocks.sql`. No pegar el volcado contextual de tablas.
2. Comprobar `profiles.onboarding_required`, `athlete_assessments` y `mobility_blocks.soreness` desde Table Editor. Revisar `pg_policies` para `athlete_assessments_owner`. Los perfiles existentes reciben `false`; los creados después reciben `true` por defecto. No se modifican sus marcas históricas.
3. En Supabase > Edge Functions > `generate-mobility-block`, sustituir por completo el `index.ts` local y pulsar Deploy. Sigue siendo un solo archivo. `OPENAI_API_KEY` continúa igual; no se toca `analyze-set` ni `generate-workout`.
4. Reiniciar Flutter y probar con una cuenta de atleta creada **después** de la migración. Las cuentas existentes no ven el cuestionario. El coach tampoco.

## Flujo del cuestionario

`CompleteProfile` guarda `profiles`. Si es un atleta nuevo, abre `AthleteOnboardingScreen`; `LoginScreen` retoma ese paso mientras `onboarding_required = true`. La pregunta de bifurcación es «¿Has practicado powerlifting?».

- Sí: 1RM de squat, bench y deadlift como **declaraciones**, en unidad de pantalla convertida a kg. Se guardan en `athlete_assessments`, no en `sets`, ni en `workouts`. Son una referencia provisional hasta haber completado series reales.
- No: sedentarismo (1–5), ejercicio regular previo, familiaridad con pesas, días disponibles (1–7) y acceso a equipo. No se inventa un 1RM ni una carga a partir de respuestas subjetivas; se ofrecen 2×5 sin peso obligatorio, dejando al atleta seleccionar una carga cómoda al registrar.

El servicio escribe la evaluación y luego marca `profiles.onboarding_required = false`; si se interrumpe, se retoma al iniciar sesión. El acceso a la tabla está limitado al usuario autenticado por RLS. Para depurar errores consultar las políticas propias de `profiles`, las de `athlete_assessments` y el log `Onboarding` en Flutter.

## Explicación de la carga

`TrainingAgendaService.suggestion()` consulta series completadas del ejercicio, prioriza los últimos 90 días y usa el histórico completo si no encuentra datos recientes. `MainLiftPrescription` toma el mayor 1RM estimado de 1–10 repeticiones y propone 70–80%, con punto inicial en 75%, redondeado hacia abajo a 2.5 kg. Muestra texto explicativo y las unidades preferidas del atleta.

Cuando aún no hay series, la rama de atleta experimentado usa el 1RM **declarado** y propone 60–70% con punto inicial en 65%. La rama principiante propone 2×5 sin peso obligatorio; el usuario decide y registra su primer peso. Después se mantiene la última carga realizada; solo tras dos días distintos de series completadas y un RPE reciente informado de 7 o menos propone subir 2.5 kg. Con RPE alto o ausente no incrementa. Las marcas declaradas nunca se muestran como series ejecutadas. Los usuarios existentes sin evaluación y sin historial mantienen el aviso de falta de marca.

## Dolor antes de la IA

`TrainHubScreen` pregunta dolor muscular (1–5) solo al crear un bloque `warmup`, `accessory` o `stretching`. `TrainingAgendaService.generateMobility` envía `soreness` junto con `kind`, `lift` y `equipment`. La Edge Function valida ese número y añade al prompt una instrucción conservadora si es 4 o 5. Lo devuelve en la propuesta y se persiste como `mobility_blocks.soreness` cuando el usuario confirma. Abrir un bloque existente no genera otra llamada ni repite la pregunta. El principal sigue siendo calculado localmente, no con OpenAI.

## Historial por fecha

`HistoryScreen` consulta workouts con sus sets y los bloques completados de movilidad. Agrupa por `date`; cada fecha se expande y mantiene los `workout_id` para abrir sus detalles. Solo se muestran sets con `status = completed` y bloques con `completed = true`. Una propuesta planificada no se presenta como entrenamiento realizado. Los gráficos existentes siguen basados en series completadas.

## Verificación y cambios futuros

- Testear ambas ramas con usuarios nuevos, el reingreso tras cerrar el cuestionario y un usuario previo sin onboarding.
- Confirmar la conversión kg/lb y la separación entre marcas declaradas e historial.
- Completar la primera serie como principiante, regenerar propuesta y revisar la carga.
- Generar un bloque de IA con dolor 1 y 5: verificar su referencia y el cambio de instrucciones en los logs/resultado; no sustituye indicaciones médicas.
- Completar dos workouts en una fecha y un bloque de movilidad; comprobar que la fecha aparece una sola vez y cada sesión conserva su detalle.
- Si un query devuelve PGRST205, aplicar migración y recargar esquema; si la función devuelve 400, actualizar el `index.ts` desplegado (ahora exige soreness). Diagnóstico de OpenAI: `doc/RESOLVER_404_BLOQUES_IA.md`.

Verificación local: las pruebas completas de Flutter pasaron antes de añadir el caso de progresión; el test dirigido de cargas pasó con el nuevo caso (5 pruebas), y las pruebas Node de contrato de movilidad (6) pasaron. El análisis Dart no encontró errores de compilación en las rutas tocadas. La migración y el despliegue no se realizaron contra Supabase remoto. No se hicieron commit ni push.
