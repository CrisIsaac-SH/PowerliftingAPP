# Registro local: agenda del entrenamiento

## Alcance y estado

Implementación local del flujo `HomeScreen → Entrenar → TrainHubScreen`. No se aplicaron migraciones a la nube ni se desplegaron funciones desde esta sesión. La carpeta de documentación existente es `doc/`.

## Antes y después

Antes se ofrecían tres accesos: manual, IA y coach. Ahora se muestran directamente las sesiones del día, con prioridad visual de las del coach y sus series. No se alteran las asignaciones del coach ni sus plantillas.

La agenda tiene dos acciones persistentes: **Grabar levantamiento** a la izquierda y **+** a la derecha. El menú + ofrece calentamiento con IA, ejercicio principal y estiramiento con IA. Cada opción pide el movimiento de referencia. Las propuestas solo se guardan después de confirmar.

## Archivos y responsabilidades

| Ruta | Cambio / responsabilidad |
| --- | --- |
| `lib/screens/home_screen.dart` | Se conserva el botón Entrenar y su navegación existente. Al volver recarga el resumen. |
| `lib/screens/train_hub_screen.dart` | Sustituye las tres tarjetas por agenda, estado vacío, errores visibles, pull-to-refresh y acciones fijas. |
| `lib/screens/app_shell.dart` | Notifica cuando se activa la pestaña Entrenar para recargar la agenda conservada por IndexedStack. |
| `lib/services/training_agenda_service.dart` | Historial paginado, propuestas principales, escritura de series y bloques de movilidad. |
| `lib/utils/main_lift_prescription.dart` | Cálculo puro de la propuesta principal. |
| `lib/screens/workout_composer_screen.dart` | Se reutiliza para ejecutar series ya programadas y registrar resultados. |
| `supabase/migrations/20261124_mobility_blocks.sql` | Tabla separada para movilidad, índice y RLS por propietario. |
| `supabase/functions/generate-mobility-block/index.ts` | Autentica, llama OpenAI, valida JSON y devuelve una propuesta sin escribir datos. |
| `test/main_lift_prescription_test.dart` | Casos de historial completado, ausencia de datos y redondeo. |

## Orden de ejecución

1. Home navega a TrainHub. También se accede desde la pestaña Entrenar de AppShell.
2. `findWorkoutsOn` obtiene sesiones de hoy; `setsOf` obtiene su prescripción y estado.
3. Se consultan por separado los bloques `mobility_blocks` de hoy. Si falta la migración, se informa y siguen funcionando las sesiones principales.
4. Al abrir una sesión se reutiliza el compositor. Al regresar se recarga la agenda.
5. Grabar solicita squat/bench/deadlift y abre `RecordSetScreen`; no crea series planificadas artificiales.
6. + solicita tipo y movimiento. Para principal lee todas las páginas de series completadas del usuario hasta la fecha, filtra el movimiento y calcula la propuesta.
7. Para movilidad invoca `generate-mobility-block` con `{kind, lift}`. Muestra el resultado antes de insertar un bloque.
8. El usuario puede consultar el bloque guardado y marcarlo completado; el estado persiste al reiniciar.

## Regla de carga principal

Se reutiliza `PowerliftingUtils.calcular1RM`: single = peso; de 2 a 10 repeticiones = `peso × (1 + reps/30)`. Esta es la variante Epley existente en Flutter. **La afirmación anterior de que debía sustituirse por `(reps - 1)/30` como corrección de Epley era incorrecta.** No se modifica aquí el generador legacy `generate-workout`, que debe revisarse por separado.

Se elige el máximo estimado entre series completadas. Se propone **3 × 5 al 75%**, redondeando hacia abajo a múltiplos de 2.5 kg. Es una referencia inicial de trabajo, no una planificación periodizada ni una adaptación a fatiga; el RPE 7 es orientativo. Se muestran el 1RM y el criterio antes de confirmar. Sin datos válidos se pide registrar una serie, sin recurrir silenciosamente a 20/40 kg.

