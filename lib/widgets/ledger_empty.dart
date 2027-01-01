import 'package:flutter/material.dart';
import 'material_ui.dart';

/// A miniature paper receipt, kept vector-based for all screen densities.
class LedgerEmpty extends StatelessWidget {
  const LedgerEmpty({super.key});
  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      const SizedBox(height: 32),
      const ExcludeSemantics(
        child: CustomPaint(size: Size(144, 112), painter: _ReceiptPainter()),
      ),
      const SizedBox(height: 16),
      Text(
        '暂无交易记录',
        style: Theme.of(context).textTheme.bodyLarge?.copyWith(color: muted),
      ),
      const SizedBox(height: 32),
    ],
  );
}

class _ReceiptPainter extends CustomPainter {
  const _ReceiptPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xffeee6ff);
    canvas.drawOval(const Rect.fromLTWH(10, 18, 124, 88), paint);
    canvas.save();
    canvas.translate(72, 56);
    canvas.rotate(-.16);
    final sheet = Path()
      ..moveTo(-32, -44)
      ..lineTo(32, -44)
      ..lineTo(32, 40);
    for (var i = 0; i < 4; i++) {
      sheet
        ..relativeLineTo(-8, -6)
        ..relativeLineTo(-8, 6);
    }
    sheet.close();
    canvas.drawPath(sheet, paint..color = Colors.white);
    canvas.drawPath(
      sheet,
      paint
        ..color = violet
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeJoin = StrokeJoin.round,
    );
    paint.strokeCap = StrokeCap.round;
    canvas.drawLine(
      const Offset(-18, -28),
      const Offset(-2, -28),
      paint..strokeWidth = 5,
    );
    for (final y in [-10.0, 2.0, 14.0]) {
      canvas.drawLine(
        Offset(-18, y),
        Offset(2, y),
        paint
          ..strokeWidth = 3
          ..color = const Color(0xffb997fa),
      );
      canvas.drawLine(Offset(12, y), Offset(18, y), paint);
    }
    canvas.restore();
    canvas.drawCircle(
      const Offset(105, 78),
      20,
      paint
        ..style = PaintingStyle.fill
        ..color = teal,
    );
    canvas.drawPath(
      Path()
        ..moveTo(98, 70)
        ..lineTo(105, 78)
        ..lineTo(112, 70)
        ..moveTo(105, 78)
        ..lineTo(105, 88)
        ..moveTo(99, 79)
        ..lineTo(111, 79)
        ..moveTo(99, 84)
        ..lineTo(111, 84),
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..color = const Color(0xff163631),
    );
    canvas.drawLine(
      const Offset(114, 21),
      const Offset(124, 21),
      paint..color = violet,
    );
    canvas.drawLine(const Offset(119, 16), const Offset(119, 26), paint);
  }

  @override
  bool shouldRepaint(_ReceiptPainter oldDelegate) => false;
}
