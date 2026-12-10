# Foro conversacional y tutorial persistente del atleta

## Alcance

Esta entrega completa dos flujos de la aplicación:

1. Las publicaciones de Comunidad ahora pueden abrirse como hilos con
   comentarios y respuestas.
2. Los atletas disponen de un tutorial completo, automático, persistente y
   repetible desde Configuración.

La identidad del tutorial conserva la paleta principal de la app:

- fondo general `#181818` y `#333333`;
- superficies `#252525`;
- encabezados oscuros `#180A0A`;
- acciones, progreso e iconos con `Colors.redAccent`;
- texto blanco y blanco atenuado.

## Foro

### Funcionalidad

- Cada tarjeta de Comunidad abre una pantalla de conversación.
- Se muestra la publicación original, autor y fecha relativa.
- Los usuarios autenticados pueden responder al hilo.
- Es posible responder directamente a un comentario.
- Las respuestas directas se presentan indentadas bajo su comentario padre.
- El hilo permite recargar mediante gesto vertical.
- Los errores de configuración o red se muestran de forma controlada.
- La creación de publicaciones evita contenido vacío y dobles envíos.

### Archivos

- `lib/screens/community_forum_screen.dart`
- `lib/screens/forum_thread_screen.dart`
- `supabase/setup_forum_threads.sql`

### Activación en Supabase

Ejecutar una vez en el SQL Editor:

```text
supabase/setup_forum_threads.sql
```

El script crea `forum_comments`, índices, relaciones y políticas RLS. Está
preparado para la tabla existente `forum_posts`, cuyo identificador es UUID.

## Tutorial del atleta

### Orden del flujo

El tutorial respeta la evaluación obligatoria del atleta:

```text
Login
→ completar perfil, si corresponde
→ evaluación inicial del atleta, si corresponde
→ AppShell
→ tutorial automático, si la versión está pendiente
```

Los coaches nunca reciben este tutorial.

### Contenido

El recorrido tiene seis secciones:

1. Inicio, total SBD, historial y progreso.
2. Agenda y registro de entrenamientos.
3. Uso correcto de cámara y análisis técnico.
4. Publicaciones e hilos de Comunidad.
5. Historial, ranking, QR y competencias.
6. Configuración, unidades y acceso para repetir el tutorial.

El atleta puede avanzar, regresar u omitir. Omitir requiere confirmación y
marca la versión como completada para evitar que aparezca en cada inicio.

### Persistencia versionada

Se añadieron dos columnas conceptuales a `profiles`:

```sql
athlete_tutorial_version integer not null default 0
athlete_tutorial_completed_at timestamptz null
```

Flutter define la versión vigente en:

```dart
const currentAthleteTutorialVersion = 1;
```

El tutorial automático aparece únicamente cuando:

- el usuario no es coach;
- `onboarding_required` es falso;
- la versión guardada es menor que la versión vigente.

Este diseño permite publicar una guía actualizada cambiando la constante a 2.
Los atletas que completaron la versión 1 recibirán entonces la versión 2 una
sola vez.

Repetir el tutorial desde Configuración no restablece la versión a cero. Así el
usuario puede consultarlo cuando quiera sin provocar una apertura automática
en el próximo inicio de sesión.

### Comportamiento ante errores

- Si falla la consulta inicial, el tutorial no bloquea el uso de la app.
- Si todavía no se ejecutó el SQL, se registra el diagnóstico en modo debug.
- Si falla el guardado al terminar, el tutorial permanece abierto y muestra un
  aviso para reintentar.
- El estado sólo se guarda al finalizar o confirmar la omisión.

### Archivos

- `lib/screens/athlete_tutorial_screen.dart`
- `lib/services/athlete_tutorial_service.dart`
- `lib/screens/app_shell.dart`
- `lib/screens/settings_screen.dart`
- `test/athlete_tutorial_service_test.dart`
- `supabase/setup_athlete_tutorial.sql`

### Activación en Supabase

Ejecutar una vez en el SQL Editor:

```text
supabase/setup_athlete_tutorial.sql
```

Las políticas actuales de `profiles` deben permitir que cada usuario actualice
su propia fila, igual que ya ocurre con `onboarding_required`, `weight_unit` y
`avatar_path`.

Con el valor predeterminado `0`, los atletas existentes también verán la guía
una vez. Si se desea excluirlos, antes de distribuir la nueva versión se puede
marcar manualmente su versión como 1:

```sql
update public.profiles
set athlete_tutorial_version = 1,
    athlete_tutorial_completed_at = now()
where is_coach is not true;
```

No ejecutar ese `update` si se desea que todos los atletas actuales conozcan el
nuevo recorrido.

## Verificación esperada

1. Ejecutar ambos scripts SQL.
2. Iniciar sesión con un atleta que terminó su evaluación.
3. Confirmar que el tutorial aparece una sola vez.
4. Finalizarlo, cerrar sesión e ingresar nuevamente.
5. Confirmar que ya no aparece automáticamente.
6. Abrir Configurar y seleccionar `Ver tutorial de nuevo`.
7. Crear una publicación, abrirla y añadir respuestas.
8. Verificar con una segunda cuenta que puede participar en el mismo hilo.

## Seguridad

- Los comentarios requieren una sesión autenticada.
- RLS obliga a que `user_id` coincida con `auth.uid()` al insertar.
- Sólo el autor puede actualizar o borrar sus comentarios.
- Las respuestas deben pertenecer al mismo post que su comentario padre.
- El tutorial sólo actualiza la fila del perfil autenticado mediante las
  políticas existentes de `profiles`.
