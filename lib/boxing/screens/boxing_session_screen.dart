import 'dart:io';

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_pose_detection/google_mlkit_pose_detection.dart';

import '../../services/live_cue_sounds.dart';
import '../../utils/pose_identity_tracker.dart';
import '../../utils/pose_math_utils.dart';
import '../boxing_config.dart';
import '../boxing_pose_utils.dart';
import '../boxing_session_summary.dart';
import '../punch_detector.dart';
import '../punch_evaluation.dart';
import 'boxing_pose_painter.dart';
import 'boxing_results_screen.dart';

/// Cámara en vivo para boxeo de sombra.
///
/// Sigue el mismo flujo de cámara que la vista de powerlifting
/// (`PoseDetectorView`): vista previa con `startImageStream` y, al grabar,
/// `startVideoRecording(onAvailable:)`, que entrega los frames a ML Kit
/// mientras se graba el archivo. El análisis ocurre en el dispositivo.
class BoxingSessionScreen extends StatefulWidget {
  final PunchType punchType;
  final Stance stance;

  const BoxingSessionScreen({
    super.key,
    required this.punchType,
    required this.stance,
  });

  @override
  State<BoxingSessionScreen> createState() => _BoxingSessionScreenState();
}

class _BoxingSessionScreenState extends State<BoxingSessionScreen> {
  final PoseDetector _poseDetector = PoseDetector(
    options: PoseDetectorOptions(mode: PoseDetectionMode.stream),
  );
  final PoseIdentityTracker _poseTracker = PoseIdentityTracker();
  final LiveCueSounds _sounds = LiveCueSounds();
  late final PunchDetector _detector = PunchDetector(
    punchType: widget.punchType,
    stance: widget.stance,
  );

  List<CameraDescription> _cameras = [];
  CameraController? _controller;
  int _cameraIndex = 0;
  bool _canProcess = true;
  bool _isBusy = false;
  bool _isRecording = false;
  bool _togglingRecording = false;
  bool _isExiting = false;
  String? _cameraError;

  DateTime? _recordStart;
  CaptureQuality _quality = CaptureQuality.noBody;
  Map<PoseLandmarkType, Offset> _screenPoints = {};
  final List<Offset> _wristTrail = [];
  PunchEvaluation? _lastPunch;
  DateTime? _lastPunchAt;

  static final Map<DeviceOrientation, int> _orientations = {
    DeviceOrientation.portraitUp: 0,
    DeviceOrientation.landscapeLeft: 90,
    DeviceOrientation.portraitDown: 180,
    DeviceOrientation.landscapeRight: 270,
  };

