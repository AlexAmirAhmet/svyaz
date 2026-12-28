import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Единая сетка трёх видов, числа утверждены в демо 28.12.2026.
class Metrics {
  const Metrics._({required this.cell, required this.k, required this.border});

  factory Metrics.of({required double height, required int rows, required double pixelRatio}) {
    final p = ((height - padding - stripHeight - rowGap * (rows - 1)) / rows - inner) / 2;
    final cell = math.max(18.0, p);
    final k = math.sqrt(cell / 37).clamp(0.85, 1.35);
    return Metrics._(cell: cell, k: k, border: 5 / pixelRatio);
  }

  static const padding = 8.0;
  static const stripHeight = 34.0;
  static const inner = 3.5;
  static const side = 4.0;
  static const rowGap = 13.5;
  static const stroke = 1.8;

  /// Высота одного поля.
  final double cell;
  final double k;
  final double border;

  double get icon => math.min(20.5 * k, cell - 4);
  double get font => 14 * k;
  double get radius => 11 * k;

  /// Ширина плитки человека: три в ряд.
  static double tileWidth(double width) => (width - 2 * side) / 3;
}

class AppColors {
  static const back = Color(0xFF0D1014);
  static const panel = Color(0xFF151A20);
  static const text = Color(0xFFE6EAEF);
  static const muted = Color(0xFF98A1AC);
  static const line = Color(0xFF2D343D);
  static const blue = Color(0xFF5AA5FF);
  static const pressed = Color(0xFF20262E);
  static const red = Color(0xFFFF8078);
  static const frame = Color(0x26FFFFFF);
}