Peso guardado siempre en kg; la UI usa `WeightUnitController`. Las prescripciones `planned` no influyen en la sugerencia. Esta regla usa el mejor histórico y no distingue récord antiguo de rendimiento reciente; modificarla en el calculador y sus pruebas si se añade una ventana temporal.

## Persistencia y decisiones

- Los principales reutilizan `workouts` y `sets`, sin tablas nuevas. Cada elección crea una sesión independiente de tres series. Las series se insertan juntas; si fallan se intenta retirar la cabecera vacía.
- Calentamientos y estiramientos se guardan por fecha en `mobility_blocks`, con `items` JSON y `completed`. No entran en las marcas, tonelaje ni el contador de sesiones del resumen de Home.
- No se introdujo `workout_items`: separar movilidad conserva el contrato actual del compositor y evita tratar un estiramiento como squat o una serie con peso.
- El bloque IA es general para el movimiento, sin carga externa; no consulta check-in ni promete personalización por recuperación. Las cargas principales no son decididas por OpenAI.
- `analyze-set` sigue siendo feedback posterior al registro y es independiente de esta funcionalidad. Los archivos existentes de esa función no se modifican.

## Pasos en Supabase

1. En SQL Editor ejecutar `supabase/migrations/20261124_mobility_blocks.sql`. Requiere `profiles` y autenticación existentes. No deshabilitar RLS.
2. En Edge Functions > Secrets configurar `OPENAI_API_KEY`. No poner la clave en Dart ni en el repositorio.
3. Desplegar la nueva función mediante CLI autenticada y proyecto vinculado:

   ```sh
   supabase functions deploy generate-mobility-block
   ```

   Alternativamente crear `generate-mobility-block` en el Dashboard y pegar su `index.ts` completo.
4. Mantener autenticación de usuario: Flutter envía su sesión; la función valida `auth.getUser()`. Las claves publishable no son JWT de usuario. Si la pasarela devuelve 401 antes de ejecutar la función, revisar la configuración de verificación JWT de la pasarela y el token enviado, sin quitar la validación interna.
5. No es necesario modificar ni desplegar `generate-workout` o `analyze-set` para este nuevo menú.

## Contrato IA

Entrada: `{"kind":"warmup","lift":"squat"}` o `kind: "stretching"`; lift permite squat, bench, deadlift.

Salida: `title`, `items`, `request_id`. Cada item: `name`, `sets`, `reps`, `duration_seconds`, `instructions`. Se exige exactamente una dosis por repeticiones o por tiempo. OpenAI usa Responses API con JSON Schema estricto; la función vuelve a validar dosis y longitud antes de devolverlo.

Errores incluyen `error` y `request_id`. HTTP 401: sesión; 400: entrada; 502: rechazo OpenAI; 500: configuración, timeout o resultado inválido. Consultar logs con `request_id`.

## Dónde investigar errores

| Síntoma | Punto de revisión |
| --- | --- |
| No aparece rutina coach | Fecha/user_id de workouts, materialización del programa, RLS de workouts/sets. |
| Se ven sesiones pero no movilidad | Migración y RLS de mobility_blocks; mensaje visible al final de agenda. |
| Peso sugerido inesperado | Historial completed, unidad kg, nombre en exercises, rango 1–10 reps y calculador. |
| No hay sugerencia pese a ver una marca en Home | Home puede incluir planned en sus consultas actuales; la agenda solo acepta completed. Revisar estado real. |
| OpenAI falla | Despliegue, OPENAI_API_KEY, crédito/modelo, logs y request_id. No se muestran propuestas ficticias de respaldo. |
| Se pierde el bloque | Confirmación del preview, INSERT bajo RLS y fecha de consulta. |
| Datos desactualizados | Pull-to-refresh; al volver del compositor y al activar la pestaña Entrenar se recarga. |

## Pruebas locales

```sh
flutter test
flutter analyze
deno check supabase/functions/generate-mobility-block/index.ts
```

