# Activar calentamiento y estiramiento con IA

> La función ahora también permite auxiliares y se despliega copiando un único index.ts autónomo. Antes de desplegar, seguir la guía actualizada [BLOQUES_AUXILIARES_IA.md](BLOQUES_AUXILIARES_IA.md), incluida la migración adicional. No hace falta crear contract.ts.

## Estado

Los cambios de interfaz y archivos del backend están preparados localmente. No se ejecutaron SQL ni despliegues en la nube desde esta sesión: `supabase` no está instalado como comando en el entorno. La configuración del Dashboard debe completarse con una cuenta que tenga acceso al proyecto.

## 1. Confirmar proyecto

Abrir el proyecto de Supabase cuya Project URL coincide con `lib/main.dart`. Crear tabla y función en otro proyecto no arregla el error de la aplicación.

## 2. Crear tabla y permisos

En SQL Editor > New query pegar el archivo completo:

`supabase/migrations/20261124_mobility_blocks.sql`

Ejecutarlo una vez. Incluye tabla, índice, permisos authenticated, RLS del propietario y recarga de caché de PostgREST. Puede volver a ejecutarse: no elimina los bloques guardados.

Comprobar con:

```sql
select to_regclass('public.mobility_blocks') as tabla;
select policyname, cmd from pg_policies
where schemaname = 'public' and tablename = 'mobility_blocks';
```

Debe aparecer la tabla y la política `mobility_blocks_owner`. Si no existe `profiles`, revisar las migraciones previas del proyecto antes de ejecutar esta.

## 3. Configurar secreto

Edge Functions > Secrets: crear `OPENAI_API_KEY` con una clave válida de OpenAI. Si ya existe y funciona en analyze-set, no hace falta reemplazarla. La cuenta debe tener acceso a la API y crédito disponible. No guardar la clave en Dart ni compartirla en el chat.

`SUPABASE_URL` y una clave pública (`SUPABASE_ANON_KEY` o `SUPABASE_PUBLISHABLE_KEYS`) deben estar disponibles en el entorno de la función; normalmente los proporciona Supabase. No se necesita service_role.

## 4. Crear y desplegar función

Edge Functions > crear función con editor. Nombre exacto:

`generate-mobility-block`

Pegar **todo** el contenido local actualizado de:

`supabase/functions/generate-mobility-block/index.ts`

Guardar y desplegar. Usa `gpt-4o-mini`, Responses API y JSON Schema; valida autenticación, entrada y dosis. Una sola función sirve a calentamiento y estiramiento. No es necesario alterar generate-workout ni analyze-set.

Si se usa CLI autenticada en otro entorno y el proyecto está vinculado:

```sh
supabase functions deploy generate-mobility-block
```

## 5. Probar desde Flutter

Hacer hot restart para cargar los cambios de mensajes. Iniciar sesión > Entrenar > + > Calentamiento con IA > SQUAT.

1. Se recibe una propuesta de 3 a 6 ejercicios.
2. Cancelar no escribe datos.
3. Confirmar guarda en mobility_blocks bajo RLS del usuario.
4. La tarjeta debe aparecer al recargar.
5. Marcar completado y comprobar después de reiniciar.
6. Repetir para Estiramiento con IA.

No probar autenticación enviando una clave publishable como si fuera el JWT del atleta. El cliente Flutter envía el access token de sesión automáticamente.

## Diagnóstico

| Síntoma en consola/logs | Acción |
| --- | --- |
| PGRST205 o 42P01 | Verificar tabla, proyecto y recarga de caché SQL. |
| FunctionException 404 / NOT_FOUND | Verificar nombre y despliegue de la función en el mismo proyecto. |
| 401 antes de cualquier log de la función | Revisar token de usuario y configuración de verificación JWT de la pasarela. No sustituirlo por la clave pública. |
| 401 con request_id | La función no pudo validar la sesión con auth.getUser; iniciar sesión nuevamente. |
| 503 / CONFIGURATION_ERROR | Revisar secretos y entorno. |
| 502 / PROVIDER_ERROR | Revisar logs de OpenAI: crédito, clave y acceso al modelo. |
| 502 / INCOMPLETE_RESPONSE o INVALID_PROVIDER_RESPONSE | Respuesta de OpenAI incompleta o fuera del contrato; revisar logs y volver a intentar. |
| 504 / GENERATION_TIMEOUT | Se agotaron 45 segundos de espera; reintentar. |
| 42501 al guardar | Revisar sesión, RLS y que athlete_id sea auth.uid(). |

Los detalles técnicos y request_id quedan en la consola de Flutter y logs de la Edge Function, no en el texto visible del atleta. La app no elimina la causa del backend al cambiar el mensaje: se deben completar tabla, secreto y despliegue.

## Cambios para el usuario

- Aviso informativo con icono en lugar de excepción SQL amarilla.
- Botón Reintentar para recargar agenda.
- Mensajes específicos para red, sesión, espera y disponibilidad.
- Se distingue fallo al generar, guardar o marcar completado; las otras funciones de entrenamiento permanecen disponibles.

## Archivos para mantenimiento

- `lib/utils/training_error_message.dart`: traducción de errores.
- `lib/screens/train_hub_screen.dart`: tarjeta informativa y mensajes de operaciones.
- `lib/services/training_agenda_service.dart`: invocación y diagnóstico de respuesta.
- `test/training_error_message_test.dart`: evita exponer detalles y comprueba instrucciones por tipo de fallo.
- `doc/CAMBIOS_FLUJO_ENTRENAMIENTO.md`: registro del flujo completo.

## Validación local de esta actualización

- Análisis dirigido de pantalla, servicio, traductor y pruebas: sin incidencias.
- Pruebas dirigidas `training_error_message_test.dart` y `main_lift_prescription_test.dart`: 6 correctas.
- `git diff --check`: sin errores de espacios.
- Backend remoto y llamada real a OpenAI pendientes de los pasos del Dashboard. La función TypeScript no se ejecutó en este entorno.
