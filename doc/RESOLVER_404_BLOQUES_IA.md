# Resolver 404 de generate-mobility-block: guía corta

## Diagnóstico confirmado

`404 {code: NOT_FOUND, message: Requested function was not found}` proviene de la pasarela de Supabase al no encontrar la función solicitada. No se resuelve creando una fila, cambiando el prompt ni modificando analyze-set. El handler de generate-mobility-block no devuelve ese error.

Los mensajes de cierre de threads, decodificador de video e Impeller son independientes de este 404. El aviso OnBackInvokedCallback tampoco indica que OpenAI haya fallado.

## Responsabilidad de cada función

| Función | Cuándo se usa | Entrada |
| --- | --- | --- |
| analyze-set | Después de guardar una serie grabada, para feedback de técnica | set_id |
| generate-mobility-block | Menú +: calentamiento, auxiliares o estiramiento | kind, lift, equipment |
| generate-workout | Generador anterior de sesiones principales por reglas; no se invoca desde el nuevo menú de auxiliares | date |

## Ruta real

`TrainHubScreen._add()` → `TrainingAgendaService.generateMobility()` → `functions.invoke('generate-mobility-block')` → Supabase Auth → OpenAI → JSON de ejercicios → tabla Flutter → confirmar → INSERT en mobility_blocks.

No se guarda un bloque antes de generar. No necesitas un bloque del coach para pedir auxiliares. El bloque nuevo se guarda solo al confirmar.

## 1. Comprobar el proyecto correcto

En este proyecto Flutter, main.dart apunta a:

La URL configurada localmente mediante `SUPABASE_URL` (ver `doc/CONFIGURACION_LOCAL_Y_GIT.md`).

La función debe estar desplegada en el proyecto cuya referencia corresponde a `SUPABASE_URL`. Comparar con Project URL en el Dashboard. Una función con el mismo nombre en otro proyecto seguirá dando 404 aquí.

## 2. Desplegar un solo archivo

1. Dashboard > Edge Functions > crear/abrir `generate-mobility-block`.
2. El nombre/slug debe ser exactamente ese, con guiones. No generate_mobility_block ni un nombre temporal.
3. Abrir localmente `supabase/functions/generate-mobility-block/index.ts`.
4. Copiar TODO su contenido, reemplazar TODO el index.ts del Dashboard.
5. Esta versión ya integra el contrato y no importa contract.ts. No crear archivos adicionales.
6. Pulsar Deploy. Comprobar mensaje de despliegue correcto y función activa en la lista.
7. Comprobar el endpoint que muestra Supabase:

`<SUPABASE_URL>/functions/v1/generate-mobility-block`

El código pegado anteriormente por el usuario es antiguo: solo acepta warmup/stretching y no devuelve los campos de los auxiliares. Si se conserva, después de resolver el 404 un pedido accessory fallaría con 400.

## 3. Secreto y tabla

- Mantener OPENAI_API_KEY existente si analyze-set ya lo utiliza en el mismo proyecto. No copiar claves a Flutter.
- mobility_blocks ya existe según el esquema compartido. Ejecutar solamente `supabase/migrations/20261125_accessory_blocks.sql` si aún no se aplicó, para habilitar accessory y lift.
- No recrear las tablas del proyecto ni pegar el volcado contextual.

## 4. Prueba desde la aplicación

Hacer hot restart. Iniciar sesión > Entrenar > + > Auxiliares con IA > BENCH > equipo > Generar.

Tras una respuesta exitosa la consola Flutter muestra request_id y version=`2026-11-25-single-file-v1`. En Supabase, Logs de la función muestra request_id y versión al ingresar la petición. Revisar vista Invocations si la pasarela rechaza antes del handler.

La herramienta Test del Dashboard requiere un access token de sesión del usuario, no la clave publishable como Bearer. Es más sencillo probar desde Flutter autenticado; no compartir tokens en el chat.

## Si persiste

