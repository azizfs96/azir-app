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
