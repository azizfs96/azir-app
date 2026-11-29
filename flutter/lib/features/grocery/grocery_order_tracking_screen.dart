import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart' show LatLng;
import 'package:url_launcher/url_launcher.dart';

import '../../core/haptics.dart';
import '../../core/localization/strings.dart';
import '../../core/theme/app_theme.dart';
import '../menu/delivery_tracking_card.dart';
import '../menu/order_repository.dart';
import '../menu/reorder_action.dart';
import '../stores/data/store_repository.dart';
import 'grocery_theme.dart';
import 'grocery_widgets.dart';

/// ============================================================================
/// SUPERMARKET ORDER TRACKING — the owner's Figma frames "Order Tracking –
/// 1 Preparing / 2 On the Way / 3 Delivered".
///
/// A white hero card (status pill, time pill, illustration, headline, three
/// stat tiles), a three-step status card, the driver card while on the road,
/// the cash-on-delivery card, and the delivery details. Restaurants and
/// salons keep their own tracker; this one is only ever shown for a
/// supermarket order (OrderStatusScreen decides by the order's store type).
///
/// The status is the server's; the parent screen refetches and passes the
/// order in. Live driver data comes from the same /orders/{id}/tracking
/// endpoint the restaurant tracker uses, polled only while out for delivery.
/// ============================================================================
class GroceryOrderTrackingScreen extends ConsumerStatefulWidget {
  const GroceryOrderTrackingScreen({
    super.key,
    required this.order,
    required this.onRefresh,
    required this.onCancel,
  });

  final OrderResult order;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onCancel;

  @override
  ConsumerState<GroceryOrderTrackingScreen> createState() => _GroceryOrderTrackingScreenState();
}

/// The three stages the design draws. 'placed' is stage 0 before preparation
/// has begun (its own headline); accepted/ready from a legacy row fold into it.
int _stageOf(String status) => switch (status) {
      'placed' || 'accepted' || 'preparing' || 'ready' => 0,
      'out_for_delivery' => 1,
      'completed' => 2,
      _ => -1,
    };

class _GroceryOrderTrackingScreenState extends ConsumerState<GroceryOrderTrackingScreen> {
  Timer? _poll;
  bool _itemsOpen = false;
  bool _cancelling = false;

  bool get _moving => widget.order.status == 'out_for_delivery';

  @override
  void initState() {
    super.initState();
    _syncPolling();
  }

  @override
  void didUpdateWidget(covariant GroceryOrderTrackingScreen old) {
    super.didUpdateWidget(old);
    if ((old.order.status == 'out_for_delivery') != _moving) _syncPolling();
  }