- 404: comprobar endpoint, referencia de proyecto, slug y despliegue activo. No es todavía un error de OpenAI.
- 401: revisar token/pasarela/autenticación interna; no cambiar claves a ciegas.
- 400: revisar que se pegó el index.ts nuevo y el payload kind/lift/equipment.
- 503 CONFIGURATION_ERROR: revisar secretos y entorno.
- 502 PROVIDER_ERROR: revisar logs de OpenAI, crédito y permisos de la clave.
- 502 INVALID_PROVIDER_RESPONSE: respuesta de IA fuera del contrato.
- Error al guardar después de ver propuesta: revisar migración y RLS de mobility_blocks.

Si el Dashboard dice que está desplegada pero sigue 404, compartir únicamente el nombre de función, estado y URL del endpoint (sin claves ni tokens). Eso permite comparar exactamente con Flutter.

## Después del despliegue: 502 PROVIDER_ERROR

Si Flutter ya recibe `502` con `code: PROVIDER_ERROR` y `request_id`, el 404 está resuelto: la función recibió la petición, validó la sesión y OpenAI rechazó la solicitud. No lo causan `com.miui.cloudservice`, `com.xiaomi.finddevice`, el decodificador de video ni Impeller: son procesos y mensajes distintos del teléfono.

En Dashboard > Edge Functions > generate-mobility-block > Logs, busca un `request_id` de Flutter. Ejemplo: `7c6ceaf7-6c72-498f-b329-83f61629cbca`. En el despliegue actualizado a `2026-11-25-provider-diagnostics-v2` el evento `OPENAI_REJECTED` registra `provider_status`, `provider_code`, `provider_type`, `provider_message` y `provider_request_id`. Si los IDs antiguos no muestran el mensaje, reemplaza `index.ts` completo por la versión nueva, pulsa Deploy y haz **una sola** petición nueva. Copia el evento correspondiente (sin mostrar claves ni tokens).

Qué comprobar según el evento: `401 invalid_api_key` → secreto de OpenAI en este proyecto; `429 insufficient_quota` → saldo/facturación del proyecto OpenAI; `429 rate_limit_exceeded` → límite de solicitudes; `400 invalid_request_error` → leer `provider_message` para conocer el campo JSON rechazado; `403` → permisos/modelo del proyecto OpenAI. Compartir solo `provider_status`, `provider_code`, `provider_type` y `provider_message` permite señalar la corrección exacta.

El archivo de la función usa el formato `text.format` de Responses API para Structured Outputs y `gpt-4o-mini`, que está documentado como compatible. Sin el evento `provider_message` no se puede afirmar si el esquema, el modelo, la clave o la cuota causaron este 502. Un `502` de la función no indica que haya fallado el INSERT de `mobility_blocks`: la escritura sucede después de mostrar y confirmar la propuesta.

## Respuestas intermitentes: INVALID_PROVIDER_RESPONSE

Se observó una generación 200 seguida de varias 502 con `code: INVALID_PROVIDER_RESPONSE`. Esto **no es** `PROVIDER_ERROR` ni prueba que se haya agotado el crédito: OpenAI devolvió HTTP 200 y un JSON, pero nuestra validación adicional rechazó alguna dosis, equipo, cantidad o texto. El evento `shutdown` con `EarlyDrop` después de la petición no identifica el problema.

La versión `2026-11-26-validation-diagnostics-v3` completa únicamente `reps_max` nulo cuando hay repeticiones y marca `bodyweight` cuando equipment es una lista vacía. Sigue rechazando dosis inválidas y equipos no disponibles. En Dashboard, reemplazar index.ts completo por la versión local y hacer Deploy; el archivo de pruebas no se despliega. Hacer una sola generación; si falla, buscar en Logs el `request_id` de Flutter y el evento `INVALID_BLOCK`. Su campo `reason` identifica la regla exacta (`items[2].rest_seconds`, `items: cantidad`, etc.) sin registrar los ejercicios completos. Compartir `reason` y `kind` permite ajustar la regla con evidencia. No cambiar la clave API, la migración ni reintentar reiteradamente para este código.

## Estado de esta corrección

Archivos locales preparados. No se desplegó ni ejecutó SQL en Supabase remoto desde esta sesión. No se modificó analyze-set ni generate-workout y no se hizo commit ni push.

Verificación local: 4 pruebas del contrato correctas, análisis del servicio Dart sin incidencias y git diff --check sin errores de espacios. No se probó generación real con OpenAI ni el handler bajo Deno; eso queda pendiente del despliegue.
