import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/session_cache.dart';

import '../../core/localization/strings.dart';
import '../../core/theme/app_theme.dart';
import '../../core/widgets/riyal_price.dart';
import '../../core/widgets/skeleton.dart';
import '../../core/widgets/top_banner.dart';
import '../stores/data/store_repository.dart';
import '../grocery/grocery_order_tracking_screen.dart';
import '../grocery/grocery_theme.dart';
import 'delivery_tracking_card.dart';
import 'order_repository.dart';
import 'reorder_action.dart';

/// ============================================================================
/// ORDER TRACKING (RestaurantEngine) — the Jahez tracking screen: a status hero
/// with the ETA, the restaurant/pickup-code card, and a timed step timeline.
/// The status is authoritative on the server; the screen refetches rather than
/// guessing.
/// ============================================================================
class OrderStatusScreen extends ConsumerStatefulWidget {
  const OrderStatusScreen({super.key, required this.orderId, this.justPlaced = false, this.initial});

  final int orderId;

  /// True when reached straight from checkout: the screen opens on a clear
  /// confirmation of the just-placed order, which then settles into tracking.
  final bool justPlaced;

  /// The order as checkout received it — rendered at once while the provider
  /// confirms it from the server, so there is no skeleton between the two.
  final OrderResult? initial;

  @override
  ConsumerState<OrderStatusScreen> createState() => _OrderStatusScreenState();
}

/// The forward-only lifecycle the tracker draws as a timeline. A delivery
/// order has one more leg: the driver's trip to the door.
const _orderSteps = ['placed', 'accepted', 'preparing', 'ready', 'completed'];
const _deliverySteps = ['placed', 'accepted', 'preparing', 'ready', 'out_for_delivery', 'completed'];

/// A grocery order: received → preparing → out for delivery → delivered. The
/// server never uses accept/ready for supermarkets, but a driver-app move or a
/// legacy row could still carry them, so statuses map onto a display step.
const _grocerySteps = ['placed', 'preparing', 'out_for_delivery', 'completed'];

int _groceryStepIndex(String status) => switch (status) {
      'placed' => 0,
      'accepted' || 'preparing' || 'ready' => 1,
      'out_for_delivery' => 2,
      'completed' => 3,
      _ => -1,
    };

class _OrderStatusScreenState extends ConsumerState<OrderStatusScreen> with WidgetsBindingObserver {
  static const _terminal = {'completed', 'rejected', 'cancelled'};

  Timer? _poll;

  /// The just-placed confirmation is shown once, as a top notification banner
  /// rather than an inline card — guarded so a refetch/rebuild can't repeat it.
  bool _placedBannerShown = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // The status is authoritative on the server and changes from the merchant's
    // dashboard, so the tracker refetches while the order is still in flight —
    // the push tells the customer, this keeps the screen in step. Polling stops
    // once the order reaches a terminal state (nothing more will change).
    _poll = Timer.periodic(const Duration(seconds: 6), (_) {
      final status = ref.read(orderProvider(widget.orderId)).value?.status;
      if (status != null && _terminal.contains(status)) {
        _poll?.cancel();
        return;
      }
      ref.invalidate(orderProvider(widget.orderId));
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Coming back from a push notification: refresh immediately.
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(orderProvider(widget.orderId));
    }
  }

  @override
  void dispose() {
    _poll?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _cancelOrder() async {
    await ref.read(orderRepositoryProvider).cancel(widget.orderId);
    ref.invalidate(orderProvider(widget.orderId));
    invalidateOrderCaches(ref);
  }

  @override
  Widget build(BuildContext context) {
    final orderId = widget.orderId;
    final s = Strings.of(context);
    final fetched = ref.watch(orderProvider(orderId));
    // Seed the first paint with the order checkout already holds; the fetch
    // then takes over silently (same data, no visible swap).
    final order = fetched.isLoading && fetched.value == null && widget.initial != null
        ? AsyncValue<OrderResult>.data(widget.initial!)
        : fetched;

    // A supermarket order gets the grocery template's own tracker (the owner's
    // Figma "Order Tracking" design). Polling, the just-placed banner and the
    // cancel action stay here; only the presentation differs.
    final grocery = order.value;
    if (grocery != null && grocery.isGrocery) {
      if (widget.justPlaced && !_placedBannerShown && grocery.status == 'placed') {
        _placedBannerShown = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          showTopBanner(context, title: s.orderPlaced, message: s.orderReceivedHint);
        });
      }
      return GroceryOrderTrackingScreen(
        order: grocery,
        onRefresh: () async => ref.invalidate(orderProvider(orderId)),
        onCancel: _cancelOrder,
      );
    }

