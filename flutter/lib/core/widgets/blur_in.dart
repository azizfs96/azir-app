import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// ============================================================================
/// BLUR TO CLEAR — content arrives out of focus and resolves.
///
/// Used where a card appears because its data has just landed: instead of
/// snapping into place, it comes in slightly blurred and dim and settles into
/// focus. A short stagger down a list reads as the screen coming into focus
/// row by row rather than as several separate animations.
///
/// Two things keep it cheap. The filter is dropped entirely once the child is
/// sharp — a blur is a full GPU pass and there is no reason to keep paying for
/// it after the animation. And it never runs when the platform asks for
/// reduced motion, where a blur is exactly the kind of effect that is meant.
/// ============================================================================
class BlurIn extends StatefulWidget {
  const BlurIn({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 520),
    this.delay = Duration.zero,
    this.sigma = 10,
  });

  final Widget child;
  final Duration duration;

  /// How long to wait before starting — the stagger down a list.
  final Duration delay;

  /// How far out of focus it starts, in logical pixels of blur radius.
  final double sigma;

  @override
  State<BlurIn> createState() => _BlurInState();
}

class _BlurInState extends State<BlurIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  Timer? _start;

  @override
  void initState() {
    super.initState();
    if (widget.delay == Duration.zero) {
      _c.forward();
    } else {
      _start = Timer(widget.delay, () {
        if (mounted) _c.forward();
      });
    }
  }

  @override
  void dispose() {
    _start?.cancel();
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return widget.child;

    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_c.value);
        // Sharp: hand the child back untouched so the blur costs nothing for
        // the rest of the screen's life.
        if (t >= 1) return child!;
        final sigma = widget.sigma * (1 - t);
        return Opacity(
          opacity: 0.25 + 0.75 * t,
          child: ImageFiltered(
            // `decal` keeps the blur from smearing the edges of the card
            // outwards into its neighbours.
            imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma, tileMode: TileMode.decal),
            child: child,
          ),
        );
      },
    );
  }
}
