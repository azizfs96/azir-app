import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// ============================================================================
/// BLUR TO CLEAR — the screen arrives out of focus and resolves, all at once.
///
/// One filter over the whole page, never one per card. Per-element blurs were
/// tried first and the owner rejected them on sight: each element resolved on
/// its own schedule, so the screen looked like several unrelated animations
/// instead of one page coming into focus.
///
/// The page is held out of focus until it has something real to show
/// ([ready]), then clears. [maxHold] stops a slow network from leaving the
/// customer staring at a blur: past it the page clears regardless and the
/// screen's own loading state shows through, sharp.
///
/// Two things keep it cheap. The filter is dropped entirely once the child is
/// sharp — a blur is a full GPU pass per frame and there is no reason to keep
/// paying for it after the animation. And the whole effect is skipped when
/// the platform asks for reduced motion, which is exactly what a blur means.
/// ============================================================================
class BlurIn extends StatefulWidget {
  const BlurIn({
    super.key,
    required this.child,
    this.ready = true,
    this.duration = const Duration(milliseconds: 520),
    this.maxHold = const Duration(milliseconds: 900),
    this.sigma = 10,
  });

  final Widget child;

  /// False while the page is still waiting for what it is going to show.
  final bool ready;

  final Duration duration;

  /// The longest the page is held out of focus waiting for [ready].
  final Duration maxHold;

  /// How far out of focus it starts, in logical pixels of blur radius.
  final double sigma;

  @override
  State<BlurIn> createState() => _BlurInState();
}

class _BlurInState extends State<BlurIn> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.duration);
  Timer? _bail;

  @override
  void initState() {
    super.initState();
    if (widget.ready) {
      _c.forward();
    } else {
      _bail = Timer(widget.maxHold, _clear);
    }
  }

  @override
  void didUpdateWidget(BlurIn old) {
    super.didUpdateWidget(old);
    if (widget.ready && !old.ready) _clear();
  }

  void _clear() {
    _bail?.cancel();
    if (mounted && !_c.isAnimating && _c.value == 0) _c.forward();
  }

  @override
  void dispose() {
    _bail?.cancel();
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
            // `clamp`, not `decal`: this covers the whole page, and decal
            // would fade the screen's own edges into transparency.
            imageFilter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
            child: child,
          ),
        );
      },
    );
  }
}