    return Scaffold(
      backgroundColor: AppColors.cream,
      appBar: AppBar(
        backgroundColor: AppColors.cream,
        surfaceTintColor: Colors.transparent,
        title: Text(s.trackOrder),
      ),
      body: order.when(
        // A skeleton in the shape of the tracker, not a bare spinner — it keeps
        // the layout stable so the real content swaps in without a white flash.
        loading: () => const _TrackingSkeleton(),
        error: (_, _) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(s.error, style: const TextStyle(color: AppColors.ink500)),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => ref.invalidate(orderProvider(orderId)),
                child: Text(s.retry),
              ),
            ],
          ),
        ),
        data: (data) {
          // Confirmation as a top notification banner (not an inline card):
          // shown once, only when we arrived from checkout on a freshly placed
          // order. It states one true fact — we have the order — and points to
          // the next step, never claiming the restaurant has accepted it yet.
          if (widget.justPlaced && !_placedBannerShown && data.status == 'placed') {
            _placedBannerShown = true;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              showTopBanner(context, title: s.orderPlaced, message: s.orderReceivedHint);
            });
          }
          // While the restaurant hasn't accepted yet, the screen wears a
          // distinct "waiting" design; once accepted, it becomes the live
          // tracking timeline. The two cross-fade as the status flips.
          final waiting = data.status == 'placed';
          return RefreshIndicator(
            onRefresh: () async => ref.invalidate(orderProvider(orderId)),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                AnimatedSwitcher(
                  duration: AppMotion.dur(context, AppMotion.base),
                  child: KeyedSubtree(
                    key: ValueKey(waiting),
                    child: waiting ? _WaitingHero(order: data, s: s) : _Hero(order: data, s: s),
                  ),
                ),
              const SizedBox(height: 14),
              _RestaurantCard(order: data, s: s),
              // The driver (and, while on the road, the live map) for a delivery.
              if (data.isDelivery && data.driverName != null && !_terminal.contains(data.status) ||
                  data.isDelivery && data.status == 'out_for_delivery') ...[
                const SizedBox(height: 14),
                DeliveryTrackingCard(orderId: data.id, moving: data.status == 'out_for_delivery', s: s),
              ],
              if (!waiting && data.status != 'rejected' && data.status != 'cancelled') ...[
                const SizedBox(height: 14),
                _Timeline(order: data, s: s),
              ],
              if (data.items.isNotEmpty) ...[
                const SizedBox(height: 14),
                _ItemsCard(order: data, s: s),
              ],
              // The invoice appears only once the restaurant has accepted the
              // order — not while it's still waiting, and not for a rejected or
              // cancelled order (which never became a sale).
              if (!waiting &&
                  data.status != 'rejected' &&
                  data.status != 'cancelled' &&
                  data.invoice?.qr != null) ...[
                const SizedBox(height: 14),
                _ViewInvoiceTile(orderId: data.id, s: s),
              ],
              const SizedBox(height: 20),
              if (data.status == 'completed' && data.storeToken != null)
                FilledButton(
                  onPressed: () => reorderAndOpenCart(context, ref, data, s),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.ink900,
                    minimumSize: const Size.fromHeight(54),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                  ),
                  child: Text(s.orderAgain, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
              if (data.status == 'completed') const SizedBox(height: 12),
              if (data.status == 'placed')
                OutlinedButton(
                  onPressed: _cancelOrder,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.bad,
                    side: const BorderSide(color: AppColors.badSoft),
                    minimumSize: const Size.fromHeight(52),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Text(s.cancelOrder),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The waiting state — shown while the order is placed but not yet accepted.
/// A deliberately different, calmer design from the tracking timeline: an
/// hourglass inside softly pulsing rings that say "the restaurant is looking at
/// this now", with the order reference. No timeline and no ETA — there is
/// nothing real to time until the kitchen accepts.
class _WaitingHero extends StatefulWidget {
  const _WaitingHero({required this.order, required this.s});
  final OrderResult order;
  final Strings s;

  @override
  State<_WaitingHero> createState() => _WaitingHeroState();
}

class _WaitingHeroState extends State<_WaitingHero> with SingleTickerProviderStateMixin {
  /// Groceries wear their green; restaurants keep the flame.
  Color get _accent => widget.order.isGrocery ? Gr.accentDeep : AppColors.flame;

  late final AnimationController _c =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat();

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.s;
    final reduce = AppMotion.reduced(context);

    // Boxless and airy: the animation sits directly on the page's cream canvas,
    // large and calm, with a minimal step indicator underneath.
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 20, 10),
      child: Column(
        children: [
          SizedBox(
            width: 156,
            height: 156,
            child: reduce
                ? Center(child: _center())
                : AnimatedBuilder(
                    animation: _c,
                    builder: (_, _) => Stack(
                      alignment: Alignment.center,
                      children: [
                        for (var i = 0; i < 3; i++) _ring((_c.value + i / 3) % 1.0),
                        _center(),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 26),
          Text(
            widget.order.isGrocery ? s.groceryStatusPlaced : s.waitingAcceptTitle,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: AppColors.ink900),
          ),
          const SizedBox(height: 10),
          Text(
            widget.order.isGrocery ? s.groceryWaitingHint : s.waitingAcceptHint,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13.5, height: 1.5, color: AppColors.ink500),
          ),
          const SizedBox(height: 22),
          // Minimal progress: four segments, the first active while we wait.
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < 4; i++)
                Container(
                  width: 22,
                  height: 4,
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  decoration: BoxDecoration(
                    color: i == 0 ? _accent : AppColors.ink200,
                    borderRadius: BorderRadius.circular(4),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  /// One expanding, fading ring on the cream canvas. [t] runs 0→1: it grows
  /// outward and dissolves.
  Widget _ring(double t) {
    return Opacity(
      opacity: (1 - t) * 0.5,
      child: Container(
        width: 66 + t * 88,
        height: 66 + t * 88,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: _accent, width: 1.6),
        ),
      ),
    );
  }

  Widget _center() => Container(
        width: 66,
        height: 66,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: _accent.withValues(alpha: 0.14),
          border: Border.all(color: _accent.withValues(alpha: 0.45)),
        ),
        child: Icon(widget.order.isGrocery ? Icons.shopping_basket_rounded : Icons.hourglass_top_rounded, color: _accent, size: 32),
      );
}

/// The dark status hero: fulfilment + current status on the start, an ETA ring
/// on the end. Terminal orders show a message instead of an ETA.
class _Hero extends StatelessWidget {
  const _Hero({required this.order, required this.s});
  final OrderResult order;
  final Strings s;

  String _statusText() => order.isGrocery
      ? switch (_groceryStepIndex(order.status)) {
          0 => s.groceryStatusPlaced,
          1 => s.groceryStatusPreparing,
          2 => s.groceryStatusOutForDelivery,
          3 => s.groceryStatusDelivered,
          _ => order.status == 'rejected' ? s.orderStatusRejected : s.orderStatusCancelled,
        }
      : switch (order.status) {
        'placed' => s.orderStatusPlaced,
        'accepted' => s.orderStatusAccepted,
        'preparing' => s.orderStatusPreparing,
        'ready' => order.isDelivery ? s.orderStatusReadyDelivery : s.orderStatusReady,
        'out_for_delivery' => s.orderStatusOutForDelivery,
        'completed' => s.orderStatusCompleted,
        'rejected' => s.orderStatusRejected,
        'cancelled' => s.orderStatusCancelled,
        _ => order.status,
      };

  @override
  Widget build(BuildContext context) {
    final terminal = order.status == 'rejected' || order.status == 'cancelled';
    // The kitchen's prep time is the ETA until the food leaves; the driver
    // card carries the road ETA, so the ring steps aside once it's on the way.
    final eta = order.status == 'out_for_delivery' || order.status == 'completed' ? null : order.prepMinutes;

    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.ink900,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.fulfillmentLabel(order.fulfillmentType),
                    style: const TextStyle(
                        fontSize: 19, fontWeight: FontWeight.w800, color: Colors.white)),
                const SizedBox(height: 6),
                Text(_statusText(),
                    style: TextStyle(fontSize: 14, color: Colors.white.withValues(alpha: 0.7))),
              ],
            ),
          ),
          if (!terminal && eta != null)
            Container(
              width: 76,
              height: 76,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white.withValues(alpha: 0.35), width: 2),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text('$eta',
                      style: const TextStyle(
                          fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
                  Text(s.orderMinutes,
                      style: TextStyle(fontSize: 11, color: Colors.white.withValues(alpha: 0.7))),
                ],
              ),
            )
          else
            Icon(
              switch (order.status) {
                'rejected' => Icons.cancel_rounded,
                'out_for_delivery' => Icons.two_wheeler_rounded,
                'completed' => Icons.check_circle_rounded,
                _ => Icons.info_outline_rounded,
              },
              size: 34,
              color: Colors.white.withValues(alpha: 0.85),
            ),
        ],
      ),
    );
  }
}

