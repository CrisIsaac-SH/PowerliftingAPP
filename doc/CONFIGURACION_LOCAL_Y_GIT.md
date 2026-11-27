# Preparación local para colaborar

## Configuración de Flutter

`lib/main.dart` lee `SUPABASE_URL` y `SUPABASE_PUBLISHABLE_KEY` mediante `--dart-define`; no hay claves incrustadas en el código actualizado. Copia `app.env.example.json` a `app.env.json` (ignorado por Git), solicita por un canal privado la Project URL y la clave **publishable** del proyecto e introduce ambos valores en el archivo local. No confundas la clave publishable con un token de usuario ni con la clave `service_role`.

```powershell
flutter pub get
flutter run --dart-define-from-file=app.env.json
```

En VS Code/Android Studio configura esos mismos dart-defines en el lanzamiento. Si se omiten, `main()` detiene el arranque e indica consultar esta guía. Para publicar un APK se debe pasar la misma configuración durante `flutter build apk --dart-define-from-file=app.env.json`. Los valores pasados a Flutter se distribuyen dentro de la app compilada: solo se permite una clave **publishable**. Nunca incluir `service_role`, `OPENAI_API_KEY` ni contraseñas.

S3 es opcional y usa las variables del ejemplo. Mantén `S3_ACCESS_KEY` y `S3_SECRET_KEY` locales; la subida de video queda inactiva sin configuración. Si el video es necesario para la compañera, compartir el acceso por un canal privado y evaluar sustituir credenciales de S3 en cliente por un flujo de subida firmado en backend. El archivo `s3.env.json` del equipo actual sigue ignorado y **no** se incluye en Git. No compartirlo en capturas ni mensajes.

## Backend y despliegue

Se comparten `supabase/migrations/*.sql` y `supabase/functions/*/index.ts` porque son el código que hace reproducible el flujo. Los secretos de Edge Functions (`OPENAI_API_KEY` y claves privadas) permanecen configurados solo en el Dashboard de Supabase. `supabase/.temp/` contiene estado de vinculación de la CLI y está ignorado. Las migraciones/funciones en Git no se aplican automáticamente por hacer pull: en un proyecto Supabase nuevo hay que aplicar el esquema base y las migraciones en orden y desplegar las funciones según `doc/GUIA_INTEGRAL_ARQUITECTURA_E_IA.md`.

`generate-coach-program` y `generate-mobility-block` están en un único `index.ts` cada una. `analyze-set` guarda feedback técnico; `generate-workout` es la rutina heredada. Los archivos `contract.test.ts` son tests de Node y no se pegan en el editor de Supabase.

## Git y coordinación

La documentación técnica para compartir está en `doc/` salvo `RESUMEN_TECNICO_IMPLEMENTACIONES.md`, que se mantiene local por solicitud previa. Tras integrar cambios, la compañera ejecuta `git pull --ff-only`, luego `flutter pub get` y arranca con su `app.env.json`. El `pubspec.lock` local de esta máquina se mantiene fuera del commit porque únicamente cambia versiones transitivas según el SDK; el lock remoto conserva sus versiones originales.

**Importante:** la URL y clave publishable estaban en versiones antiguas ya publicadas del historial. Retirarlas del nuevo código no reescribe ese historial. Si se sospecha que se publicó una clave secreta en otro momento, debe revocarse en el proveedor; no se arregla solo con `.gitignore`.
