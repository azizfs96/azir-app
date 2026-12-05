import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Passed as `extra` when a screen is reached from the supermarket's bottom
/// tab bar: tabs switch in place, with no sideways slide. Every other way of
/// reaching the same route (a tap in a list, a deep link) keeps the platform
/// push transition.
const kTabSwitch = 'tab-switch';

Page<void> tabAwarePage(GoRouterState state, Widget child) => state.extra == kTabSwitch
    ? NoTransitionPage<void>(key: state.pageKey, child: child)
    : MaterialPage<void>(key: state.pageKey, child: child);

/// Rises from the bottom edge instead of sliding in from the side.
///
/// Used by a storefront opened FROM the stores map: the details card came up
/// from the bottom, so the store it leads to has to keep travelling the same
/// way. A sideways push there reads as a different place rather than the next
/// step. The map screen itself opens with no transition — see its route.
Page<void> bottomUpPage(GoRouterState state, Widget child) => CustomTransitionPage<void>(
      key: state.pageKey,
      child: child,
      transitionDuration: const Duration(milliseconds: 380),
      reverseTransitionDuration: const Duration(milliseconds: 300),
      transitionsBuilder: (context, animation, secondaryAnimation, child) =>
          _BottomUp(animation: animation, child: child),
    );

/// The rise itself.
///
/// A widget rather than a closure because `transitionsBuilder` runs once per
/// FRAME: building a `CurvedAnimation` there registered a status listener on
/// the route's animation on every frame, and only `dispose()` removes one, so
/// a 380 ms push left ~23 listeners behind for the life of that route. Here
/// the curve is built once and disposed, which also keeps `reverseCurve` —
/// the gentler easing on the way out — exactly as it was.
class _BottomUp extends StatefulWidget {
  const _BottomUp({required this.animation, required this.child});

  final Animation<double> animation;
  final Widget child;

  @override
  State<_BottomUp> createState() => _BottomUpState();
}

class _BottomUpState extends State<_BottomUp> {
  late CurvedAnimation _curve;
  late Animation<Offset> _offset;

  @override
  void initState() {
    super.initState();
    _build();
  }

  @override
  void didUpdateWidget(_BottomUp old) {
    super.didUpdateWidget(old);
    if (old.animation != widget.animation) {
      _curve.dispose();
      _build();
    }
  }

  void _build() {
    _curve = CurvedAnimation(
      parent: widget.animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    _offset = Tween(begin: const Offset(0, 1), end: Offset.zero).animate(_curve);
  }

  @override
  void dispose() {
    _curve.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SlideTransition(position: _offset, child: widget.child);
}
