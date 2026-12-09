# Boxeo — Beta (MVP experimental)

Este módulo analiza boxeo de sombra (jab, recto, gancho adelantado y gancho atrasado) con una sola cámara, usando Google ML Kit Pose Detection y reglas heurísticas. Todo el análisis ocurre en el dispositivo y los resultados no salen del teléfono: no usa Supabase, S3 ni OpenAI.

> Es una herramienta experimental de asistencia técnica. Los criterios y umbrales **no** son estándares biomecánicos validados y no sustituyen a un entrenador.

## Acceso

Menú lateral del atleta → **Boxeo — Beta**. El único archivo existente que se modificó es `lib/screens/app_shell.dart`, donde se agregó esa entrada al menú.

## Arquitectura

```
lib/boxing/
├── boxing_config.dart          PunchType, Stance, BoxingArm y BoxingThresholds (umbrales)
├── boxing_pose_utils.dart      Lateralidad, normalización, snapshot por frame y calidad de captura
├── punch_detector.dart         Máquina de estados temporal: calibración, detección y antirrebote
├── boxing_rules.dart           Criterios por golpe: Cumple / Observación / No evaluable
├── punch_evaluation.dart       Resultado de cada golpe y retroalimentación (máx. 2 mensajes)
├── boxing_session_summary.dart Totales, observaciones frecuentes y % de cumplimiento
└── screens/
    ├── boxing_setup_screen.dart    Golpe, guardia e instrucciones de cámara
    ├── boxing_session_screen.dart  Cámara, esqueleto, contadores, avisos y feedback
    ├── boxing_pose_painter.dart    Esqueleto con el brazo que golpea resaltado
    └── boxing_results_screen.dart  Resumen, detalle por golpe y video local
```

La lógica (`PunchDetector`, `BoxingRules`) no conoce la cámara: recibe una `Pose` y un tiempo en milisegundos, igual que `RepCounter` en powerlifting. Por eso se puede probar con secuencias sintéticas.

### Componentes reutilizados