/// The restaurant + pickup-code card, with a call action.
class _RestaurantCard extends ConsumerWidget {
  const _RestaurantCard({required this.order, required this.s});
  final OrderResult order;
  final Strings s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // The store's phone comes from its (already-cached) storefront; the call
    // button only appears when there is actually a number to dial.
    final token = order.storeToken;
    final phone = token == null ? null : ref.watch(storefrontProvider(token)).value?.phone;

    final isDelivery = order.fulfillmentType == 'delivery';
    final subtitle = isDelivery
        ? (order.deliveryAddress ?? '')
        : '${s.orderReference(order.reference)} · ${s.orderCode} ${order.pickupCode}';

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Row(
        children: [
          Container(
            width: 46,
            height: 46,
            decoration: const BoxDecoration(color: AppColors.ink900, shape: BoxShape.circle),
            alignment: Alignment.center,
            child: Text(
              (order.storeName ?? '؟').characters.first,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: Colors.white),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(order.storeName ?? '',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 15.5, fontWeight: FontWeight.w700, color: AppColors.ink900)),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12.5, color: AppColors.ink500)),
                ],
              ],
            ),
          ),
          if (phone != null && phone.isNotEmpty)
            Material(
              color: AppColors.ink100,
              shape: const CircleBorder(),
              child: InkWell(
                onTap: () => launchUrl(Uri(scheme: 'tel', path: phone)),
                customBorder: const CircleBorder(),
                child: const Padding(
                  padding: EdgeInsets.all(11),
                  child: Icon(Icons.call_rounded, size: 20, color: AppColors.ink900),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ItemsCard extends StatelessWidget {
  const _ItemsCard({required this.order, required this.s});
  final OrderResult order;
  final Strings s;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Column(
        children: [
          for (final line in order.items) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${line.quantity} × ${line.name}',
                          style: const TextStyle(
                              fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.ink900)),
                      if (line.options.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(line.options.join('، '),
                            style: const TextStyle(fontSize: 12.5, color: AppColors.ink500)),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                RiyalPrice(amount: line.lineTotal, size: 14),
              ],
            ),
            const SizedBox(height: 12),
          ],
          const Divider(height: 1, color: AppColors.ink100),
          const SizedBox(height: 12),
          if (order.deliveryFee > 0 || order.taxAmount > 0) ...[
            _totalRow(s.subtotal, order.subtotal, bold: false),
            const SizedBox(height: 8),
            if (order.deliveryFee > 0) ...[
              _totalRow(s.deliveryFeeLabel, order.deliveryFee, bold: false),
              const SizedBox(height: 8),
            ],
            if (order.taxAmount > 0) ...[
              _totalRow(s.vat, order.taxAmount, bold: false),
              const SizedBox(height: 8),
            ],
          ],
          _totalRow(s.total, order.total, bold: true),
          if (order.isCashOnDelivery) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(color: Gr.cartCanvas, borderRadius: BorderRadius.circular(12)),
              child: Row(
                children: [
                  const Icon(Icons.payments_outlined, size: 18, color: Gr.accentDeep),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.cashOnDeliveryAmount(order.total.toStringAsFixed(2)),
                      style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: AppColors.ink700, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _totalRow(String label, double value, {required bool bold}) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label,
              style: TextStyle(
                  fontSize: bold ? 16 : 14,
                  fontWeight: bold ? FontWeight.w800 : FontWeight.w500,
                  color: bold ? AppColors.ink900 : AppColors.ink500)),
          RiyalPrice(amount: value, size: bold ? 16 : 14, weight: bold ? FontWeight.w800 : FontWeight.w700),
        ],
      );
}

/// "View invoice" — opens the full ZATCA simplified tax invoice on its own page.
class _ViewInvoiceTile extends StatelessWidget {
  const _ViewInvoiceTile({required this.orderId, required this.s});
  final int orderId;
  final Strings s;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: () => context.push('/orders/$orderId/invoice'),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
        child: Row(
          children: [
            const Icon(Icons.receipt_long_rounded, size: 22, color: AppColors.ink900),
            const SizedBox(width: 12),
            Expanded(
              child: Text(s.viewInvoice,
                  style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700, color: AppColors.ink900)),
            ),
            const Icon(Icons.chevron_left_rounded, color: AppColors.ink400),
          ],
        ),
      ),
    );
  }
}