Manual: entrar desde Home y desde la pestaña; revisar coach y estado vacío; probar los tres movimientos con/sin historial; cancelar propuestas sin guardar; confirmar y reiniciar; cambiar kg/lb; grabar y regresar; generar movilidad con sesión válida, marcar completado y recargar; verificar que otro usuario no pueda leer ni actualizar los bloques.

### Resultado de validación de esta implementación

- `flutter test --no-pub`: 74 pruebas correctas, incluidas tres nuevas del calculador de cargas.
- Análisis Flutter: sin errores de compilación; advertencias preexistentes del proyecto. Los archivos nuevos se revisan además con análisis dirigido.
- `git diff --check`: sin errores de espacios.
- Deno no está instalado en este entorno; queda pendiente `deno check` y la prueba real contra OpenAI/Supabase.
- No se ejecutó la aplicación en un teléfono en esta sesión; la lista manual anterior es la comprobación de integración pendiente.

## Mejoras futuras

Agrupar los tres tipos en una única sesión ordenable, edición de prescripción, check-in adaptativo, histórico reciente, progreso por item y coach autorizado sobre movilidad. Para persistencia compartida agregar políticas explícitas según coach_athletes y probarlas antes de desplegar.

## Actualización: mensajes y activación de movilidad

Se reemplazaron las excepciones técnicas visibles por mensajes amigables clasificados en `training_error_message.dart`. TrainHub muestra una tarjeta informativa con Reintentar y registra los detalles en debugPrint. Las fallas al guardar se distinguen de las fallas al generar. El servicio conserva status/details (incluido request_id) para diagnóstico.

La Edge Function devuelve códigos estructurados para configuración, proveedor, respuesta inválida y timeout; el detalle interno se registra solo en logs. La migración recarga la caché REST. No se desplegó remotamente en esta sesión.

Pasos completos del Dashboard y diagnóstico: [ACTIVAR_MOVILIDAD_SUPABASE.md](ACTIVAR_MOVILIDAD_SUPABASE.md).

## Actualización: auxiliares y ficha tabular

Se amplió el menú con auxiliares de 5–6 ejercicios según movimiento y equipo elegido. El backend mantiene el nombre generate-mobility-block y añade kind accessory. La versión actual está consolidada en un único index.ts autónomo para el editor del Dashboard. La ficha es renderizada por Flutter a partir de JSON. Los bloques anteriores siguen siendo consultables.

La tabla mobility_blocks existente debe ampliarse con `20261125_accessory_blocks.sql` antes de guardar auxiliares. Ver [BLOQUES_AUXILIARES_IA.md](BLOQUES_AUXILIARES_IA.md) para todos los pasos y diagnóstico. No se aplicaron cambios a Supabase remoto desde esta sesión.

## Onboarding y explicación de cargas

Nueva migración `20261126_athlete_onboarding.sql`: exime perfiles existentes y habilita evaluación únicamente para perfiles nuevos. El cuestionario divide usuarios con 1RM declarado y principiantes sin cargas supuestas. La sugerencia de básicos distingue serie ejecutada reciente, marca declarada y comienzo sin peso obligatorio. Se pregunta dolor 1–5 únicamente antes de generar movilidad/auxiliares con IA. Historial se agrupa por día con sesiones y bloques completados. Pasos y contratos: [ONBOARDING_CARGAS_HISTORIAL.md](ONBOARDING_CARGAS_HISTORIAL.md).

## Corrección de despliegue en Dashboard (404)

Se eliminó la dependencia de contract.ts del handler, integrando esquema, prompt y validador en index.ts. Las pruebas verifican directamente esa sección del archivo y que no haya imports locales. Se agrega version a la respuesta y al log inicial para reconocer despliegues antiguos. Flutter registra version/request_id al recibir la propuesta. La guía [RESOLVER_404_BLOQUES_IA.md](RESOLVER_404_BLOQUES_IA.md) explica endpoint, proyecto y flujo de llamada.
