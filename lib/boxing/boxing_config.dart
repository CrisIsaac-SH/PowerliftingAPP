/// Configuración del módulo experimental de boxeo de sombra.
///
/// IMPORTANTE: todos los umbrales de este archivo son valores EXPERIMENTALES
/// elegidos de forma heurística para una cámara fija a ~45°. No son estándares
/// biomecánicos validados científicamente. Se reúnen aquí para poder afinarlos
/// en un solo lugar (o pasar otros valores en pruebas) sin tocar la lógica.
library;

/// Golpe que el usuario elige practicar.
enum PunchType { jab, cross, leadHook, rearHook }

/// Guardia del deportista.
enum Stance {
  /// Pie y mano izquierda adelantados.
  orthodox,

  /// Zurda: pie y mano derecha adelantados.
  southpaw,
}

/// Brazo según la guardia (no según el lado anatómico).
enum BoxingArm { lead, rear }

extension PunchTypeInfo on PunchType {
  String get label {
    switch (this) {
      case PunchType.jab:
        return 'Jab';
      case PunchType.cross:
        return 'Recto (cross)';
      case PunchType.leadHook:
        return 'Gancho adelantado';
      case PunchType.rearHook:
        return 'Gancho atrasado';
    }
  }

  /// Brazo con el que se lanza el golpe.
  BoxingArm get arm {
    switch (this) {
      case PunchType.jab:
      case PunchType.leadHook:
        return BoxingArm.lead;
      case PunchType.cross:
      case PunchType.rearHook:
        return BoxingArm.rear;
    }
  }

  bool get isHook => this == PunchType.leadHook || this == PunchType.rearHook;
}

extension StanceInfo on Stance {
  String get label {
    switch (this) {
      case Stance.orthodox:
        return 'Ortodoxa';
      case Stance.southpaw:
        return 'Zurda (southpaw)';
    }
  }

  String get description {
    switch (this) {
      case Stance.orthodox:
        return 'Pie y mano izquierda adelantados';
      case Stance.southpaw:
        return 'Pie y mano derecha adelantados';
    }
  }
}

extension BoxingArmInfo on BoxingArm {
  String get label => this == BoxingArm.lead ? 'adelantada' : 'atrasada';
  BoxingArm get opposite => this == BoxingArm.lead ? BoxingArm.rear : BoxingArm.lead;
}

/// Umbrales experimentales. Las distancias van normalizadas por la longitud
/// del torso (punto medio de hombros → punto medio de caderas), para que no
/// dependan de lo lejos que esté la persona de la cámara.
class BoxingThresholds {
  // ---------------------------------------------------------------------------
  // Calidad de captura
  // ---------------------------------------------------------------------------

  /// Confianza mínima de ML Kit para usar una articulación.
  final double minLandmarkConfidence;

  /// Confianza media de las articulaciones clave por debajo de la cual la
  /// captura se considera baja.
  final double goodQualityConfidence;

  // ---------------------------------------------------------------------------
  // Suavizado y calibración
  // ---------------------------------------------------------------------------

  /// Factor EMA para las coordenadas (1 = sin suavizado). Un valor bajo
  /// recorta el pico de golpes rápidos, por eso es alto.
  final double smoothingFactor;

  /// Tiempo quieto en guardia para calibrar las referencias del deportista.
  final int calibrationMs;

  /// Movimiento máximo de las muñecas durante la calibración (en torsos).
  final double calibrationJitter;

  /// Adaptación lenta de la referencia de guardia mientras se está quieto
  /// (corrige pequeñas derivas de postura o pasos).
  final double guardAdaptFactor;

  // ---------------------------------------------------------------------------
  // Máquina de estados (desplazamiento de la muñeca respecto a la guardia)
  // ---------------------------------------------------------------------------

  /// Desplazamiento para considerar que empezó un golpe.
  final double startDisplacement;

  /// Frames seguidos por encima de [startDisplacement] para abrir el golpe.
  final int startFrames;

  /// Desplazamiento para pasar de "inicio" a "desarrollo".
  final double developmentDisplacement;

  /// Recorrido mínimo para que el gesto cuente como golpe.
  final double minPeakDisplacement;

  /// Caída relativa desde el máximo que marca el punto de mayor recorrido.
  final double peakDropRatio;