class _Timeline extends StatelessWidget {
  const _Timeline({required this.order, required this.s});
  final OrderResult order;
  final Strings s;

  String _label(String step) => order.isGrocery
      ? switch (step) {
          'placed' => s.groceryStatusPlaced,
          'preparing' => s.groceryStatusPreparing,
          'out_for_delivery' => s.groceryStatusOutForDelivery,
          _ => s.groceryStatusDelivered,
        }
      : switch (step) {
        'placed' => s.orderStatusPlaced,
        'accepted' => s.orderStatusAccepted,
        'preparing' => s.orderStatusPreparing,
        'ready' => order.isDelivery ? s.orderStatusReadyDelivery : s.orderStatusReady,
        'out_for_delivery' => s.orderStatusOutForDelivery,
        _ => s.orderStatusCompleted,
      };

  String _time(String step) {
    final dt = switch (step) {
      'placed' => order.createdAt,
      'accepted' => order.acceptedAt,
      'ready' => order.readyAt,
      'preparing' => order.isGrocery ? order.acceptedAt : null,
      'out_for_delivery' => order.outForDeliveryAt,
      'completed' => order.completedAt,
      _ => null,
    };
    if (dt == null) return '';
    final l = dt.toLocal();
    final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
    final m = l.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  @override
  Widget build(BuildContext context) {
    final steps = order.isGrocery ? _grocerySteps : (order.isDelivery ? _deliverySteps : _orderSteps);
    final current = order.isGrocery ? _groceryStepIndex(order.status) : steps.indexOf(order.status);

    return Container(
      padding: const EdgeInsets.fromLTRB(18, 8, 18, 8),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Column(
        children: [
          for (var i = 0; i < steps.length; i++)
            _Step(
              label: _label(steps[i]),
              time: _time(steps[i]),
              done: i <= current,
              active: i == current,
              isLast: i == steps.length - 1,
            ),
        ],
      ),
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.label,
    required this.time,
    required this.done,
    required this.active,
    required this.isLast,
  });

  final String label;
  final String time;
  final bool done;
  final bool active;
  final bool isLast;

  @override
  Widget build(BuildContext context) {
    final color = done ? AppColors.ink900 : AppColors.ink300;
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Column(
            children: [
              Container(
                width: 22,
                height: 22,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                child: Icon(done ? Icons.check_rounded : Icons.circle, size: 12, color: Colors.white),
              ),
              if (!isLast)
                Expanded(child: Container(width: 2, color: done ? AppColors.ink900 : AppColors.ink100)),
            ],
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(bottom: 22),
              child: Row(
                children: [
                  Expanded(
                    child: Text(label,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                          color: done ? AppColors.ink900 : AppColors.ink400,
                        )),
                  ),
                  if (time.isNotEmpty)
                    Text(time, style: const TextStyle(fontSize: 12.5, color: AppColors.ink400)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The loading placeholder: the tracker's own silhouette — hero, restaurant card,
/// timeline — in the same paddings as the real content, so data swaps in without
/// the layout shifting.
class _TrackingSkeleton extends StatelessWidget {
  const _TrackingSkeleton();

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      physics: const NeverScrollableScrollPhysics(),
      children: const [
        SkeletonBox(height: 108, radius: 24, color: AppColors.ink200),
        SizedBox(height: 14),
        SkeletonCard(height: 74),
        SizedBox(height: 14),
        SkeletonCard(height: 220),
      ],
    );
  }
}
