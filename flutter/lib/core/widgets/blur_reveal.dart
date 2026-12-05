import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// ============================================================================
/// BLUR TO CLEAR — for a photo that has just arrived.
///
/// A decoded image used to replace its empty slot in one frame, which reads as
/// a pop. It now appears out of focus and sharpens, so the photo looks like it
/// is resolving rather than being swapped in.
///
/// This belongs to images and nothing else. The same effect over content that
/// was already on screen is decoration, and was rejected for exactly that
/// reason; here the soft first frame stands in for the detail that genuinely
/// is not there yet.
///
/// Opaque from the first frame: no fade, so nothing shows through to whatever
/// sits behind the slot. The filter is dropped the moment the photo is sharp —
/// a blur is a GPU pass per frame and a grid of thumbnails would keep paying
/// for it forever.
/// ============================================================================
class BlurReveal extends StatefulWidget {
  const BlurReveal({super.key, required this.child, this.sigma = 6, this.duration});

  final Widget child;

  /// How far out of focus the photo starts, in logical pixels of blur radius.
  final double sigma;

  final Duration? duration;

  /// A blur that reads the same on a 60-pt thumbnail and on a full-width
  /// banner: proportional to the slot, clamped so it is never a smudge and
  /// never invisible.
  static double sigmaFor(BoxConstraints slot) {
    final side = [slot.maxWidth, slot.maxHeight].where((v) => v.isFinite).fold<double>(double.infinity, (a, b) => b < a ? b : a);
    if (!side.isFinite) return 6;
    return (side / 11).clamp(3.0, 12.0);
  }

  @override
  State<BlurReveal> createState() => _BlurRevealState();
}

class _BlurRevealState extends State<BlurReveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: widget.duration ?? const Duration(milliseconds: 380),
  );

  @override
  void initState() {
    super.initState();
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (AppMotion.reduced(context)) return widget.child;

    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_c.value);
        if (t >= 1) return child!;
        final sigma = widget.sigma * (1 - t);
        return ImageFiltered(
          // `decal` keeps the blur inside the slot instead of smearing the
          // photo out over its neighbours in a grid.
          imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal),
          child: child,
        );
      },
    );
  }
}
