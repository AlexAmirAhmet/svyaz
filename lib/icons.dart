import 'package:flutter/widgets.dart';

import 'icon_paths.dart';

/// Рисует значок 24×24 линиями заданной толщины, как в демо.
class LineIcon extends StatelessWidget {
  const LineIcon(this.name, {super.key, required this.size, required this.color, this.stroke = 1.8});

  final String name;
  final double size;
  final Color color;
  final double stroke;

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: _IconPainter(name, color, stroke));
}

class _IconPainter extends CustomPainter {
  _IconPainter(this.name, this.color, this.stroke);

  final String name;
  final Color color;
  final double stroke;

  static final Map<String, List<Path>> _cache = {};

  @override
  void paint(Canvas canvas, Size size) {
    final paths = _cache.putIfAbsent(name, () => [for (final d in iconPaths[name]!) parseSvgPath(d)]);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.scale(size.width / 24);
    for (final p in paths) {
      canvas.drawPath(p, paint);
    }
  }

  @override
  bool shouldRepaint(_IconPainter old) => old.name != name || old.color != color || old.stroke != stroke;
}

/// Разбор строки пути SVG: M L H V C S Q A Z, прописные и строчные.
Path parseSvgPath(String d) {
  final path = Path();
  var i = 0;
  var x = 0.0, y = 0.0, sx = 0.0, sy = 0.0, cx = 0.0, cy = 0.0;
  var cmd = '';
  var last = '';

  void skip() {
    while (i < d.length && ' ,\n\t'.contains(d[i])) {
      i++;
    }
  }

  double number() {
    skip();
    final start = i;
    if (i < d.length && (d[i] == '-' || d[i] == '+')) i++;
    var dot = false;
    while (i < d.length) {
      final c = d[i];
      if (c == '.') {
        if (dot) break;
        dot = true;
      } else if (c == 'e' || c == 'E') {
        i++;
        if (i < d.length && (d[i] == '-' || d[i] == '+')) i++;
        continue;
      } else if (c.compareTo('0') < 0 || c.compareTo('9') > 0) {
        break;
      }
      i++;
    }
    return double.parse(d.substring(start, i));
  }

  // Флаги дуги могут стоять слитно: "a1 1 0 01-1 1"
  bool flag() {
    skip();
    return d[i++] == '1';
  }

  while (true) {
    skip();
    if (i >= d.length) break;
    if (RegExp('[A-Za-z]').hasMatch(d[i])) {
      cmd = d[i++];
    }
    final rel = cmd == cmd.toLowerCase();
    final ox = rel ? x : 0.0, oy = rel ? y : 0.0;
    switch (cmd.toUpperCase()) {
      case 'M':
        x = ox + number();
        y = oy + number();
        path.moveTo(x, y);
        sx = x;
        sy = y;
        cmd = rel ? 'l' : 'L';
        last = 'M';
        continue;
      case 'L':
        x = ox + number();
        y = oy + number();
        path.lineTo(x, y);
      case 'H':
        x = ox + number();
        path.lineTo(x, y);
      case 'V':
        y = oy + number();
        path.lineTo(x, y);
      case 'C':
        final x1 = ox + number(), y1 = oy + number();
        cx = ox + number();
        cy = oy + number();
        x = ox + number();
        y = oy + number();
        path.cubicTo(x1, y1, cx, cy, x, y);
      case 'S':
        final smooth = last == 'C' || last == 'S';
        final x1 = smooth ? 2 * x - cx : x, y1 = smooth ? 2 * y - cy : y;
        cx = ox + number();
        cy = oy + number();
        x = ox + number();
        y = oy + number();
        path.cubicTo(x1, y1, cx, cy, x, y);
      case 'Q':
        cx = ox + number();
        cy = oy + number();
        x = ox + number();
        y = oy + number();
        path.quadraticBezierTo(cx, cy, x, y);
      case 'A':
        final rx = number(), ry = number(), rot = number();
        final large = flag(), sweep = flag();
        x = ox + number();
        y = oy + number();
        path.arcToPoint(Offset(x, y), radius: Radius.elliptical(rx, ry), rotation: rot, largeArc: large, clockwise: sweep);
      case 'Z':
        path.close();
        x = sx;
        y = sy;
      default:
        throw FormatException('Неизвестная команда пути $cmd');
    }
    last = cmd.toUpperCase();
  }
  return path;
}