  PoseSide get _punchingSide =>
      BoxingPoseUtils.anatomicalSide(widget.punchType.arm, widget.stance);

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    await _sounds.prepare();
    if (!mounted) return;
    try {
      _cameras = await availableCameras();
    } catch (e) {
      debugPrint('Boxeo: no se pudieron listar cámaras: $e');
    }
    if (_cameras.isEmpty) {
      if (mounted) setState(() => _cameraError = 'No se encontró ninguna cámara.');
      return;
    }
    // Por defecto la frontal: en boxeo de sombra el usuario quiere ver la pantalla.
    final front = _cameras.indexWhere((c) => c.lensDirection == CameraLensDirection.front);
    _cameraIndex = front >= 0 ? front : 0;
    await _startCamera();
  }

  Future<void> _startCamera() async {
    try {
      final controller = CameraController(
        _cameras[_cameraIndex],
        ResolutionPreset.medium,
        enableAudio: false,
        imageFormatGroup: Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );
      await controller.initialize();
      if (!mounted) {
        await controller.dispose();
        return;
      }
      try {
        await controller.lockCaptureOrientation(DeviceOrientation.portraitUp);
      } catch (e) {
        debugPrint('Boxeo: no se pudo bloquear la orientación: $e');
      }
      _controller = controller;
      _isRecording = false;
      await controller.startImageStream(_processImage);
      if (mounted) setState(() {});
    } catch (e) {
      debugPrint('Boxeo: error al iniciar la cámara: $e');
      if (mounted) setState(() => _cameraError = 'No se pudo iniciar la cámara.');
    }
  }

  Future<void> _releaseCamera({bool discardRecording = true}) async {
    final controller = _controller;
    _controller = null;
    _isRecording = false;
    if (controller == null) return;
    try {
      if (controller.value.isRecordingVideo) {
        final file = await controller.stopVideoRecording();
        if (discardRecording) {
          try {
            await File(file.path).delete();
          } catch (_) {}
        }
      } else if (controller.value.isStreamingImages) {
        await controller.stopImageStream();
      }
    } catch (e) {
      debugPrint('Boxeo: error al detener la cámara: $e');
    }
    await controller.dispose();
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _isRecording) return;
    setState(() {
      _screenPoints = {};
      _wristTrail.clear();
      _quality = CaptureQuality.noBody;
    });
    _poseTracker.reset();
    await _releaseCamera();
    _cameraIndex = (_cameraIndex + 1) % _cameras.length;
    await _startCamera();
  }

  // ---------------------------------------------------------------------------
  // Grabación
  // ---------------------------------------------------------------------------

  Future<void> _toggleRecording() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _togglingRecording || _isExiting) {
      return;
    }
    _togglingRecording = true;
    try {
      if (!controller.value.isRecordingVideo) {
        if (controller.value.isStreamingImages) await controller.stopImageStream();
        _detector.reset();
        _wristTrail.clear();
        _lastPunch = null;
        await controller.startVideoRecording(onAvailable: _processImage);
        _isRecording = true;
        _recordStart = DateTime.now();
      } else {
        await _finish();
      }
    } catch (e) {
      debugPrint('Boxeo: error al controlar la grabación: $e');
      _isRecording = controller.value.isRecordingVideo;
      if (!controller.value.isRecordingVideo && !controller.value.isStreamingImages) {
        try {
          await controller.startImageStream(_processImage);
        } catch (_) {}
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No se pudo cambiar la grabación. Intenta de nuevo.'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
    } finally {
      _togglingRecording = false;
      if (mounted) setState(() {});
    }
  }

  Future<void> _finish() async {
    final controller = _controller;
    if (controller == null) return;
    _isExiting = true;
    _canProcess = false;
    String? videoPath;
    try {
      final file = await controller.stopVideoRecording();
      videoPath = file.path;
    } catch (e) {
      debugPrint('Boxeo: no se pudo detener la grabación: $e');
    }
    _isRecording = false;
    final duration = DateTime.now().difference(_recordStart ?? DateTime.now());
    final summary = BoxingSessionSummary(
      punchType: widget.punchType,
      stance: widget.stance,
      duration: duration,
      punches: _detector.punches,
    );
    await _releaseCamera(discardRecording: false);
    if (!mounted) return;
    await Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (_) => BoxingResultsScreen(summary: summary, videoPath: videoPath),
      ),
    );
  }

  Future<void> _exitWithoutSaving() async {
    if (_isExiting) return;
    _isExiting = true;
    _canProcess = false;
    await _releaseCamera();
    if (mounted) Navigator.pop(context);
  }

  // ---------------------------------------------------------------------------
  // Procesamiento de frames (misma conversión que PoseDetectorView)
  // ---------------------------------------------------------------------------

  InputImageRotation? _imageRotation(CameraDescription camera) {
    if (Platform.isIOS) {
      return InputImageRotationValue.fromRawValue(camera.sensorOrientation);
    } else if (Platform.isAndroid) {
      var compensation =
          _orientations[_controller?.value.deviceOrientation ?? DeviceOrientation.portraitUp];
      if (compensation == null) return null;
      if (camera.lensDirection == CameraLensDirection.front) {
        compensation = (camera.sensorOrientation + compensation) % 360;
      } else {
        compensation = (camera.sensorOrientation - compensation + 360) % 360;
      }
      return InputImageRotationValue.fromRawValue(compensation);
    }
    return null;
  }

  InputImage? _inputImage(CameraImage image, CameraDescription camera) {
    final rotation = _imageRotation(camera);
    if (rotation == null) return null;
    final format = InputImageFormatValue.fromRawValue(image.format.raw);
    if (format == null || image.planes.isEmpty) return null;
    final plane = image.planes.first;
    final Uint8List bytes;
    if (image.planes.length == 1) {
      bytes = plane.bytes;
    } else {
      final buffer = WriteBuffer();
      for (final p in image.planes) {
        buffer.putUint8List(p.bytes);
      }
      bytes = buffer.done().buffer.asUint8List();
    }
    return InputImage.fromBytes(
      bytes: bytes,
      metadata: InputImageMetadata(
        size: Size(image.width.toDouble(), image.height.toDouble()),
        rotation: rotation,
        format: format,
        bytesPerRow: plane.bytesPerRow,
      ),
    );
  }

  Future<void> _processImage(CameraImage image) async {
    if (_isBusy || !_canProcess || _controller == null) return;
    _isBusy = true;
    try {
      final camera = _cameras[_cameraIndex];
      final input = _inputImage(image, camera);
      if (input == null) return;
      final poses = await _poseDetector.processImage(input);
      if (!mounted || !_canProcess) return;

      final now = DateTime.now().millisecondsSinceEpoch;
      final size = input.metadata!.size;
      final rotation = input.metadata!.rotation;
      final lens = camera.lensDirection;

      if (poses.isEmpty) {
        _quality = CaptureQuality.noBody;
        _screenPoints = {};
        if (_isRecording) _detector.markMissing(now);
      } else {
        final pose = _poseTracker.select(poses);
        Map<PoseLandmarkType, PoseLandmark> drawn;
        if (_isRecording) {
          final evaluation = _detector.update(pose, now);
          _quality = _detector.quality;
          drawn = _detector.smoothedLandmarks;
          if (evaluation != null) _onPunch(evaluation);
        } else {
          _quality = CaptureQuality.assess(pose.landmarks, BoxingThresholds.defaults);
          drawn = {
            for (final e in pose.landmarks.entries)
              if (e.value.likelihood >= BoxingThresholds.defaults.minLandmarkConfidence)
                e.key: e.value,
          };
        }
        _screenPoints = {
          for (final e in drawn.entries)
            e.key: Offset(
              _translateX(e.value.x, size, rotation, lens),
              _translateY(e.value.y, size, rotation),
            ),
        };
        _updateTrail();
      }
      setState(() {});
    } catch (e) {
      debugPrint('Boxeo: error en la detección: $e');
    } finally {
      _isBusy = false;
    }
  }

  void _updateTrail() {
    final phase = _detector.phase;
    final active = _isRecording &&
        (phase == PunchPhase.start ||
            phase == PunchPhase.development ||
            phase == PunchPhase.peak ||
            phase == PunchPhase.returning);
    if (!active) {
      if (phase == PunchPhase.guard) _wristTrail.clear();
      return;
    }
    final arm = _detector.activeArm ?? widget.punchType.arm;
    final side = BoxingPoseUtils.anatomicalSide(arm, widget.stance);
    final wrist = _screenPoints[BoxingPoseUtils.wristOf(side)];
    if (wrist == null) return;
    _wristTrail.add(wrist);
    if (_wristTrail.length > 30) _wristTrail.removeAt(0);
  }

  void _onPunch(PunchEvaluation evaluation) {
    _lastPunch = evaluation;
    _lastPunchAt = DateTime.now();
    switch (evaluation.outcome) {
      case PunchOutcome.meetsCriteria:
        _sounds.playSuccess();
      case PunchOutcome.withObservations:
        _sounds.playAlert();
      case PunchOutcome.notEvaluable:
        break;
    }
  }

  double _translateX(
    double x,
    Size imageSize,
    InputImageRotation rotation,
    CameraLensDirection lens,
  ) {
    final screenWidth = MediaQuery.of(context).size.width;
    final imageWidth = Platform.isIOS ? imageSize.width : imageSize.height;
    late final double mapped;
    switch (rotation) {
      case InputImageRotation.rotation90deg:
        mapped = lens == CameraLensDirection.front
            ? screenWidth - (x * screenWidth / imageWidth)
            : x * screenWidth / imageWidth;
      case InputImageRotation.rotation270deg:
        mapped = lens == CameraLensDirection.front
            ? x * screenWidth / imageWidth
            : screenWidth - (x * screenWidth / imageWidth);
      default:
        mapped = lens == CameraLensDirection.front
            ? screenWidth - (x * screenWidth / imageSize.width)
            : x * screenWidth / imageSize.width;
    }
    // Igual que en powerlifting: al grabar en Android la previa frontal se
    // espeja aparte, así que se mueven los puntos para que coincidan.
    if (Platform.isAndroid && _isRecording && lens == CameraLensDirection.front) {
      return screenWidth - mapped;
    }
    return mapped;
  }

  double _translateY(double y, Size imageSize, InputImageRotation rotation) {
    final screenHeight = MediaQuery.of(context).size.height;
    switch (rotation) {
      case InputImageRotation.rotation90deg:
      case InputImageRotation.rotation270deg:
        return y * screenHeight / (Platform.isIOS ? imageSize.height : imageSize.width);
      default:
        return y * screenHeight / imageSize.height;
    }
  }

  // ---------------------------------------------------------------------------
  // Vista previa (misma corrección de rotación que PoseDetectorView)
  // ---------------------------------------------------------------------------

  Widget _preview() {
    final controller = _controller!;
    if (!Platform.isAndroid || !controller.value.isRecordingVideo) {
      final ratio = controller.value.aspectRatio;
      if (ratio == 0) return CameraPreview(controller);
      final isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;
      final displayRatio = isLandscape ? ratio : (1 / ratio);
      const base = 1000.0;
      return ClipRect(
        child: FittedBox(
          fit: BoxFit.cover,
          clipBehavior: Clip.hardEdge,
          child: SizedBox(width: base * displayRatio, height: base, child: CameraPreview(controller)),
        ),
      );
    }

    final previewSize = controller.value.previewSize;
    if (previewSize == null) return CameraPreview(controller);
    final camera = _cameras[_cameraIndex];
    final rawTurns = (camera.sensorOrientation ~/ 90) % 4;
    final isFront = camera.lensDirection == CameraLensDirection.front;
    final turns = isFront ? rawTurns : (4 - rawTurns) % 4;
    final rotated = turns % 2 == 1;
    Widget preview = RotatedBox(
      quarterTurns: turns,
      child: SizedBox(
        width: previewSize.width,
        height: previewSize.height,
        child: controller.buildPreview(),
      ),
    );
    if (isFront) preview = Transform.flip(flipX: true, child: preview);
    return FittedBox(
      fit: BoxFit.cover,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: rotated ? previewSize.height : previewSize.width,
        height: rotated ? previewSize.width : previewSize.height,
        child: preview,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  Color get _qualityColor {
    switch (_quality.level) {
      case CaptureLevel.good:
        return Colors.greenAccent;
      case CaptureLevel.fair:
        return Colors.amberAccent;
      case CaptureLevel.poor:
      case CaptureLevel.none:
        return Colors.redAccent;
    }
  }

  String get _qualityLabel {
    switch (_quality.level) {
      case CaptureLevel.good:
        return 'Postura detectada';
      case CaptureLevel.fair:
        return 'Detección parcial';
      case CaptureLevel.poor:
        return 'Detección baja';
      case CaptureLevel.none:
        return 'Sin cuerpo';
    }
  }

  Color _outcomeColor(PunchOutcome o) {
    switch (o) {
      case PunchOutcome.meetsCriteria:
        return Colors.greenAccent;
      case PunchOutcome.withObservations:
        return Colors.amberAccent;
      case PunchOutcome.notEvaluable:
        return Colors.white54;
    }
  }

  Color get _armColor {
    if (!_isRecording) return Colors.white70;
    switch (_detector.phase) {
      case PunchPhase.calibrating:
        return Colors.cyanAccent;
      case PunchPhase.guard:
        return Colors.greenAccent;
      case PunchPhase.recovering:
        return Colors.amberAccent;
      default:
        return Colors.redAccent;
    }
  }

  Widget _pill(Widget child, {Color border = Colors.white24}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.black.withAlpha(190),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border, width: 1.2),
        ),
        child: child,
      );

  Widget _counter(String label, int value, Color color) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('$value', style: TextStyle(color: color, fontSize: 26, fontWeight: FontWeight.bold)),
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
        ],
      );

  Widget _topBar() {
    return Row(
      children: [
        CircleAvatar(
          backgroundColor: Colors.black54,
          child: IconButton(
            icon: const Icon(Icons.close, color: Colors.white),
            onPressed: _exitWithoutSaving,
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: _pill(
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.circle, size: 10, color: _qualityColor),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '$_qualityLabel · ${(_quality.confidence * 100).round()}%',
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            border: _qualityColor,
          ),
        ),
        const SizedBox(width: 8),
        if (_cameras.length > 1 && !_isRecording)
          CircleAvatar(
            backgroundColor: Colors.black54,
            child: IconButton(
              icon: const Icon(Icons.cameraswitch, color: Colors.white),
              onPressed: _switchCamera,
            ),
          ),
      ],
    );
  }

  Widget _statusPanel() {
    final punches = _detector.punches;
    final meets = punches.where((p) => p.outcome == PunchOutcome.meetsCriteria).length;
    final phase = _detector.phase;
    final last = _lastPunch;
    final showLast = last != null &&
        _lastPunchAt != null &&
        DateTime.now().difference(_lastPunchAt!) < const Duration(seconds: 4);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_quality.warning != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _pill(
              Row(
                children: [
                  const Icon(Icons.warning_amber_rounded, color: Colors.amberAccent, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _quality.warning!,
                      style: const TextStyle(color: Colors.white, fontSize: 12),
                    ),
                  ),
                ],
              ),
              border: Colors.amberAccent,
            ),
          ),
        if (_isRecording && phase == PunchPhase.calibrating)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _pill(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Sostén la guardia quieta para calibrar…',
                    style: TextStyle(color: Colors.white, fontSize: 13),
                  ),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(
                    value: _detector.calibrationProgress,
                    color: Colors.cyanAccent,
                    backgroundColor: Colors.white12,
                  ),
                ],
              ),
              border: Colors.cyanAccent,
            ),
          ),
        if (showLast)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: _pill(
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Golpe ${last.number}',
                    style: TextStyle(
                      color: _outcomeColor(last.outcome),
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  for (final m in last.feedback())
                    Text('• $m', style: const TextStyle(color: Colors.white, fontSize: 12)),
                ],
              ),
              border: _outcomeColor(last.outcome),
            ),
          ),
        _pill(
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceAround,
            children: [
              _counter('Detectados', punches.length, Colors.white),
              _counter('Cumplen criterios', meets, Colors.greenAccent),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _isRecording ? phase.label : 'Vista previa',
                    style: TextStyle(color: _armColor, fontWeight: FontWeight.w600, fontSize: 12),
                  ),
                  Text(
                    widget.punchType.label,
                    style: const TextStyle(color: Colors.white70, fontSize: 11),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            if (_isRecording)
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => setState(_detector.recalibrate),
                  icon: const Icon(Icons.restart_alt),
                  label: const Text('Recalibrar'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.cyanAccent,
                    side: const BorderSide(color: Colors.cyanAccent),
                    backgroundColor: Colors.black54,
                    minimumSize: const Size.fromHeight(50),
                  ),
                ),
              ),
            if (_isRecording) const SizedBox(width: 12),
            Expanded(
              flex: 2,
              child: ElevatedButton.icon(
                onPressed: _togglingRecording ? null : _toggleRecording,
                icon: Icon(_isRecording ? Icons.stop : Icons.fiber_manual_record),
                label: Text(_isRecording ? 'Finalizar' : 'Iniciar grabación'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: _isRecording ? Colors.white : Colors.redAccent,
                  foregroundColor: _isRecording ? Colors.red : Colors.white,
                  minimumSize: const Size.fromHeight(50),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  @override
  void dispose() {
    _canProcess = false;
    _sounds.close();
    _poseDetector.close();
    final controller = _controller;
    _controller = null;
    if (controller != null) {
      if (controller.value.isRecordingVideo) {
        controller.stopVideoRecording().then((file) async {
          try {
            await File(file.path).delete();
          } catch (_) {}
        }).whenComplete(controller.dispose);
      } else if (controller.value.isStreamingImages) {
        controller.stopImageStream().whenComplete(controller.dispose);
      } else {
        controller.dispose();
      }
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final ready = controller != null && controller.value.isInitialized;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _exitWithoutSaving();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: !ready
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_cameraError == null)
                      const CircularProgressIndicator(color: Colors.redAccent)
                    else
                      const Icon(Icons.videocam_off, color: Colors.white54, size: 40),
                    const SizedBox(height: 16),
                    Text(
                      _cameraError ?? 'Iniciando cámara…',
                      style: const TextStyle(color: Colors.white70),
                    ),
                    if (_cameraError != null)
                      TextButton(
                        onPressed: () => Navigator.pop(context),
                        child: const Text('Volver'),
                      ),
                  ],
                ),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(child: _preview()),
                  CustomPaint(
                    painter: BoxingPosePainter(
                      points: _screenPoints,
                      punchingSide: _punchingSide,
                      highlight: _armColor,
                      wristTrail: List.of(_wristTrail),
                    ),
                    size: Size.infinite,
                  ),
                  Positioned(
                    top: MediaQuery.of(context).padding.top + 12,
                    left: 16,
                    right: 16,
                    child: _topBar(),
                  ),
                  Positioned(
                    left: 16,
                    right: 16,
                    bottom: MediaQuery.of(context).padding.bottom + 16,
                    child: _statusPanel(),
                  ),
                ],
              ),
      ),
    );
  }
}
