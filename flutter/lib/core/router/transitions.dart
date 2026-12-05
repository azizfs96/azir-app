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
      transitionsBuilder: (context, animation, secondaryAnimation, child) => SlideTransition(
        position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(
          CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic),
        ),
        child: child,
      ),
    );
