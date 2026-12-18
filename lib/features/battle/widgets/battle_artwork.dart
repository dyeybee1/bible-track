import 'package:flutter/material.dart';

import '../theme/battle_theme.dart';

enum BattleHand { rock, paper, scissors }

/// Native paths transcribed from the approved screen 06 inline SVGs.
class BattleHandIllustration extends StatelessWidget {
  const BattleHandIllustration({super.key, required this.hand, this.size = 40});
  final BattleHand hand;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: CustomPaint(
          painter: _HandPainter(hand, p.primary, p.surfaceCard),
        ),
      ),
    );
  }
}

class _HandPainter extends CustomPainter {
  const _HandPainter(this.hand, this.stroke, this.fill);
  final BattleHand hand;
  final Color stroke;
  final Color fill;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 48, size.height / 48);
    final pen = Paint()
      ..color = stroke
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    void draw(Path path, {bool filled = false}) {
      if (filled) canvas.drawPath(path, Paint()..color = fill);
      canvas.drawPath(path, pen);
    }

    switch (hand) {
      case BattleHand.rock:
        draw(
          Path()..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(13, 16, 22, 19),
              const Radius.circular(7),
            ),
          ),
          filled: true,
        );
        draw(
          Path()
            ..moveTo(18, 16)
            ..lineTo(18, 13)
            ..arcToPoint(
              const Offset(23, 13),
              radius: const Radius.circular(2.5),
            )
            ..lineTo(23, 16)
            ..moveTo(23, 13)
            ..arcToPoint(
              const Offset(28, 13),
              radius: const Radius.circular(2.5),
            )
            ..lineTo(28, 16)
            ..moveTo(28, 14)
            ..arcToPoint(
              const Offset(33, 14),
              radius: const Radius.circular(2.5),
            )
            ..lineTo(33, 18),
        );
        draw(
          Path()
            ..moveTo(13, 24)
            ..lineTo(23, 24)
            ..arcToPoint(const Offset(23, 30), radius: const Radius.circular(3))
            ..lineTo(18, 30),
        );
      case BattleHand.paper:
        draw(
          Path()
            ..moveTo(16, 24)
            ..lineTo(16, 11)
            ..arcToPoint(const Offset(20, 11), radius: const Radius.circular(2))
            ..lineTo(20, 21)
            ..moveTo(20, 9)
            ..arcToPoint(const Offset(24, 9), radius: const Radius.circular(2))
            ..lineTo(24, 21)
            ..moveTo(24, 11)
            ..arcToPoint(const Offset(28, 11), radius: const Radius.circular(2))
            ..lineTo(28, 21)
            ..moveTo(28, 15)
            ..arcToPoint(const Offset(32, 15), radius: const Radius.circular(2))
            ..lineTo(32, 28)
            ..cubicTo(32, 35, 27.5, 39, 22, 39)
            ..lineTo(20, 39)
            ..cubicTo(15, 39, 11, 35.5, 11, 30)
            ..lineTo(11, 23)
            ..arcToPoint(const Offset(15, 23), radius: const Radius.circular(2))
            ..lineTo(15, 26),
          filled: true,
        );
      case BattleHand.scissors:
        draw(
          Path()
            ..moveTo(18, 24)
            ..lineTo(15, 10)
            ..arcToPoint(
              const Offset(19.2, 9),
              radius: const Radius.circular(2.2),
            )
            ..lineTo(23, 21)
            ..lineTo(26.8, 9)
            ..arcToPoint(
              const Offset(31, 10),
              radius: const Radius.circular(2.2),
            )
            ..lineTo(28, 24),
          filled: true,
        );
        draw(
          Path()..addRRect(
            RRect.fromRectAndRadius(
              const Rect.fromLTWH(16, 23, 16, 14),
              const Radius.circular(6),
            ),
          ),
          filled: true,
        );
        draw(
          Path()
            ..moveTo(26, 24)
            ..lineTo(31, 24),
        );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HandPainter oldDelegate) =>
      hand != oldDelegate.hand ||
      stroke != oldDelegate.stroke ||
      fill != oldDelegate.fill;
}

/// Battle-local simplified Stitch artwork. Application/launcher logos are intact.
class BattleMark extends StatelessWidget {
  const BattleMark({super.key, this.size = 40});
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = BattlePalette.of(context);
    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * .2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: p.primary,
          boxShadow: BattleTokens.shadowSm,
        ),
        child: CustomPaint(
          painter: _MarkPainter(p.onPrimary, p.primaryContainer),
        ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.pages, this.leaves);
  final Color pages;
  final Color leaves;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 32, size.height / 32);
    canvas.drawPath(
      Path()
        ..moveTo(16, 12)
        ..cubicTo(13, 9.5, 9.5, 9.5, 7, 10.5)
        ..lineTo(7, 22.5)
        ..cubicTo(9.5, 21.5, 13, 21.5, 16, 24)
        ..cubicTo(19, 21.5, 22.5, 21.5, 25, 22.5)
        ..lineTo(25, 10.5)
        ..cubicTo(22.5, 9.5, 19, 9.5, 16, 12)
        ..close(),
      Paint()..color = pages,
    );
    canvas.drawPath(
      Path()
        ..moveTo(16, 11.5)
        ..cubicTo(15.5, 8, 13, 6, 10.5, 6.5)
        ..cubicTo(11.5, 9, 13.5, 10.5, 16, 11.5)
        ..close()
        ..moveTo(16, 11.5)
        ..cubicTo(16.5, 8, 19, 6, 21.5, 6.5)
        ..cubicTo(20.5, 9, 18.5, 10.5, 16, 11.5)
        ..close(),
      Paint()..color = leaves,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) =>
      pages != oldDelegate.pages || leaves != oldDelegate.leaves;
}
