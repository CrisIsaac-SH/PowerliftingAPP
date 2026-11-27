# Avatares de atletas y ranking real

## Flujo implementado

- El encabezado del menú de atleta en `AppShell` (y el drawer independiente de HomeScreen) muestra foto o icono. Al tocarla usa la galería, limita la resolución a 512 px, comprueba JPG/PNG y un tamaño máximo de 2 MB; sube el archivo a `athlete-avatars/<uid>/avatar.jpg|png` y guarda la ruta en `profiles.avatar_path`. Al actualizar se refresca la imagen en pantalla. No se modifica el flujo de grabar ni de generar rutinas.
- `LeaderboardScreen` deja de mostrar atletas ficticios y llama a `rpc('athlete_leaderboard')`. Presenta nombre, foto, squat/bench/deadlift, total y puesto. Los números se guardan en kg y se muestran usando la preferencia global kg/lb.
- El RPC calcula el mayor 1RM estimado por movimiento a partir de `sets.status = completed`, peso positivo y 1–10 repeticiones, enlazadas a `workouts` y `exercises`. Aplica la misma fórmula Epley de la app (1 rep: peso; más de una: `peso × (1 + reps / 30)`). **No lee `athlete_assessments` ni `profiles.max_sq/max_bp/max_dl`**, por tanto las marcas declaradas no cuentan. Atletas sin serie válida no aparecen; si falta un movimiento se muestra `—` y su suma usa cero. Solo se publican nombre, foto y marcas calculadas; no correo ni respuestas personales.

## Activar en Supabase

1. En el SQL Editor del proyecto que figura en `lib/main.dart`, ejecutar **solo** `supabase/migrations/20261126_avatar_leaderboard.sql`. No pegar el esquema contextual completo. La migración añade columna de ruta, crea bucket público de fotos, políticas Storage por usuario y el RPC de lectura `authenticated`.
2. Comprobar en Storage que existe el bucket `athlete-avatars` (lectura pública de imágenes; solo el dueño puede subir, reemplazar o eliminar en su carpeta). Una foto de perfil visible en un ranking público de usuarios autenticados es, por diseño, accesible por URL pública.
3. En SQL Editor: `select proname from pg_proc where proname = 'athlete_leaderboard';` y `select id, public from storage.buckets where id = 'athlete-avatars';`. Para probar la lectura real del RPC usar la app autenticada, no SQL Editor con privilegios de administrador.
4. Reiniciar Flutter; entrar como atleta, abrir menú, tocar foto, elegir imagen. Abrir Ranking Global y deslizar hacia abajo para refrescar. Confirmar que otra cuenta no pueda sobrescribir el objeto en la carpeta del atleta.

## Diagnóstico

- `PGRST202` al abrir ranking: RPC no aplicada o caché REST antigua; ejecutar la migración y `notify pgrst, 'reload schema';`.
- Error al subir: revisar bucket, tamaño/formato, sesión y las políticas `athlete_avatars_*` en Storage. El archivo se sube antes de guardar la ruta; si falla el UPDATE de `profiles`, revisar RLS del perfil del dueño.
- Foto vieja: se usa un parámetro de versión al cambiarla en el menú; refrescar/reabrir ranking para actualizar el caché en otros dispositivos.
- Ranking vacío con historial: comprobar que las series tengan estado `completed`, ejercicio reconocido por nombre, peso positivo y entre 1 y 10 repeticiones. Los pesos de un workout planificado no cuentan.
- Diferencia con resultados previos de Home: Home ahora omite series planificadas; el ranking no utiliza las marcas declaradas de onboarding.

## Archivos

- `lib/services/athlete_avatar_service.dart`: selección, formato y carga a Storage.
- `lib/widgets/athlete_avatar.dart`: avatar con icono de respaldo.
- `lib/screens/app_shell.dart`, `lib/screens/home_screen.dart`: encabezados de atleta.
- `lib/screens/leaderboard_screen.dart`: ranking real.
- `supabase/migrations/20261126_avatar_leaderboard.sql`: permisos y agregación de marcas.

Sin cambios en `generate-mobility-block`, `generate-workout`, `analyze-set` ni el cuestionario. No se aplicó la migración remota en esta sesión y no se hizo commit ni push.

Verificación local: `flutter test --no-pub` pasó con 81 pruebas; el análisis de los archivos modificados no encontró errores, solo dos avisos de `withOpacity` ya existentes. La prueba de Storage/RLS y los resultados del RPC deben comprobarse después de ejecutar la migración en Supabase.
