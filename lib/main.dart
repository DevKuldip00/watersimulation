import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:sensors_plus/sensors_plus.dart';

void main() {
  runApp(const WaterApp());
}

class WaterApp extends StatelessWidget {
  const WaterApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      debugShowCheckedModeBanner: false,
      home: WaterScreen(),
    );
  }
}

/// Represents a single surface point on the water wave
class WaterColumn {
  double height; // current height offset from base
  double velocity;
  double targetHeight;

  WaterColumn({this.height = 0, this.velocity = 0, this.targetHeight = 0});
}

class WaterScreen extends StatefulWidget {
  const WaterScreen({super.key});

  @override
  State<WaterScreen> createState() => _WaterScreenState();
}

class _WaterScreenState extends State<WaterScreen>
    with SingleTickerProviderStateMixin {
  // Physics constants
  static const int _numColumns = 80;
  static const double _tension = 0.025;
  static const double _dampening = 0.028;
  static const double _spread = 0.25;
  static const double _baseWaterFill = 0.30; // 30% of screen height

  // Gravity / tilt state
  double _tiltX = 0; // left-right tilt
  double _tiltY = 0; // forward-back tilt

  // Shake detection
  final List<double> _accelHistory = [];
  double _shakeIntensity = 0;

  // Wave columns
  final List<WaterColumn> _columns =
  List.generate(_numColumns, (_) => WaterColumn());

  // Base water level (fraction of screen)
  double _baseLevel = _baseWaterFill;

  late Ticker _ticker;
  double _time = 0;

  @override
  void initState() {
    super.initState();

    // Listen to accelerometer
    accelerometerEventStream().listen(_onAccelerometer);

    // Start animation ticker
    _ticker = createTicker(_onTick)..start();
  }

  void _onAccelerometer(AccelerometerEvent event) {
    // Tilt: x axis = left/right, y axis = forward/back
    // Normalize: device at rest is ~9.8 on z axis
    _tiltX = (event.x / 9.8).clamp(-1.0, 1.0);
    _tiltY = (event.y / 9.8).clamp(-1.0, 1.0);

    // Shake detection: measure magnitude change
    final mag = sqrt(event.x * event.x + event.y * event.y + event.z * event.z);
    _accelHistory.add(mag);
    if (_accelHistory.length > 5) _accelHistory.removeAt(0);

    if (_accelHistory.length == 5) {
      final avg = _accelHistory.reduce((a, b) => a + b) / 5;
      final variance = _accelHistory
          .map((v) => (v - avg) * (v - avg))
          .reduce((a, b) => a + b) / 5;
      if (variance > 8) {
        _shakeIntensity = (variance / 20).clamp(0, 1);
        _triggerShakeWave(_shakeIntensity);
      }
    }
  }

  void _triggerShakeWave(double intensity) {
    final rand = Random();
    for (int i = 0; i < _numColumns; i++) {
      if (rand.nextDouble() < 0.3) {
        final waveHeight = (rand.nextDouble() * 2 - 1) * intensity * 80;
        _columns[i].height += waveHeight;
        _columns[i].velocity += waveHeight * 0.5;
      }
    }
  }

  void _onTick(Duration elapsed) {
    final dt = elapsed.inMilliseconds / 1000.0;
    _time += dt;
    _shakeIntensity *= 0.95;

    final screenWidth = MediaQuery.of(context).size.width;
    final screenHeight = MediaQuery.of(context).size.height;

    // Tilt effect: adjust base level slope across columns
    // tiltX: positive = phone tilts right → water moves left (base level higher on left)
    final tiltSlope = _tiltX * 0.15; // fraction of screen

    // tiltY affects overall base level (phone tilted forward = water level seems to rise slightly)
    final tiltYOffset = _tiltY * 0.05;

    // Update each column
    for (int i = 0; i < _numColumns; i++) {
      final col = _columns[i];
      final fraction = i / (_numColumns - 1);

      // Target based on tilt slope + gentle ambient wave
      final ambientWave =
          sin(_time * 1.2 + fraction * 4) * 3 + cos(_time * 0.8 + fraction * 3) * 2;
      col.targetHeight = ambientWave + tiltYOffset * screenHeight;

      // Spring force toward target
      final x = col.height - col.targetHeight;
      final acceleration = -_tension * x - _dampening * col.velocity;
      col.velocity += acceleration;
      col.height += col.velocity;
    }

    // Propagate waves (shallow water simulation)
    final leftDelta = List<double>.filled(_numColumns, 0);
    final rightDelta = List<double>.filled(_numColumns, 0);

    for (int pass = 0; pass < 8; pass++) {
      for (int i = 0; i < _numColumns; i++) {
        if (i > 0) {
          leftDelta[i] = _spread * (_columns[i].height - _columns[i - 1].height);
          _columns[i - 1].velocity += leftDelta[i];
        }
        if (i < _numColumns - 1) {
          rightDelta[i] =
              _spread * (_columns[i].height - _columns[i + 1].height);
          _columns[i + 1].velocity += rightDelta[i];
        }
      }
      for (int i = 0; i < _numColumns; i++) {
        if (i > 0) _columns[i - 1].height += leftDelta[i];
        if (i < _numColumns - 1) _columns[i + 1].height += rightDelta[i];
      }
    }

    // Tilt: shift base water level per column based on tiltSlope
    for (int i = 0; i < _numColumns; i++) {
      final fraction = i / (_numColumns - 1);
      // tiltX positive = right side higher, so left columns get more water
      _columns[i].targetHeight +=
          (0.5 - fraction) * tiltSlope * screenHeight * 2;
    }

    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    return Scaffold(
      backgroundColor: const Color(0xFF0A0F1E),
      body: Stack(
        children: [
          // Background gradient (sky/atmosphere)
          Container(
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.center,
                colors: [
                  Color(0xFF0A0F1E),
                  Color(0xFF0D1B3E),
                ],
              ),
            ),
          ),
          // Water painter
          CustomPaint(
            size: size,
            painter: WaterPainter(
              columns: _columns,
              baseLevel: _baseLevel,
              time: _time,
              tiltX: _tiltX,
            ),
          ),
          // Overlay UI
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'FLUID',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 38,
                      fontWeight: FontWeight.w200,
                      letterSpacing: 12,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Tilt to move • Shake for waves',
                    style: TextStyle(
                      color: Colors.white.withOpacity(0.4),
                      fontSize: 12,
                      letterSpacing: 2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class WaterPainter extends CustomPainter {
  final List<WaterColumn> columns;
  final double baseLevel;
  final double time;
  final double tiltX;

  WaterPainter({
    required this.columns,
    required this.baseLevel,
    required this.time,
    required this.tiltX,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final numCols = columns.length;
    final colWidth = size.width / (numCols - 1);

    // Build wave surface path
    final path = Path();
    final waterBaseY = size.height * (1 - baseLevel);

    // Start bottom-left
    path.moveTo(0, size.height);
    path.lineTo(0, waterBaseY - columns[0].height);

    // Smooth curve through all column points
    for (int i = 0; i < numCols - 1; i++) {
      final x1 = i * colWidth;
      final y1 = waterBaseY - columns[i].height;
      final x2 = (i + 1) * colWidth;
      final y2 = waterBaseY - columns[i + 1].height;
      final cpX = (x1 + x2) / 2;
      path.quadraticBezierTo(x1, y1, cpX, (y1 + y2) / 2);
    }

    // Last column
    final lastX = (numCols - 1) * colWidth;
    final lastY = waterBaseY - columns[numCols - 1].height;
    path.lineTo(lastX, lastY);
    path.lineTo(size.width, size.height);
    path.close();

    // Deep water gradient
    final waterGradient = LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [
        const Color(0xFF1A6BAF).withOpacity(0.9),
        const Color(0xFF0D3B6E).withOpacity(0.95),
        const Color(0xFF071E3D),
      ],
      stops: const [0, 0.4, 1],
    );

    final waterPaint = Paint()
      ..shader = waterGradient.createShader(
        Rect.fromLTWH(0, waterBaseY - 80, size.width, size.height),
      );

    canvas.drawPath(path, waterPaint);

    // Draw foam / highlight layer on surface
    _drawSurfaceHighlights(canvas, size, waterBaseY, numCols, colWidth);

    // Inner glow at surface
    _drawSurfaceGlow(canvas, size, waterBaseY, numCols, colWidth);

    // Caustic light patterns inside water
    _drawCaustics(canvas, size, waterBaseY);
  }

  void _drawSurfaceGlow(Canvas canvas, Size size, double waterBaseY,
      int numCols, double colWidth) {
    final glowPath = Path();
    glowPath.moveTo(0, waterBaseY - columns[0].height);

    for (int i = 0; i < numCols - 1; i++) {
      final x1 = i * colWidth;
      final y1 = waterBaseY - columns[i].height;
      final x2 = (i + 1) * colWidth;
      final y2 = waterBaseY - columns[i + 1].height;
      final cpX = (x1 + x2) / 2;
      glowPath.quadraticBezierTo(x1, y1, cpX, (y1 + y2) / 2);
    }
    glowPath.lineTo((numCols - 1) * colWidth,
        waterBaseY - columns[numCols - 1].height);

    // Stroke with a glowing white/cyan line
    final glowPaint = Paint()
      ..color = const Color(0xFF7ECFFF).withOpacity(0.6)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4);
    canvas.drawPath(glowPath, glowPaint);

    final sharpPaint = Paint()
      ..color = Colors.white.withOpacity(0.8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawPath(glowPath, sharpPaint);
  }

  void _drawSurfaceHighlights(Canvas canvas, Size size, double waterBaseY,
      int numCols, double colWidth) {
    final rand = Random(42);
    final highlightPaint = Paint()
      ..color = Colors.white.withOpacity(0.08)
      ..style = PaintingStyle.fill
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 8);

    // Draw ~6 elliptical highlight blobs that drift
    for (int h = 0; h < 6; h++) {
      final baseX = (h / 6) * size.width + sin(time * 0.5 + h) * 20;
      final baseY = waterBaseY - 20 + cos(time * 0.4 + h * 1.3) * 8;

      // Only draw if above water surface at that x
      final colIndex = ((baseX / size.width) * (numCols - 1)).round().clamp(0, numCols - 1);
      final surfaceY = waterBaseY - columns[colIndex].height;

      if (baseY >= surfaceY) continue;

      canvas.drawOval(
        Rect.fromCenter(
          center: Offset(baseX, baseY + (baseY - surfaceY) * 0.5),
          width: 60 + rand.nextDouble() * 40,
          height: 12 + rand.nextDouble() * 8,
        ),
        highlightPaint,
      );
    }
  }

  void _drawCaustics(Canvas canvas, Size size, double waterBaseY) {
    final causticPaint = Paint()
      ..color = const Color(0xFF4AA8FF).withOpacity(0.04)
      ..style = PaintingStyle.fill
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 15);

    for (int c = 0; c < 8; c++) {
      final x = (sin(time * 0.3 + c * 1.1) * 0.5 + 0.5) * size.width;
      final y = waterBaseY + 40 + (cos(time * 0.2 + c * 0.7) * 0.5 + 0.5) *
          (size.height - waterBaseY - 60);
      final r = 30 + sin(time + c) * 15;
      canvas.drawCircle(Offset(x, y), r, causticPaint);
    }
  }

  @override
  bool shouldRepaint(WaterPainter old) => true;
}