  void _syncPolling() {
    _poll?.cancel();
    _poll = null;
    if (_moving) {
      _poll = Timer.periodic(const Duration(seconds: 5), (_) => ref.invalidate(orderTrackingProvider(widget.order.id)));
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  Future<void> _help(Strings s) async {
    final token = widget.order.storeToken;
    final phone = token == null ? null : ref.read(storefrontProvider(token)).value?.phone;
    AppHaptics.tick();
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: Gr.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.trackingHelpTitle, style: Gr.text(18, weight: 800)),
              const SizedBox(height: 4),
              Text(s.orderReference(widget.order.reference), style: Gr.text(13, color: Gr.ink3)),
              const SizedBox(height: 14),
              if (phone != null && phone.isNotEmpty)
                _SheetAction(icon: Icons.call_rounded, label: s.callStore, onTap: () {
                  Navigator.of(ctx).pop();
                  launchUrl(Uri(scheme: 'tel', path: phone));
                }),
              if (widget.order.status == 'placed')
                _SheetAction(icon: Icons.close_rounded, label: s.cancelOrder, danger: true, onTap: () {
                  Navigator.of(ctx).pop();
                  _cancel();
                }),
              if ((phone == null || phone.isEmpty) && widget.order.status != 'placed')
                Text(s.groceryWaitingHint, style: Gr.text(13, color: Gr.ink2)),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _cancel() async {
    if (_cancelling) return;
    setState(() => _cancelling = true);
    try {
      await widget.onCancel();
    } finally {
      if (mounted) setState(() => _cancelling = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final order = widget.order;
    final stage = _stageOf(order.status);
    final tracking = (stage == 1 || order.driverName != null) ? ref.watch(orderTrackingProvider(order.id)).value : null;
    final top = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: Gr.bg,
      body: RefreshIndicator(
        color: Gr.primary,
        backgroundColor: Gr.surface,
        onRefresh: widget.onRefresh,
        child: ListView(
          padding: EdgeInsets.fromLTRB(16, top + 6, 16, 48),
          children: [
            _Header(order: order, s: s, onHelp: () => _help(s)),
            const SizedBox(height: 16),
            _Hero(order: order, stage: stage, tracking: tracking, s: s),
            const SizedBox(height: 16),
            _StatusCard(order: order, stage: stage, tracking: tracking, s: s),
            if (stage == 1 && (tracking?.hasDriver == true || order.driverName != null)) ...[
              const SizedBox(height: 16),
              _DriverCard(order: order, tracking: tracking, s: s),
            ],
            const SizedBox(height: 16),
            _PaymentCard(order: order, stage: stage, s: s),
            const SizedBox(height: 16),
            _DetailsCard(
              order: order,
              s: s,
              itemsOpen: _itemsOpen,
              onToggleItems: () => setState(() => _itemsOpen = !_itemsOpen),
            ),
            if (order.status == 'completed' && order.storeToken != null) ...[
              const SizedBox(height: 16),
              _WideButton(
                label: s.orderAgain,
                icon: Icons.replay_rounded,
                onTap: () => reorderAndOpenCart(context, ref, order, s),
              ),
            ],
            if (order.status == 'placed') ...[
              const SizedBox(height: 16),
              _WideButton(
                key: const ValueKey('grocery-cancel-order'),
                label: s.cancelOrder,
                icon: Icons.close_rounded,
                outlined: true,
                danger: true,
                loading: _cancelling,
                onTap: _cancel,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Time helpers
// ---------------------------------------------------------------------------

/// "4:05 م" / "4:05 PM".
String _clock(DateTime dt, Strings s) {
  final l = dt.toLocal();
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  final m = l.minute.toString().padLeft(2, '0');
  final suffix = s.isArabic ? (l.hour < 12 ? 'ص' : 'م') : (l.hour < 12 ? 'AM' : 'PM');
  return '$h:$m $suffix';
}

/// "اليوم 4:02 م" / "أمس 9:10 ص" / "12/3 4:02 م".
String _when(DateTime dt, Strings s) {
  final l = dt.toLocal();
  final now = DateTime.now();
  final day = DateTime(l.year, l.month, l.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = today.difference(day).inDays;
  final label = diff == 0 ? s.today : (diff == 1 ? s.yesterday : '${l.day}/${l.month}');
  return '$label ${_clock(l, s)}';
}

// ---------------------------------------------------------------------------
// Header
// ---------------------------------------------------------------------------

class _Header extends StatelessWidget {
  const _Header({required this.order, required this.s, required this.onHelp});

  final OrderResult order;
  final Strings s;
  final VoidCallback onHelp;

  @override
  Widget build(BuildContext context) {
    final placed = order.createdAt;
    return Row(
      children: [
        GrCircleButton(
          icon: 'back',
          flipForRtl: true,
          onTap: () => context.canPop() ? context.pop() : context.go('/orders'),
        ),
        Expanded(
          child: Column(
            children: [
              Text(s.trackOrder, maxLines: 1, overflow: TextOverflow.ellipsis, style: Gr.text(17, weight: 700)),
              const SizedBox(height: 2),
              Text(
                placed == null ? s.orderReference(order.reference) : s.trackingOrderLine(order.reference, _when(placed, s)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Gr.text(12, color: Gr.ink3),
              ),
            ],
          ),
        ),
        Semantics(
          button: true,
          label: s.trackingHelp,
          child: GestureDetector(
            onTap: onHelp,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: Gr.surface, shape: BoxShape.circle, boxShadow: Gr.pillShadow),
              child: const Icon(Icons.help_outline_rounded, size: 20, color: Gr.ink),
            ),
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Hero
// ---------------------------------------------------------------------------

class _Hero extends StatelessWidget {
  const _Hero({required this.order, required this.stage, required this.tracking, required this.s});

  final OrderResult order;
  final int stage;
  final OrderTracking? tracking;
  final Strings s;

  String get _asset => switch (stage) {
        1 => 'assets/images/grocery/tracking_on_the_way.jpg',
        2 => 'assets/images/grocery/tracking_delivered.jpg',
        _ => 'assets/images/grocery/tracking_preparing.jpg',
      };

  @override
  Widget build(BuildContext context) {
    final status = order.status;
    final terminalBad = status == 'cancelled' || status == 'rejected';
    final placed = status == 'placed';

    final pillText = switch (stage) {
      0 => placed ? s.groceryStatusPlaced : s.groceryStatusPreparing,
      1 => s.groceryStatusOutForDelivery,
      2 => s.trackingStepDelivered,
      _ => status == 'rejected' ? s.orderStatusRejected : s.orderStatusCancelled,
    };
    final pillIcon = switch (stage) {
      1 => Icons.local_shipping_outlined,
      2 => Icons.check_rounded,
      -1 => Icons.close_rounded,
      _ => Icons.shopping_bag_outlined,
    };
    final stamp = switch (stage) {
      1 => order.outForDeliveryAt,
      2 => order.completedAt,
      _ => order.acceptedAt ?? order.createdAt,
    };
    final title = switch (stage) {
      0 => placed ? s.trackingPlacedTitle : s.trackingPreparingTitle,
      1 => s.trackingOnTheWayTitle,
      2 => s.trackingDeliveredTitle,
      _ => status == 'rejected' ? s.trackingRejectedTitle : s.trackingCancelledTitle,
    };
    final hint = switch (stage) {
      0 => placed ? s.trackingPlacedHint : s.trackingPreparingHint,
      1 => order.isCashOnDelivery ? s.trackingOnTheWayHintCash : s.trackingOnTheWayHint,
      2 => s.trackingDeliveredHint,
      _ => s.trackingCancelledHint,
    };

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: Gr.surface, borderRadius: BorderRadius.circular(28), boxShadow: Gr.cardShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: _Pill(
                  text: pillText,
                  icon: pillIcon,
                  color: terminalBad ? Gr.surface2 : Gr.lime,
                  textColor: terminalBad ? Gr.ink2 : Gr.onLime,
                ),
              ),
              const SizedBox(width: 8),
              if (stamp != null) _Pill(text: _clock(stamp, s), icon: Icons.access_time_rounded, color: Gr.bg, textColor: Gr.ink),
            ],
          ),
          const SizedBox(height: 12),
          _Illustration(asset: _asset, stage: stage, dimmed: terminalBad),
          const SizedBox(height: 12),
          Text(title, textAlign: TextAlign.center, style: Gr.text(24, weight: 800, color: terminalBad ? Gr.ink : Gr.primary, height: 1.25)),
          const SizedBox(height: 6),
          Text(hint, textAlign: TextAlign.center, style: Gr.text(13, color: Gr.ink3, height: 1.4)),
          // The progress bar only once preparation has actually started.
          if (stage == 0 && !placed && !terminalBad) ...[
            const SizedBox(height: 14),
            _PreparingProgress(order: order, placed: placed, s: s),
          ],
          if (!terminalBad) ...[
            const SizedBox(height: 12),
            _Stats(order: order, stage: stage, tracking: tracking, s: s),
          ],
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.text, required this.icon, required this.color, required this.textColor});

  final String text;
  final IconData icon;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(Gr.pill)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: textColor),
          const SizedBox(width: 6),
          Flexible(child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: Gr.text(13, weight: 700, color: textColor))),
        ],
      ),
    );
  }
}

/// The 330×240 picture on the pale canvas, with the design's small flourishes:
/// sparkles while preparing, speed lines on the road, confetti when delivered.
class _Illustration extends StatelessWidget {
  const _Illustration({required this.asset, required this.stage, required this.dimmed});

  final String asset;
  final int stage;
  final bool dimmed;

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 330 / 240,
      child: Container(
        decoration: BoxDecoration(color: Gr.bg, borderRadius: BorderRadius.circular(20)),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            Opacity(
              opacity: dimmed ? 0.45 : 1,
              child: Image.asset(asset, fit: BoxFit.cover, errorBuilder: (_, _, _) => const SizedBox.shrink()),
            ),
            if (!dimmed) CustomPaint(painter: _FlourishPainter(stage)),
          ],
        ),
      ),
    );
  }
}

class _FlourishPainter extends CustomPainter {
  const _FlourishPainter(this.stage);

  final int stage;

  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 330;
    final sy = size.height / 240;
    final lime = Paint()..color = Gr.lime;
    final green = Paint()..color = Gr.primary;
    final greenSoft = Paint()..color = Gr.primary.withValues(alpha: 0.25);

    if (stage == 0) {
      // Four-point sparkles (positions from the Figma frame, relative to the picture).
      for (final (x, y, r, p) in <(double, double, double, Paint)>[
        (22, 18, 8, lime), (54, 76, 5, lime), (286, 14, 7, green), (310, 98, 9, lime), (36, 158, 6, green), (278, 162, 5, lime),
      ]) {
        _star(canvas, Offset(x * sx, y * sy), r * sx, p);
      }
    } else if (stage == 1) {
      for (final (x, y, w, p) in <(double, double, double, Paint)>[(280, 60, 26, lime), (270, 80, 40, greenSoft), (286, 100, 22, lime)]) {
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x * sx, y * sy, w * sx, 5 * sy), const Radius.circular(3)), p);
      }
    } else if (stage == 2) {
      for (final (x, y, w, h, a, p) in <(double, double, double, double, double, Paint)>[
        (10, 8, 8, 8, 0.3, lime), (42, 60, 11, 8, -0.4, green), (280, 13, 10, 10, 0.2, lime), (250, 78, 7, 7, 0.6, green),
        (26, 121, 8, 11, -0.2, green), (297, 140, 11, 7, 0.5, lime), (90, 0, 8, 8, 0.1, green), (217, 0, 9, 10, -0.5, lime),
        (0, 88, 11, 6, 0.4, lime), (320, 64, 8, 8, -0.3, green),
      ]) {
        canvas.save();
        canvas.translate(x * sx, y * sy);
        canvas.rotate(a);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w * sx, h * sy), const Radius.circular(2)), p);
        canvas.restore();
      }
    }
  }

  void _star(Canvas canvas, Offset c, double r, Paint p) {
    final path = Path();
    for (var i = 0; i < 8; i++) {
      final radius = i.isEven ? r : r * 0.35;
      final a = i * math.pi / 4 - math.pi / 2;
      final pt = Offset(c.dx + math.cos(a) * radius, c.dy + math.sin(a) * radius);
      if (i == 0) {
        path.moveTo(pt.dx, pt.dy);
      } else {
        path.lineTo(pt.dx, pt.dy);
      }
    }
    path.close();
    canvas.drawPath(path, p);
  }

  @override
  bool shouldRepaint(covariant _FlourishPainter old) => old.stage != stage;
}

