import 'package:flutter/material.dart';

import '../core/phone_model.dart';

/// The cursor drawn on the agent's screenshots: a black arrow with a white edge (readable on any
/// screen), and a ring where it acts.
class GhostCursor extends StatelessWidget {
  const GhostCursor({super.key, this.size = 22, this.showsRing = true});
  final double size;
  final bool showsRing;

  @override
  Widget build(BuildContext context) => SizedBox(width: size * 2, height: size * 2, child: CustomPaint(painter: _CursorPainter(showsRing: showsRing)));
}

class _CursorPainter extends CustomPainter {
  const _CursorPainter({required this.showsRing});
  final bool showsRing;

  @override
  void paint(Canvas canvas, Size size) {
    // The tip of the arrow is the centre of the box, so the box can be centred on the point.
    final tip = Offset(size.width / 2, size.height / 2);
    final unit = size.width / 2;
    if (showsRing) {
      canvas.drawCircle(tip, unit * 0.55, Paint()..color = const Color(0x55000000));
      canvas.drawCircle(tip, unit * 0.55, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = Colors.white);
    }
    final arrow = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(tip.dx, tip.dy + unit * 0.9)
      ..lineTo(tip.dx + unit * 0.24, tip.dy + unit * 0.68)
      ..lineTo(tip.dx + unit * 0.42, tip.dy + unit * 1.0)
      ..lineTo(tip.dx + unit * 0.56, tip.dy + unit * 0.93)
      ..lineTo(tip.dx + unit * 0.38, tip.dy + unit * 0.62)
      ..lineTo(tip.dx + unit * 0.68, tip.dy + unit * 0.62)
      ..close();
    canvas.drawPath(arrow, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeJoin = StrokeJoin.round
      ..color = Colors.white);
    canvas.drawPath(arrow, Paint()..color = Colors.black);
  }

  @override
  bool shouldRepaint(_CursorPainter oldDelegate) => oldDelegate.showsRing != showsRing;
}

/// A screenshot with the cursor gliding from [from] (the previous point) to this slide's point.
/// With no point on this slide, the cursor stays where it was (or isn't shown).
class ScreenPicture extends StatelessWidget {
  const ScreenPicture({super.key, required this.slide, this.from, this.duration = const Duration(milliseconds: 700)});
  final Slide slide;
  final Offset? from;
  final Duration duration;

  @override
  Widget build(BuildContext context) {
    final frame = slide.frame;
    final pointer = slide.pointer;
    final to = pointer == null ? from : Offset(pointer.x, pointer.y);
    return AspectRatio(
      aspectRatio: frame.width / frame.height,
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: Image.memory(frame.image, fit: BoxFit.fill, gaplessPlayback: true, filterQuality: FilterQuality.medium),
              ),
            ),
            if (to != null)
              TweenAnimationBuilder<Offset>(
                key: ValueKey('${slide.frame.id}-${pointer?.id}'),
                tween: Tween(begin: from ?? to, end: to),
                duration: duration,
                curve: Curves.easeInOutCubic,
                builder: (context, point, child) => Positioned(left: point.dx * box.maxWidth - 22, top: point.dy * box.maxHeight - 22, child: child!),
                child: GhostCursor(showsRing: pointer != null),
              ),
          ],
        ),
      ),
    );
  }
}

/// Where the cursor was before this slide: the nearest earlier slide with a point.
Offset? pointBefore(List<Slide> slides, int index) {
  for (var at = index - 1; at >= 0; at -= 1) {
    final pointer = slides[at].pointer;
    if (pointer != null) return Offset(pointer.x, pointer.y);
  }
  return null;
}