  /// Por debajo de esto la muñeca volvió a la guardia (histéresis respecto a
  /// [startDisplacement]).
  final double returnDisplacement;

  /// Tiempo máximo tras el pico para volver a la guardia. Si se supera, el
  /// golpe se cuenta con la observación de retorno.
  final int returnTimeoutMs;

  /// Duración máxima desde el inicio hasta el pico. Más es un gesto que no es golpe.
  final int maxOutwardMs;

  /// Pausa mínima tras contar un golpe antes de aceptar otro (antirrebote).
  final int refractoryMs;

  /// Ausencia de articulaciones que cancela un golpe abierto sin contarlo.
  final int lostTrackingMs;

  /// Si tras un golpe la muñeca no vuelve a la guardia en este plazo, se toma
  /// la postura actual como nueva guardia (evita quedarse bloqueado).
  final int recoverTimeoutMs;

  // ---------------------------------------------------------------------------
  // Criterios de evaluación
  // ---------------------------------------------------------------------------

  /// Jab/recto: ángulo de codo máximo que se lee como brazo extendido.
  final double straightMinElbowAngle;

  /// Jab/recto: aumento mínimo del ángulo del codo respecto a la guardia.
  final double straightMinElbowGain;

  /// Jab/recto: desviación máxima de la muñeca respecto a la línea recta,
  /// como fracción de la longitud del recorrido.
  final double straightMaxDeviation;

  /// Ganchos: rango de flexión de codo esperado en el punto de mayor recorrido.
  final double hookMinElbowAngle;
  final double hookMaxElbowAngle;

  /// Ganchos: desviación mínima que se lee como trayectoria curva.
  final double hookMinDeviation;

  /// Recorrido mínimo (en torsos) para poder evaluar una trayectoria.
  final double minTrajectoryLength;

  /// Rotación: cambio de ángulo de la línea de hombros (grados).
  final double minShoulderRotationDeg;

  /// Rotación: cambio relativo del ancho aparente de hombros.
  final double minShoulderWidthChange;

  /// Rotación: cambio de ángulo de la línea de caderas (grados).
  final double minHipRotationDeg;

  /// Rotación: cambio relativo del ancho aparente de caderas.
  final double minHipWidthChange;

  /// Estabilidad: cambio máximo de inclinación del torso (grados).
  final double maxTorsoLeanChangeDeg;

  /// Estabilidad: desplazamiento máximo del centro de cadera (en torsos).
  final double maxHipShift;

  /// Mano contraria: desplazamiento máximo respecto a su guardia (en torsos).
  final double guardHandMaxDisplacement;

  /// Mano contraria: descenso máximo respecto a su guardia (en torsos).
  final double guardHandMaxDrop;

  /// Muestras válidas mínimas para evaluar un criterio.
  final int minSamplesForCriterion;

  const BoxingThresholds({
    this.minLandmarkConfidence = 0.5,
    this.goodQualityConfidence = 0.75,
    this.smoothingFactor = 0.65,
    this.calibrationMs = 1500,
    this.calibrationJitter = 0.12,
    this.guardAdaptFactor = 0.03,
    this.startDisplacement = 0.20,
    this.startFrames = 2,
    this.developmentDisplacement = 0.32,
    this.minPeakDisplacement = 0.45,
    this.peakDropRatio = 0.15,
    this.returnDisplacement = 0.14,
    this.returnTimeoutMs = 1500,
    this.maxOutwardMs = 1500,
    this.refractoryMs = 150,
    this.lostTrackingMs = 500,
    this.recoverTimeoutMs = 3000,
    this.straightMinElbowAngle = 150,
    this.straightMinElbowGain = 35,
    this.straightMaxDeviation = 0.25,
    this.hookMinElbowAngle = 50,
    this.hookMaxElbowAngle = 140,
    this.hookMinDeviation = 0.12,
    this.minTrajectoryLength = 0.25,
    this.minShoulderRotationDeg = 6,
    this.minShoulderWidthChange = 0.12,
    this.minHipRotationDeg = 4,
    this.minHipWidthChange = 0.08,
    this.maxTorsoLeanChangeDeg = 20,
    this.maxHipShift = 0.35,
    this.guardHandMaxDisplacement = 0.35,
    this.guardHandMaxDrop = 0.25,
    this.minSamplesForCriterion = 2,
  });

  static const BoxingThresholds defaults = BoxingThresholds();
}
