import 'package:material_ui/material_ui.dart';

/// 细线图标，24 × 24 的格子里画，线宽 1.6
enum LineIcons { back, forward, down, search, scan, plus, close, torch, check }

class LineIcon extends StatelessWidget {
  const LineIcon(
    this.icon, {
    super.key,
    this.size = 22,
    this.color,
    this.stroke = 1.6,
  });

  final LineIcons icon;
  final double size;
  final Color? color;
  final double stroke;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _IconPainter(
      icon,
      color ?? DefaultTextStyle.of(context).style.color ?? Colors.black,
      stroke,
    ),
  );
}

class _IconPainter extends CustomPainter {
  const _IconPainter(this.icon, this.color, this.stroke);

  final LineIcons icon;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 24;
    canvas.scale(k);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final p = Path();
    void line(List<double> v) {
      p.moveTo(v[0], v[1]);
      for (var i = 2; i < v.length; i += 2) {
        p.lineTo(v[i], v[i + 1]);
      }
    }

    switch (icon) {
      case LineIcons.back:
        line([15, 5, 8, 12, 15, 19]);
      case LineIcons.forward:
        line([9, 5, 16, 12, 9, 19]);
      case LineIcons.down:
        line([6, 9, 12, 15, 18, 9]);
      case LineIcons.search:
        p.addOval(Rect.fromCircle(center: const Offset(11, 11), radius: 6.5));
        line([20, 20, 15.7, 15.7]);
      case LineIcons.scan:
        const r = Radius.circular(1);
        p
          ..moveTo(4, 8)
          ..lineTo(4, 5)
          ..arcToPoint(const Offset(5, 4), radius: r)
          ..lineTo(8, 4)
          ..moveTo(16, 4)
          ..lineTo(19, 4)
          ..arcToPoint(const Offset(20, 5), radius: r)
          ..lineTo(20, 8)
          ..moveTo(20, 16)
          ..lineTo(20, 19)
          ..arcToPoint(const Offset(19, 20), radius: r)
          ..lineTo(16, 20)
          ..moveTo(8, 20)
          ..lineTo(5, 20)
          ..arcToPoint(const Offset(4, 19), radius: r)
          ..lineTo(4, 16);
        line([7, 12, 17, 12]);
      case LineIcons.plus:
        line([12, 5, 12, 19]);
        line([5, 12, 19, 12]);
      case LineIcons.close:
        line([6, 6, 18, 18]);
        line([18, 6, 6, 18]);
      case LineIcons.torch:
        line([13, 3, 6, 13, 12, 13, 11, 21, 18, 11, 12, 11, 13, 3]);
      case LineIcons.check:
        line([5, 12.5, 9.5, 17, 19, 7.5]);
    }
    canvas.drawPath(p, paint);
  }

  @override
  bool shouldRepaint(_IconPainter old) =>
      old.icon != icon || old.color != color || old.stroke != stroke;
}