- `PoseMathUtils.calcularAngulo` para el ángulo del codo, `PoseMathUtils.inclinacionTorso` para la inclinación y `PoseMathUtils.suavizarValor` para el suavizado EMA.
- `PoseSide` y `PoseIdentityTracker`, que sigue a la misma persona si entra alguien más al encuadre.
- `LiveCueSounds`: suena el acierto cuando el golpe cumple y la alerta cuando tiene observaciones.
- El flujo de cámara de `PoseDetectorView`: vista previa con `startImageStream` y, al grabar, `startVideoRecording(onAvailable:)`, que graba y analiza al mismo tiempo. También la conversión de `CameraImage` a `InputImage`, la rotación, el espejo de la cámara frontal y la corrección de la vista previa en Android. La lógica se copió, no se refactorizó, para no tocar powerlifting.
- `video_player` para reproducir el video en los resultados, y la identidad visual de la app (#333333, #180A0A y acentos rojos).

No se reutilizó `AngleSampleGate`: limita a 360°/s y un golpe es mucho más rápido.

## Algoritmos

### Normalización y lateralidad

- Las muñecas se expresan relativas al centro de hombros y se dividen por la **longitud del torso** (centro de hombros → centro de caderas). Así las medidas no dependen de la distancia a la cámara ni de la posición en el encuadre.
- **Lateralidad:** en guardia ortodoxa el brazo adelantado es el izquierdo; en zurda, el derecho. ML Kit etiqueta las articulaciones por lado anatómico. El espejo de la vista previa frontal es solo visual, porque los bytes que recibe ML Kit no van espejados, así que no se invierte nada. Si alguna vez se procesara una imagen ya espejada, existe `mirroredInput`.
- No se usa la coordenada `z` de ML Kit como medida física.

### Calibración

Al pulsar *Iniciar grabación*, el usuario sostiene la guardia unos 1,5 s. Si las muñecas se mueven más de `calibrationJitter`, la cuenta se reinicia. De ese tiempo se promedian las referencias individuales:

- posición de cada muñeca en guardia,
- ángulo de cada codo,
- orientación y ancho de hombros y de caderas,
- inclinación del torso,
- centro de cadera.

En pantalla hay un botón **Recalibrar**.

### Máquina de estados (`PunchDetector`)

La señal es el desplazamiento `d` de cada muñeca respecto a su guardia calibrada, medido en torsos, sobre coordenadas suavizadas con EMA.

| Fase | Transición |
|---|---|
| Calibrando | Guardia quieta durante `calibrationMs` → En guardia |
| En guardia (1) | `d > startDisplacement` durante `startFrames` frames seguidos y fuera del periodo refractario → Inicio |
| Inicio (2) | `d ≥ developmentDisplacement` → Desarrollo |
| Desarrollo (3) | Se registra el máximo. Cuando `d` cae un `peakDropRatio` desde un máximo ≥ `minPeakDisplacement` → Máxima extensión |
| Máxima extensión (4) | → Retorno |
| Retorno (5) | `d ≤ returnDisplacement` → **se cuenta el golpe** y vuelve a En guardia, con periodo refractario |

Casos especiales:

- **Histéresis:** el golpe abre con 0,20 torsos y cierra con 0,14, así que una oscilación en el umbral no cuenta.
- **Un solo golpe a la vez:** mientras hay un golpe abierto se ignora el otro brazo, y después de contar hay `refractoryMs` de pausa.
- **Sin retorno:** si no vuelve en `returnTimeoutMs`, o se queda en el pico más de `maxOutwardMs`, se cuenta **una sola vez** con la observación de retorno y pasa a *Recuperando* hasta volver a la guardia. Si no vuelve en `recoverTimeoutMs`, se recalibra.
- **Gesto corto:** si regresa sin llegar a `minPeakDisplacement`, se descarta.
- **Pérdida de landmarks:** si faltan más de `lostTrackingMs` con un golpe abierto, se cancela **sin contarlo**.
- **Deriva:** en guardia quieta, la referencia se adapta lentamente con `guardAdaptFactor`.

### Criterios (`BoxingRules`)

| Golpe | Criterios |
|---|---|
| Jab | Brazo utilizado, extensión del codo, trayectoria recta, mano contraria en guardia, retorno |
| Recto | Brazo utilizado, extensión del codo, rotación (hombros o caderas), estabilidad del torso, mano contraria, retorno |
| Ganchos | Brazo utilizado, flexión del codo en el pico, trayectoria curva, rotación, estabilidad, retorno |

Cómo se mide cada criterio:

- **Extensión:** el ángulo máximo del codo es ≥ `straightMinElbowAngle` y supera al de guardia en `straightMinElbowGain` o más.
- **Flexión (ganchos):** el ángulo del codo en el pico está entre `hookMinElbowAngle` y `hookMaxElbowAngle`.
- **Trayectoria:** desviación máxima de la muñeca respecto a la recta inicio→pico, dividida por la longitud del recorrido. Es recta si es ≤ `straightMaxDeviation` y curva si es ≥ `hookMinDeviation`.
- **Rotación:** cambio de orientación o de ancho aparente de la línea de hombros o de caderas. Es una aproximación en 2D.
- **Estabilidad:** el cambio de inclinación del torso es ≤ `maxTorsoLeanChangeDeg` y el desplazamiento del centro de cadera es ≤ `maxHipShift`.
- **Mano contraria:** se aleja de su guardia como máximo `guardHandMaxDisplacement` y baja como máximo `guardHandMaxDrop`.

Si faltan datos (articulación ausente o con confianza menor que `minLandmarkConfidence`, menos de `minSamplesForCriterion` muestras o un recorrido muy corto), el criterio queda **No evaluable**, nunca incorrecto.

Clasificación de cada golpe:

- **No evaluable:** el criterio principal (extensión o flexión) no se pudo medir, o se evaluó menos de la mitad de los criterios.
- **Con observaciones:** algún criterio evaluado tiene una observación.
- **Cumple:** todos los criterios evaluados se cumplen.

### Retroalimentación

Cada golpe muestra uno o dos mensajes, ordenados por prioridad: brazo, mano contraria, extensión o flexión, retorno, rotación, trayectoria y estabilidad. Los avisos de captura se muestran aparte de los técnicos: si algo no se pudo evaluar, se pide ajustar la posición respecto a la cámara. La calidad de captura (`CaptureQuality`) se muestra en vivo con su confianza y avisos como *"Aléjate un poco: no se ve el cuerpo completo"*.

### Resumen

El porcentaje de cumplimiento es `criterios cumplidos / criterios evaluados`, sin contar los No evaluables. En pantalla se presenta como indicador experimental.

## Umbrales configurables

Todos están en `lib/boxing/boxing_config.dart`, en `BoxingThresholds`. Es una clase `const` con valores por defecto documentados, así que se puede crear otra instancia (por ejemplo, en pruebas) sin tocar la lógica. Todos son **valores experimentales**.

## Cómo probar

```powershell
flutter test test/boxing
```

```powershell
flutter analyze
```

En el teléfono (Android):

1. Ejecuta `flutter run` con el teléfono conectado.
2. Abre el menú lateral → **Boxeo — Beta**.
3. Elige el golpe y la guardia, y pulsa **Abrir cámara**. Por defecto se usa la cámara frontal, con un botón para cambiarla.
4. Apoya el teléfono a la altura del pecho, a ~45°, con el cuerpo completo en cuadro.
5. Pulsa **Iniciar grabación**, sostén la guardia hasta que termine la calibración y lanza los golpes.
6. Pulsa **Finalizar** para ver los resultados y el video.

## Limitaciones conocidas

- Una sola cámara 2D: la rotación y la trayectoria son aproximaciones y dependen del ángulo de la cámara. Un gancho puede verse recto desde algunos ángulos.
- ML Kit puede perder la muñeca en golpes muy rápidos o con poca luz, y entonces esos criterios quedan No evaluables.
- Un doble jab sin volver a la guardia entre los dos golpes se cuenta como uno solo.
- Los umbrales no se han ajustado con videos reales; solo se probaron con secuencias sintéticas.
- Los resultados no se guardan en un historial. El video queda en la carpeta temporal de la app y el sistema puede borrarlo.
- No hay clasificación automática del tipo de golpe: se evalúa el golpe seleccionado, y si se usa el otro brazo se marca como observación.
