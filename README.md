# PLIA — Powerlifting Intelligent Assistant

![Flutter](https://img.shields.io/badge/Flutter-02569B?style=for-the-badge&logo=flutter&logoColor=white)
![Supabase](https://img.shields.io/badge/Supabase-3ECF8E?style=for-the-badge&logo=supabase&logoColor=white)
![PostgreSQL](https://img.shields.io/badge/PostgreSQL-4169E1?style=for-the-badge&logo=postgresql&logoColor=white)
![OpenAI](https://img.shields.io/badge/OpenAI-412991?style=for-the-badge&logo=openai&logoColor=white)
![AWS](https://img.shields.io/badge/Amazon_S3-569A31?style=for-the-badge&logo=amazons3&logoColor=white)
![Android](https://img.shields.io/badge/Android-3DDC84?style=for-the-badge&logo=android&logoColor=white)

## Descripción del proyecto

**PLIA** es una aplicación móvil orientada al seguimiento del rendimiento deportivo y al análisis técnico de movimientos en la disciplina del powerlifting.

La aplicación integra tecnologías de visión por computadora, análisis biomecánico e inteligencia artificial para facilitar el entrenamiento, la evaluación técnica y el seguimiento del progreso de los atletas.

PLIA — Tecnología, inteligencia artificial y biomecánica aplicada al rendimiento deportivo.
## Objetivos

- Facilitar el registro y seguimiento de entrenamientos de fuerza.
- Evaluar la ejecución técnica de los movimientos fundamentales del powerlifting.
- Proporcionar retroalimentación personalizada mediante inteligencia artificial.
- Visualizar indicadores de rendimiento y progreso deportivo.
- Facilitar la comunicación y el seguimiento entre atletas y entrenadores.
- Aprovechar tecnologías de visión por computadora para realizar análisis biomecánicos desde dispositivos móviles.

## Funcionalidades principales

### Gestión de entrenamientos

- Registro de ejercicios, series, repeticiones y cargas.
- Seguimiento del historial de entrenamientos.
- Estimación de la repetición máxima (1RM).
- Visualización de indicadores de rendimiento.
- Seguimiento de la progresión de cargas.

### Análisis biomecánico

La aplicación utiliza Google ML Kit Pose Detection para identificar puntos anatómicos del cuerpo humano y analizar el movimiento durante la ejecución de los levantamientos.

Los movimientos principales evaluados son:

| Movimiento | Nombre en inglés |
|---|---|
| Sentadilla | Squat |
| Press de banca | Bench Press |
| Peso muerto | Deadlift |

El módulo de análisis contempla:

- Detección de puntos anatómicos.
- Cálculo de ángulos articulares.
- Evaluación del rango de movimiento.
- Identificación de fases del levantamiento.
- Conteo automático de repeticiones.
- Evaluación mediante reglas biomecánicas.
- Generación de resúmenes de ejecución.

El procesamiento de la pose y los cálculos biomecánicos se realizan directamente en el dispositivo móvil.

### Inteligencia artificial

PLIA4 integra servicios de OpenAI para complementar los resultados obtenidos durante el análisis técnico.

A partir de los datos procesados por la aplicación, se genera retroalimentación que permite al usuario interpretar los resultados de su entrenamiento e identificar oportunidades de mejora.

Los videos de los levantamientos no se envían directamente a OpenAI. La generación de retroalimentación utiliza información derivada del análisis realizado en el dispositivo.

### Gestión de atletas y entrenadores

La plataforma contempla dos perfiles principales de usuario:

**Atleta**

- Registro de entrenamientos.
- Consulta de indicadores deportivos.
- Análisis técnico de levantamientos.
- Seguimiento del progreso individual.

**Entrenador**

- Seguimiento de atletas.
- Consulta de información deportiva.
- Revisión del rendimiento y de la ejecución técnica.

### Comunidad deportiva

Espacio orientado a la interacción entre usuarios y al intercambio de experiencias relacionadas con el entrenamiento de fuerza.

### Noticias deportivas

Sección destinada a la consulta de contenido informativo relacionado con el deporte.

## Tecnologías utilizadas

| Tecnología | Propósito |
|---|---|
| Flutter | Desarrollo de la aplicación móvil |
| Dart | Lenguaje de programación |
| Google ML Kit | Detección de pose humana |
| Supabase Auth | Autenticación de usuarios |
| PostgreSQL | Base de datos relacional |
| Supabase Storage | Almacenamiento de archivos |
| Supabase Edge Functions | Procesamiento de servicios backend |
| OpenAI API | Generación de retroalimentación mediante IA |
| Amazon S3 | Almacenamiento de videos de entrenamiento |
| Android SDK | Ejecución e integración con funcionalidades nativas |
| Git y GitHub | Control de versiones |

## Arquitectura del sistema

PLIA4 implementa una arquitectura distribuida que integra procesamiento local, servicios backend y servicios externos.

### Capa de presentación

Desarrollada en Flutter, proporciona las interfaces de usuario y permite el acceso a las funcionalidades correspondientes a cada perfil.

### Capa de procesamiento local

Responsable de la captura de video, detección de pose, cálculo de ángulos articulares, conteo de repeticiones y evaluación biomecánica.

Entre sus componentes se encuentran:

- `PoseMathUtils`
- `LiftRules`
- `RepCounter`
- `SetSummary`

### Capa de servicios backend

Implementada mediante Supabase, proporciona servicios de autenticación, persistencia de datos, almacenamiento y ejecución de funciones del lado del servidor.

### Servicios externos

- **OpenAI:** generación de retroalimentación basada en los resultados del análisis.
- **Amazon S3:** almacenamiento de videos correspondientes a las series de entrenamiento.

### Flujo de análisis del movimiento

1. El usuario registra un levantamiento mediante la cámara.
2. Google ML Kit identifica los puntos anatómicos.
3. La aplicación calcula los ángulos articulares.
4. Se aplican las reglas de evaluación biomecánica.
5. Se genera un resumen de la ejecución.
6. Los datos relevantes se utilizan para generar retroalimentación mediante inteligencia artificial.
7. El usuario consulta los resultados del análisis.

## Seguridad y privacidad

La aplicación incorpora mecanismos orientados a proteger la información de los usuarios:

- Autenticación mediante Supabase Auth.
- Gestión de sesiones mediante JSON Web Tokens (JWT).
- Control de acceso mediante Row Level Security (RLS).
- Procesamiento local de la detección de pose.
- Separación entre los datos biomecánicos y los archivos de video.
- Gestión de credenciales sensibles del lado del servidor.

## Instalación y configuración

### Requisitos previos

- Flutter SDK.
- Dart SDK.
- Android SDK.
- Android Studio o Visual Studio Code.
- Git.
- Proyecto configurado en Supabase.
- Acceso a los servicios externos requeridos.

### Clonar el repositorio

```bash
git clone https://github.com/CrisIsaac-SH/PowerliftingAPP.git
cd PowerliftingAPP
```

### Instalar dependencias

```bash
flutter pub get
```

### Configurar el entorno

Configurar las variables requeridas por la aplicación:

Las credenciales privadas de OpenAI, Amazon S3 y otros servicios deben configurarse en el entorno seguro del backend correspondiente.

No se deben incluir claves privadas ni credenciales sensibles en el repositorio.

### Verificar el entorno de desarrollo

```bash
flutter doctor
```

### Ejecutar la aplicación

```bash
flutter run
```

### Generar APK

```bash
flutter build apk --release
```

## Capturas de pantalla

*Pendiente de incorporar capturas de las principales interfaces de la aplicación.*

- Pantalla de inicio.
- Registro de entrenamientos.
- Análisis biomecánico.
- Retroalimentación mediante inteligencia artificial.
- Visualización del progreso deportivo.
- Perfil del entrenador.

## Alcance y limitaciones

La evaluación biomecánica se basa en la estimación de puntos anatómicos mediante visión por computadora y reglas de análisis del movimiento.

La precisión de los resultados puede verse afectada por factores como:

- Posición y orientación de la cámara.
- Condiciones de iluminación.
- Visibilidad de los puntos anatómicos.
- Oclusión de partes del cuerpo.
- Capacidad de procesamiento del dispositivo.

PLIA constituye una herramienta de apoyo al entrenamiento y no pretende sustituir la evaluación de un entrenador profesional ni un sistema especializado de captura de movimiento.

## Mejoras futuras

- Incorporación de nuevas disciplinas deportivas, como el boxeo.
- Ampliación de las reglas de evaluación biomecánica.
- Análisis del movimiento desde múltiples perspectivas.
- Integración con dispositivos deportivos y wearables.
- Optimización del procesamiento en tiempo real.
- Incorporación de nuevos indicadores de rendimiento.
- Ampliación de las funcionalidades para entrenadores.
- Validación de los resultados mediante pruebas con atletas y profesionales del deporte.

## Contexto académico

PLIA surge como un proyecto académico de ingeniería en sistemas, orientado a la aplicación de tecnologías emergentes en el ámbito deportivo.

El proyecto integra conocimientos de:

- Ingeniería de software.
- Desarrollo de aplicaciones móviles.
- Inteligencia artificial.
- Visión por computadora.
- Arquitectura de software.
- Bases de datos.
- Computación en la nube.
- Biomecánica deportiva.

## Equipo de desarrollo

| Integrante | Rol |
|---|---|
| Cristian Sactic | Desarrollo del proyecto |
| Celeste Batres | Desarrollo del proyecto |


**PLIA — Tecnología, inteligencia artificial y biomecánica aplicada al rendimiento deportivo.**
