# Auxiliares con IA por movimiento: implementación y activación

## Qué significa el aviso de la captura

No haber creado bloques todavía **no es un error**. Una tabla vacía devuelve una lista vacía. El aviso de disponibilidad proviene de la función no desplegada (404), de configuración faltante o de una tabla no disponible. El esquema compartido ya incluye `mobility_blocks`: no se debe recrear toda la base de datos ni ejecutar el volcado contextual.

La causa exacta de una petición requiere su status/details de consola o request_id en logs. Este entorno no tiene CLI instalada ni acceso de gestión confirmado al proyecto; no se aplicaron cambios remotos.

## Nuevo comportamiento

El menú + conserva calentamiento, principal y estiramiento y agrega **Auxiliares con IA · 5–6 ejercicios**. Después de elegir squat, bench o deadlift se selecciona equipo disponible. La petición utiliza OpenAI real mediante `generate-mobility-block`.

- Squat: apoyo de cuádriceps, glúteos, tronco y cadena posterior.
- Bench: pecho, tríceps y estabilidad escapular.
- Deadlift: espalda, dorsal, glúteos, isquiotibiales y tronco.

La IA propone nombres, músculos, series, intervalos de repeticiones, descanso y una indicación breve. No se prescriben kg para auxiliares a partir del récord de otro ejercicio. Tampoco se infieren lesiones ni debilidades específicas del atleta sin datos.

La ficha es una tabla Flutter (no un PNG ni una llamada a generación de imágenes): cabecera del movimiento, filas numeradas y explicaciones desplegables. En móvil se desplaza horizontalmente para no truncar los datos. Los registros previos siguen siendo legibles aunque no tengan nuevos campos.

## Pasos exactos en Supabase

### 1. Ampliar la tabla existente

Como `mobility_blocks` ya existe en el esquema compartido, ejecutar en SQL Editor solamente:

`supabase/migrations/20261125_accessory_blocks.sql`

Agrega `accessory` al CHECK de `kind` y una columna opcional `lift`. No elimina bloques ni cambia RLS. La restricción original compartida se llama `mobility_blocks_kind_check`, igual que la migración.

Si falta la tabla en otro entorno, ejecutar primero `20261124_mobility_blocks.sql` y después la migración nueva.

Comprobación:

```sql
select column_name, data_type from information_schema.columns
where table_schema = 'public' and table_name = 'mobility_blocks';
select conname, pg_get_constraintdef(oid) from pg_constraint
where conrelid = 'public.mobility_blocks'::regclass;
select policyname, cmd from pg_policies
where schemaname = 'public' and tablename = 'mobility_blocks';
```

Debe aparecer `lift`, kind con `accessory` y la política del propietario. No insertar filas de prueba con UUID inventados: athlete_id debe corresponder a un perfil real.

### 2. Reutilizar la clave de OpenAI

Si `OPENAI_API_KEY` ya funciona en analyze-set del **mismo proyecto**, no crear otra clave ni cambiar la existente. Los secretos de funciones se comparten a nivel de proyecto. Confirmar únicamente que el nombre sea exactamente OPENAI_API_KEY.

### 3. Desplegar la nueva versión de la función

En Dashboard > Edge Functions crear o abrir **generate-mobility-block**. No pegar su código en analyze-set ni en generate-workout.

Esta versión usa **un único archivo autónomo**: copiar completo `supabase/functions/generate-mobility-block/index.ts` y reemplazar index.ts en el Dashboard. Incluye esquema, prompt y validación; ya no se necesita crear contract.ts. `contract.test.ts` es una prueba local, no un archivo para el Dashboard.

Pulsar Deploy y verificar que la función aparezca activa en la lista del proyecto, no solo guardada como borrador. Si se usa una CLI instalada, autenticada y vinculada:

```sh
supabase functions deploy generate-mobility-block
```