/// "تم تجهيز … · 67%" — the store does not report per-item picking, so the bar
/// follows the elapsed share of the store's own prep estimate (never claiming
/// completion before the status says so).
class _PreparingProgress extends StatelessWidget {
  const _PreparingProgress({required this.order, required this.placed, required this.s});

  final OrderResult order;
  final bool placed;
  final Strings s;

  @override
  Widget build(BuildContext context) {
    double fraction = 0.05;
    if (!placed) {
      final start = order.acceptedAt ?? order.createdAt;
      final expected = Duration(minutes: order.prepMinutes ?? 30);
      if (start != null && expected.inMinutes > 0) {
        final elapsed = DateTime.now().difference(start.toLocal());
        fraction = (elapsed.inSeconds / expected.inSeconds).clamp(0.08, 0.9);
      } else {
        fraction = 0.3;
      }
    }
    final count = order.items.fold<int>(0, (n, l) => n + l.quantity);
    final pct = (fraction * 100).round();

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(color: Gr.bg, borderRadius: BorderRadius.circular(16)),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(placed ? s.trackingProgressWaiting : s.trackingProgressPreparing(count), style: Gr.text(12, weight: 600)),
              ),
              Text('$pct%', style: Gr.text(13, weight: 800, color: Gr.primary)),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (_, c) {
              final w = c.maxWidth;
              final filled = w * fraction;
              return SizedBox(
                height: 14,
                child: Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: [
                    Container(height: 8, decoration: BoxDecoration(color: Gr.ink3.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(4))),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 600),
                      curve: Curves.easeOut,
                      height: 8,
                      width: filled,
                      decoration: BoxDecoration(color: Gr.primary, borderRadius: BorderRadius.circular(4)),
                    ),
                    PositionedDirectional(
                      start: (filled - 7).clamp(0, w - 14),
                      child: Container(
                        width: 14,
                        height: 14,
                        decoration: BoxDecoration(color: Gr.lime, shape: BoxShape.circle, border: Border.all(color: Gr.primary, width: 3)),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Stats extends StatelessWidget {
  const _Stats({required this.order, required this.stage, required this.tracking, required this.s});

  final OrderResult order;
  final int stage;
  final OrderTracking? tracking;
  final Strings s;

  @override
  Widget build(BuildContext context) {
    final count = order.items.fold<int>(0, (n, l) => n + l.quantity);
    final amount = order.total.toStringAsFixed(2);
    final amountLabel = order.isCashOnDelivery ? (stage == 0 ? s.trackingStatSarOnDelivery : s.trackingStatSarCash) : s.sar;

    final tiles = <(String, String)>[];
    tiles.add((amount, amountLabel));
    switch (stage) {
      case 1:
        final eta = tracking?.etaMinutes;
        final arrival = eta == null ? null : DateTime.now().add(Duration(minutes: eta));
        tiles.add((arrival == null ? '—' : _clock(arrival, s), s.trackingStatArrival));
        tiles.add((eta == null ? '—' : s.minutesShort(eta), s.trackingStatApprox));
      case 2:
        tiles.add(('$count', s.trackingStatItems));
        final start = order.createdAt;
        final end = order.completedAt;
        final mins = start != null && end != null ? end.difference(start).inMinutes : null;
        tiles.add((mins == null || mins <= 0 ? '—' : s.minutesShort(mins), s.trackingStatDuration));
      default:
        tiles.add(('$count', s.trackingStatItems));
        final p = order.prepMinutes;
        tiles.add((p == null ? '—' : s.minutesRange(p, p + 10), s.trackingStatExpected));
    }

    return Row(
      children: [
        for (var i = 0; i < tiles.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
              decoration: BoxDecoration(color: Gr.bg, borderRadius: BorderRadius.circular(16)),
              child: Column(
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(tiles[i].$1, maxLines: 1, style: Gr.text(17, weight: 800, color: Gr.primary)),
                  ),
                  Text(tiles[i].$2, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center, style: Gr.text(11, color: Gr.ink3)),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Status steps
// ---------------------------------------------------------------------------

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.order, required this.stage, required this.tracking, required this.s});

  final OrderResult order;
  final int stage;
  final OrderTracking? tracking;
  final Strings s;

  @override
  Widget build(BuildContext context) {
    final labels = [s.groceryStatusPreparing, s.groceryStatusOutForDelivery, s.trackingStepDelivered];
    final icons = [Icons.shopping_bag_outlined, Icons.local_shipping_outlined, Icons.home_outlined];

    String timeFor(int i) {
      final dt = switch (i) {
        0 => order.acceptedAt ?? order.createdAt,
        1 => order.outForDeliveryAt,
        _ => order.completedAt,
      };
      if (dt != null) return _clock(dt, s);
      // A projected arrival while the driver is on the road.
      if (i == 2 && stage == 1 && tracking?.etaMinutes != null) {
        return '~${_clock(DateTime.now().add(Duration(minutes: tracking!.etaMinutes!)), s)}';
      }
      return '—';
    }

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: Gr.surface, borderRadius: BorderRadius.circular(24), boxShadow: Gr.cardShadow),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(s.trackingStatusTitle, style: Gr.text(15, weight: 700))),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(color: Gr.bg, borderRadius: BorderRadius.circular(Gr.pill)),
                child: Text(s.trackingStageOf(stage < 0 ? 0 : stage + 1, 3), style: Gr.text(11, weight: 600, color: Gr.ink3)),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22),
            child: Row(
              children: [
                for (var i = 0; i < 3; i++) ...[
                  if (i > 0)
                    Expanded(
                      child: Container(
                        height: 3,
                        margin: const EdgeInsets.symmetric(horizontal: 6),
                        decoration: BoxDecoration(
                          color: i <= stage ? Gr.primary : Gr.ink3.withValues(alpha: 0.25),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                  // Once delivered every step is simply done (the design draws
                  // three dark checks); before that the current step glows.
                  _StepDot(
                    icon: icons[i],
                    state: i < stage || stage == 2 ? _StepState.done : (i == stage ? _StepState.active : _StepState.pending),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (var i = 0; i < 3; i++)
                Expanded(
                  child: Column(
                    children: [
                      Text(
                        labels[i],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Gr.text(13, weight: 700, color: i == stage && stage != 2 ? Gr.primary : (i <= stage ? Gr.ink : Gr.ink3)),
                      ),
                      const SizedBox(height: 2),
                      Text(timeFor(i), style: Gr.text(11, color: Gr.ink3)),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

enum _StepState { done, active, pending }

class _StepDot extends StatefulWidget {
  const _StepDot({required this.icon, required this.state});

  final IconData icon;
  final _StepState state;

  @override
  State<_StepDot> createState() => _StepDotState();
}

/// The current step is alive: a soft lime ring keeps expanding and fading out
/// of it (and the dot breathes), so the card reads "in progress" rather than
/// a static colour. Done and pending steps stay still. Respects reduced motion.
class _StepDotState extends State<_StepDot> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant _StepDot old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state) _sync();
  }

  void _sync() {
    if (widget.state == _StepState.active) {
      _c.repeat();
    } else {
      _c.stop();
      _c.value = 0;
    }
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (widget.state) {
      _StepState.done => (Gr.primary, Gr.lime),
      _StepState.active => (Gr.lime, Gr.primary),
      _StepState.pending => (Gr.bg, Gr.ink3),
    };
    final icon = Icon(widget.state == _StepState.done ? Icons.check_rounded : widget.icon, size: 20, color: fg);
    final dot = Container(width: 44, height: 44, decoration: BoxDecoration(color: bg, shape: BoxShape.circle), child: icon);

    if (widget.state != _StepState.active) return dot;

    final still = AppMotion.reduced(context);
    return SizedBox(
      width: 44,
      height: 44,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.center,
        children: [
          // The resting halo from the design.
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(color: Gr.lime.withValues(alpha: 0.35), shape: BoxShape.circle),
          ),
          if (!still)
            AnimatedBuilder(
              animation: _c,
              builder: (_, _) {
                final t = Curves.easeOut.transform(_c.value);
                return Container(
                  width: 56 + 30 * t,
                  height: 56 + 30 * t,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: Gr.lime.withValues(alpha: (1 - t) * 0.9), width: 2.5),
                  ),
                );
              },
            ),
          if (still)
            dot
          else
            AnimatedBuilder(
              animation: _c,
              builder: (_, child) => Transform.scale(scale: 1 + 0.04 * math.sin(_c.value * 2 * math.pi), child: child),
              child: dot,
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Driver
// ---------------------------------------------------------------------------

class _DriverCard extends StatelessWidget {
  const _DriverCard({required this.order, required this.tracking, required this.s});

  final OrderResult order;
  final OrderTracking? tracking;
  final Strings s;

  @override
  Widget build(BuildContext context) {
    final name = tracking?.driverName ?? order.driverName ?? '';
    final phone = tracking?.driverPhone ?? order.driverPhone;
    final vehicle = tracking?.driverVehicle;
    final initial = name.trim().isEmpty ? '؟' : name.trim().characters.first;

    final driverPoint = tracking?.hasDriverPosition == true ? LatLng(tracking!.driverLat!, tracking!.driverLng!) : null;
    final dest = tracking?.destLat != null && tracking?.destLng != null ? LatLng(tracking!.destLat!, tracking!.destLng!) : null;
    final origin = tracking?.originLat != null && tracking?.originLng != null ? LatLng(tracking!.originLat!, tracking!.originLng!) : null;
    final points = [driverPoint ?? origin, dest].whereType<LatLng>().toList();

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: Gr.surface, borderRadius: BorderRadius.circular(24), boxShadow: Gr.cardShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                decoration: const BoxDecoration(color: Gr.lime, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: Text(initial, style: Gr.text(22, weight: 800, color: Gr.primary)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Gr.text(15, weight: 700)),
                    const SizedBox(height: 2),
                    Text(s.driverRole, style: Gr.text(12, color: Gr.ink3)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (phone != null && phone.isNotEmpty) ...[
                _RoundAction(icon: Icons.chat_bubble_outline_rounded, dark: false, label: s.messageDriver, onTap: () => launchUrl(Uri(scheme: 'sms', path: phone))),
                const SizedBox(width: 12),
                _RoundAction(icon: Icons.call_rounded, dark: true, label: s.callDriver, onTap: () => launchUrl(Uri(scheme: 'tel', path: phone))),
              ],
            ],
          ),
          if (vehicle != null && vehicle.isNotEmpty) ...[
            const SizedBox(height: 14),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: Gr.bg, borderRadius: BorderRadius.circular(12)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.local_shipping_outlined, size: 16, color: Gr.primary),
                    const SizedBox(width: 6),
                    Text(vehicle, style: Gr.text(12, weight: 600)),
                  ],
                ),
              ),
            ),
          ],
          if (points.isNotEmpty) ...[
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: SizedBox(
                height: 160,
                child: TrackingMap(points: points, driver: driverPoint, origin: origin, dest: dest, heading: tracking?.driverHeading),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.icon, required this.dark, required this.label, required this.onTap});

  final IconData icon;
  final bool dark;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: dark ? Gr.primary : Gr.bg,
        shape: const CircleBorder(),
        child: InkWell(
          onTap: () {
            AppHaptics.tick();
            onTap();
          },
          customBorder: const CircleBorder(),
          child: SizedBox(width: 44, height: 44, child: Icon(icon, size: 20, color: dark ? Gr.lime : Gr.primary)),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Payment
// ---------------------------------------------------------------------------

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({required this.order, required this.stage, required this.s});

  final OrderResult order;
  final int stage;
  final Strings s;

  @override
  Widget build(BuildContext context) {
    final amount = order.total.toStringAsFixed(2);
    final paid = stage == 2;
    final cash = order.isCashOnDelivery;

    final title = paid ? (cash ? s.paidCashTitle : s.paymentMethodShort(order.paymentMethod)) : (cash ? s.codTitle : s.paymentMethodShort(order.paymentMethod));
    final subtitle = paid
        ? (order.completedAt == null ? s.groceryStatusDelivered : s.paidCashSubtitle(_clock(order.completedAt!, s)))
        : (cash ? s.codSubtitle : s.paymentMethodLabel);

    final card = Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Gr.surface,
        borderRadius: BorderRadius.circular(24),
        boxShadow: paid ? Gr.cardShadow : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: paid ? Gr.primary : Gr.lime, borderRadius: BorderRadius.circular(14)),
                child: Icon(paid ? Icons.check_rounded : Icons.payments_outlined, size: 22, color: paid ? Gr.lime : Gr.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Gr.text(15, weight: 700)),
                    const SizedBox(height: 2),
                    Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: Gr.text(12, color: Gr.ink3, height: 1.3)),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(amount, style: Gr.text(22, weight: 800, color: Gr.primary, height: 1.15)),
                  Text(s.sar, style: Gr.text(11, weight: 600, color: Gr.ink3)),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (paid)
            _LinkRow(
              icon: Icons.receipt_long_outlined,
              label: s.viewInvoice,
              onTap: () => context.push('/orders/${order.id}/invoice'),
            )
          else if (cash)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: stage == 1 ? Gr.lime.withValues(alpha: 0.35) : Gr.bg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  const Icon(Icons.info_outline_rounded, size: 16, color: Gr.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      stage == 1 ? s.codTipOnTheWay(amount) : s.codTipPreparing,
                      style: Gr.text(12, weight: 600, color: Gr.primary, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );

    if (paid) return card;
    // The dashed outline of the design — a reminder, not a bill.
    return CustomPaint(
      foregroundPainter: _DashedBorderPainter(color: Gr.primary.withValues(alpha: 0.35), radius: 24, width: 1.5),
      child: card,
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.icon, required this.label, required this.onTap});

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Gr.bg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: SizedBox(
          height: 36,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: Gr.primary),
              const SizedBox(width: 6),
              Text(label, style: Gr.text(13, weight: 700, color: Gr.primary)),
            ],
          ),
        ),
      ),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius, required this.width});

  final Color color;
  final double radius;
  final double width;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    final rect = RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(radius)).deflate(width / 2);
    final path = Path()..addRRect(rect);
    const dash = 6.0;
    const gap = 5.0;
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, math.min(d + dash, metric.length)), paint);
        d += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter old) => old.color != color || old.radius != radius || old.width != width;
}

