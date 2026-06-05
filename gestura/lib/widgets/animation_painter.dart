import 'package:flutter/material.dart';

class AnimationPainter extends CustomPainter {
  final Map<String, dynamic> frameData;
  final Map<String, dynamic>? nextFrameData;
  final double progress; // 0.0 to 1.0 between current and next frame

  AnimationPainter({
    required this.frameData,
    this.nextFrameData,
    this.progress = 0.0,
  });

  // MediaPipe Hand Connections
  static const List<List<int>> handConnections = [
    [0, 1], [1, 2], [2, 3], [3, 4],
    [0, 5], [5, 6], [6, 7], [7, 8],
    [5, 9], [9, 10], [10, 11], [11, 12],
    [9, 13], [13, 14], [14, 15], [15, 16],
    [13, 17], [17, 18], [18, 19], [19, 20],
    [0, 17]
  ];

  static const List<List<int>> poseConnections = [
    [11, 12], [11, 13], [13, 15], [12, 14], [14, 16],
    [11, 23], [12, 24], [23, 24], [23, 25], [24, 26],
    [25, 27], [26, 28], [27, 29], [28, 30], [29, 31],
    [30, 32], [27, 31], [28, 32]
  ];

  @override
  void paint(Canvas canvas, Size size) {
    // Background
    final paintBg = Paint()..color = const Color(0xFF0F111A);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), paintBg);

    // Subtle dark grid
    final gridPaint = Paint()
      ..color = const Color(0xFF161A25)
      ..strokeWidth = 1.0;
    for (int i = 0; i < size.width; i += 40) {
      canvas.drawLine(Offset(i.toDouble(), 0), Offset(i.toDouble(), size.height), gridPaint);
    }
    for (int i = 0; i < size.height; i += 40) {
      canvas.drawLine(Offset(0, i.toDouble()), Offset(size.width, i.toDouble()), gridPaint);
    }

    if (frameData.isEmpty) return;

    Paint getNeon(Color c, double stroke, bool isFill) {
      return Paint()
        ..color = c
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..style = isFill ? PaintingStyle.fill : PaintingStyle.stroke;
    }

    // MediaPipe specific colors (higher contrast, no glow)
    final Paint poseLine = getNeon(const Color(0xFF00E5FF), 4.0, false);
    
    // Left Hand (vibrant red)
    final Paint lLine = getNeon(const Color(0xFFFF5252), 2.0, false);
    
    // Right Hand (vibrant green)
    final Paint rLine = getNeon(const Color(0xFFB2FF59), 2.0, false);

    // Face (vibrant yellow)
    final Paint fDot = getNeon(const Color(0xFFFFFF00), 1.0, true);

    Offset _getInterpolatedOffset(List<dynamic> current, List<dynamic>? next, int idx, Size canvasSize) {
      if (idx >= current.length) return Offset.zero;
      
      double x = (current[idx]['x'] as num).toDouble();
      double y = (current[idx]['y'] as num).toDouble();

      if (next != null && idx < next.length) {
        double nx = (next[idx]['x'] as num).toDouble();
        double ny = (next[idx]['y'] as num).toDouble();
        
        // Linear Interpolation: current + (next - current) * progress
        x = x + (nx - x) * progress;
        y = y + (ny - y) * progress;
      }

      // Flip X for natural display
      return Offset((1.0 - x) * canvasSize.width, y * canvasSize.height);
    }

    void drawNet(List<dynamic> points, List<dynamic>? nextPoints, List<List<int>> connections, Paint linePt) {
      for (var line in connections) {
        if (line[0] < points.length && line[1] < points.length) {
          final p1 = _getInterpolatedOffset(points, nextPoints, line[0], size);
          final p2 = _getInterpolatedOffset(points, nextPoints, line[1], size);
          canvas.drawLine(p1, p2, linePt);
        }
      }
    }

    final lhand = frameData['lhand'] as List<dynamic>?;
    final rhand = frameData['rhand'] as List<dynamic>?;
    final pose = frameData['pose'] as List<dynamic>?;
    final face = frameData['face'] as List<dynamic>?;

    final nextLhand = nextFrameData?['lhand'] as List<dynamic>?;
    final nextRhand = nextFrameData?['rhand'] as List<dynamic>?;
    final nextPose = nextFrameData?['pose'] as List<dynamic>?;
    final nextFace = nextFrameData?['face'] as List<dynamic>?;

    if (pose != null && pose.isNotEmpty) {
      drawNet(pose, nextPose, poseConnections, poseLine);
    }
    if (lhand != null && lhand.isNotEmpty) {
      drawNet(lhand, nextLhand, handConnections, lLine);
    }
    if (rhand != null && rhand.isNotEmpty) {
      drawNet(rhand, nextRhand, handConnections, rLine);
    }
    if (face != null && face.isNotEmpty) {
      for (int i = 0; i < face.length; i++) {
        final pos = _getInterpolatedOffset(face, nextFace, i, size);
        canvas.drawCircle(pos, 1.5, fDot);
      }
    }
  }

  @override
  bool shouldRepaint(covariant AnimationPainter oldDelegate) => true;
}