Para 401 antes de cualquier log del handler, comprobar la sesión y la configuración JWT de la pasarela. La función siempre verifica internamente el access token del atleta con auth.getUser(); no reemplazarlo por la clave publishable.

### 4. Reiniciar Flutter y probar

Hacer hot restart. Entrenar > + > Auxiliares con IA > BENCH > seleccionar equipo > Generar auxiliares.

Verificar cinco o seis filas, intervalos (por ejemplo 8–12), descansos y músculos. Confirmar para guardar. Salir, recargar y comprobar persistencia y marcado de completado. Repetir squat/deadlift y comprobar cambio de enfoque. Cancelar no escribe filas.

## Contrato actualizado

Entrada:

```json
{"kind":"accessory","lift":"bench","equipment":["bodyweight","dumbbells","bench"]}
```

También admite kind `warmup` y `stretching`. El equipo es opcional para clientes anteriores (solo bodyweight por defecto).

Respuesta con `title`, `kind`, `lift`, `request_id` e `items`. Cada item incluye `name`, `muscles`, `equipment`, `sets`, `reps`, `reps_max`, `duration_seconds`, `rest_seconds`, `instructions`. El cliente usa JSON, no URLs de imágenes.

Persistencia: kind/title/items/lift en mobility_blocks. Los items guardan los nuevos campos en JSON; no requieren nuevas columnas de series/descanso. Los bloques auxiliares no alteran las marcas de los tres básicos.

## Diagnóstico de despliegue

| Resultado | Revisión |
| --- | --- |
| 404 NOT_FOUND | Nombre y despliegue en el proyecto correcto. |
| 503 CONFIGURATION_ERROR | SUPABASE_URL, clave pública y OPENAI_API_KEY en entorno. |
| 400 al pedir accessory | Función vieja desplegada o equipo inválido. Reemplazar index.ts completo. |
| CHECK violation al guardar | Falta ejecutar 20261125_accessory_blocks.sql. |
| Columna lift ausente en REST | Migración nueva y reload schema. |
| 502 PROVIDER_ERROR | Logs de OpenAI: clave, facturación, modelo. |
| 502 INVALID_PROVIDER_RESPONSE | Respuesta fuera de contrato; logs del request_id. |
| No hay filas | Solo se guarda al confirmar; revisar día, athlete_id y RLS. |

## Archivos cambiados

- `train_hub_screen.dart`: nueva opción, selector de equipo y visor amplio de ficha.
- `training_agenda_service.dart`: envío del equipo y guardado de lift.
- `training_block_table.dart`: tabla adaptable y explicaciones.
- `generate-mobility-block/index.ts`: llamada OpenAI con el contrato nuevo.
- Esquema, prompt y validador integrados en el único index.ts desplegable.
- `20261125_accessory_blocks.sql`: compatibilidad de persistencia.
- Pruebas: `test/training_block_table_test.dart` y `contract.test.ts`.

## Verificación local

```sh
flutter test --no-pub
node --experimental-strip-types --test supabase/functions/generate-mobility-block/contract.test.ts
```

Las pruebas del contrato validan límites, equipo, duplicados y dosis; no llaman OpenAI. La prueba de widget verifica ficha en pantalla estrecha y compatibilidad con bloques viejos. El despliegue y generación reales requieren completar los pasos del Dashboard.

Resultados de esta sesión: 79 pruebas Flutter correctas y 3 pruebas del contrato TypeScript correctas ejecutadas con Node 24. No se ejecutó el handler Deno ni una generación real con OpenAI. No se hicieron commits ni pushes.

## Simplificación posterior por limitaciones del editor

Se integró contract.ts en index.ts y se actualizó la prueba para verificar el contrato del propio archivo desplegable. Flutter registra version y request_id después de una respuesta; la versión identificable es `2026-11-25-single-file-v1`. Guía breve para el 404: [RESOLVER_404_BLOQUES_IA.md](RESOLVER_404_BLOQUES_IA.md).