// ---------------------------------------------------------------------------
// Delivery details
// ---------------------------------------------------------------------------

class _DetailsCard extends StatelessWidget {
  const _DetailsCard({required this.order, required this.s, required this.itemsOpen, required this.onToggleItems});

  final OrderResult order;
  final Strings s;
  final bool itemsOpen;
  final VoidCallback onToggleItems;

  @override
  Widget build(BuildContext context) {
    final count = order.items.fold<int>(0, (n, l) => n + l.quantity);
    final address = order.deliveryAddress;

    Widget row(String label, String value, {bool total = false}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 7),
          child: Row(
            children: [
              Expanded(child: Text(label, style: total ? Gr.text(15, weight: 700) : Gr.text(13, color: Gr.ink3))),
              Text(value, style: total ? Gr.text(17, weight: 800, color: Gr.primary) : Gr.text(13, weight: 600)),
            ],
          ),
        );

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(color: Gr.surface, borderRadius: BorderRadius.circular(24), boxShadow: Gr.cardShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (address != null && address.isNotEmpty) ...[
            Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: Gr.bg, borderRadius: BorderRadius.circular(12)),
                  child: const Icon(Icons.location_on_outlined, size: 18, color: Gr.primary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.deliverToLabel, style: Gr.text(12, color: Gr.ink3)),
                      const SizedBox(height: 2),
                      Text(address, maxLines: 2, overflow: TextOverflow.ellipsis, style: Gr.text(14, weight: 600, height: 1.3)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(height: 1, color: Gr.ink3.withValues(alpha: 0.18)),
            const SizedBox(height: 6),
          ],
          if (order.items.isNotEmpty) ...[
            InkWell(
              key: const ValueKey('grocery-tracking-items'),
              onTap: onToggleItems,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 7),
                child: Row(
                  children: [
                    Expanded(child: Text(s.trackingProducts(count), style: Gr.text(13, weight: 700))),
                    Icon(itemsOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 20, color: Gr.ink3),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              alignment: Alignment.topCenter,
              child: itemsOpen
                  ? Column(
                      children: [
                        for (final line in order.items)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 5),
                            child: Row(
                              children: [
                                Container(
                                  width: 26,
                                  height: 22,
                                  alignment: Alignment.center,
                                  decoration: BoxDecoration(color: Gr.bg, borderRadius: BorderRadius.circular(6)),
                                  child: Text('${line.quantity}', style: Gr.text(11, weight: 800, color: Gr.primary)),
                                ),
                                const SizedBox(width: 10),
                                Expanded(child: Text(line.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Gr.text(13, weight: 600))),
                                const SizedBox(width: 8),
                                Text(Gr.price(line.lineTotal, s.sar), style: Gr.text(12, weight: 600, color: Gr.ink2)),
                              ],
                            ),
                          ),
                        const SizedBox(height: 4),
                      ],
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
          row(s.subtotalWithCount(count), Gr.price(order.subtotal, s.sar)),
          if (order.deliveryFee > 0) row(s.deliveryFeeLabel, Gr.price(order.deliveryFee, s.sar)),
          if (order.taxAmount > 0) row(s.vat, Gr.price(order.taxAmount, s.sar)),
          row(s.paymentMethodLabel, s.paymentMethodShort(order.paymentMethod)),
          row(s.total, Gr.price(order.total, s.sar), total: true),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Buttons & sheet rows
// ---------------------------------------------------------------------------

class _WideButton extends StatelessWidget {
  const _WideButton({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.outlined = false,
    this.danger = false,
    this.loading = false,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool outlined;
  final bool danger;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final fg = outlined ? (danger ? Gr.red : Gr.primary) : Colors.white;
    return Material(
      color: outlined ? Colors.transparent : Gr.primary,
      borderRadius: BorderRadius.circular(Gr.pill),
      child: InkWell(
        onTap: loading ? null : onTap,
        borderRadius: BorderRadius.circular(Gr.pill),
        child: Container(
          height: 54,
          decoration: outlined
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(Gr.pill),
                  border: Border.all(color: (danger ? Gr.red : Gr.primary).withValues(alpha: 0.45), width: 1.5),
                )
              : null,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (loading)
                SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: fg))
              else if (icon != null)
                Icon(icon, size: 20, color: outlined ? fg : Gr.lime),
              const SizedBox(width: 8),
              Text(label, style: Gr.text(15, weight: 700, color: fg)),
            ],
          ),
        ),
      ),
    );
  }
}

class _SheetAction extends StatelessWidget {
  const _SheetAction({required this.icon, required this.label, required this.onTap, this.danger = false});

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(color: danger ? Gr.red.withValues(alpha: 0.1) : Gr.bg, borderRadius: BorderRadius.circular(12)),
        child: Icon(icon, size: 20, color: danger ? Gr.red : Gr.primary),
      ),
      title: Text(label, style: Gr.text(14, weight: 700, color: danger ? Gr.red : Gr.ink)),
      onTap: onTap,
    );
  }
}
