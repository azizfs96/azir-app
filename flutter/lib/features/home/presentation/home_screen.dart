import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/haptics.dart';
import '../../../core/location/location_onboarding.dart';
import '../../../core/localization/strings.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/app_image.dart';
import '../../auth/data/auth_repository.dart';
import '../../menu/order_repository.dart';
import '../../menu/reorder_action.dart';
import '../../stores/data/store_repository.dart';
import '../../stores/presentation/store_avatar.dart';
import '../data/home_logo_memo.dart';
import '../data/my_stores_repository.dart';
import 'store_card.dart';

/// ============================================================================
/// THE HOME SCREEN (spec §5, §46)
///
///   Good morning, Abdulaziz
///
///   My Stores
///   ┌────────────────────────┐
///   │ Glow Beauty            │
///   │ Next appointment       │
///   │ Tomorrow • 7:00 PM     │
///   │ [View Store]           │
///   └────────────────────────┘
///
/// There is NO search, NO categories, NO explore, NO nearby, NO trending.
/// The customer sees only stores they personally added by scanning a QR.
/// "The customer should not feel that Wasla is a marketplace."
/// ============================================================================
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key, this.customerName});

  final String? customerName;

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> with SingleTickerProviderStateMixin {
  /// The store list's entrance: a staggered list (the owner's call). Each row
  /// rises 24 pt and fades in over 350 ms, starting 60 ms after the row above
  /// it, all driven by this ONE controller so the cascade is a single motion
  /// rather than N independent ones. The greeting, the reorder card and the
  /// label stay put. It runs once per visit: a refresh or an invalidation
  /// does not replay it.
  late final AnimationController _c = AnimationController(vsync: this, duration: _Rise.total);
  Animation<double> get _rise => _c;
  bool _started = false;

  /// The logos are warmed into the image cache BEFORE the rows are built, so
  /// a row never comes up with its monogram and swaps to the logo a beat
  /// later — the flash the owner caught on video.
  ///
  /// Two passes. The first starts as soon as the screen exists, from the logo
  /// URLs REMEMBERED from the last visit: on a cold start the cache's own
  /// set-up (its index database) and the disk reads then happen during the
  /// network wait for the store list, which is far longer. The second runs
  /// when the list lands, for anything new, and is what the rise waits on —
  /// capped, so a cold first-ever download cannot hold the list.
  static const _warmCap = Duration(milliseconds: 400);
  static const _warmCount = 8;
  Future<void>? _warm;
  bool _warmedRemembered = false;

  /// True once the list's logos are in memory (or the cap passed). The rows
  /// are not built before this: a row built earlier starts loading its own
  /// logo at the same moment the warm does, and paints its monogram first —
  /// the very flash the warm exists to prevent. Measured on the owner's
  /// phone: a cold warm takes ~50 ms, a remembered one ~70 ms, so the hold
  /// is a few frames, not a wait.
  bool _logosReady = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  /// Fires once, after the frame in which the content first exists — so the
  /// rows paint at their start position for one frame, then rise.
  void _startRise() {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _c.forward();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_warmedRemembered) return;
    _warmedRemembered = true;
    _warmRemembered();
  }

  Future<void> _warmRemembered() async {
    if (!AppImage.diskCacheEnabled) return;
    final urls = await ref.read(homeLogoMemoProvider).recall();
    if (!mounted || urls.isEmpty) return;
    await Future.wait<void>([for (final url in urls.take(_warmCount)) _warmOne(url)]);
  }

  Future<void> _warmOne(String url) {
    const slot = Size(StoreCard.iconSize, StoreCard.iconSize);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    return precacheImage(
      AppImage.providerFor(url, slot: slot, devicePixelRatio: dpr),
      context,
    ).catchError((Object _) {}); // a logo that fails to load must not hold the list
  }

  void _riseWhenLogosReady(List<MyStore> stores) {
    if (_started || _warm != null) return;
    final urls = [for (final store in stores.take(_warmCount)) ?logoUrlOf(store.logo)];
    ref.read(homeLogoMemoProvider).remember(urls);
    if (!AppImage.diskCacheEnabled || urls.isEmpty) {
      _startRise();
      return;
    }
    _warm = Future.wait<void>([for (final url in urls) _warmOne(url)])
        .timeout(_warmCap, onTimeout: () => <void>[])
        .whenComplete(() {
          if (!mounted) return;
          setState(() => _logosReady = true);
          _startRise();
        });
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final stores = ref.watch(myStoresProvider);
    // The entrance starts the moment the store list lands — and only on the
    // store list. Gating it on the reorder card's query as well was tried
    // and felt as a delay within minutes: that query reads the sign-in state
    // first and then fetches two order lists, so it lands well after the
    // stores. If the card arrives late it simply appears, as it always did.
    if (!stores.isLoading) {
      final list = stores.value;
      if (list == null) {
        _startRise();
      } else {
        _riseWhenLogosReady(list);
      }
    }

    /*
     * Warm every visible storefront as soon as the list lands. Without
     * this, the first tap on each card paid a full network round trip
     * behind a spinner — the "opening a store is slow" complaint.
     */
    ref.listen(myStoresProvider, (previous, next) {
      final data = next.value;
      if (data != null) {
        prefetchStorefronts(ref, data.map((store) => store.token));
      }
    });

    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async => ref.invalidate(myStoresProvider),
          child: CustomScrollView(
            slivers: [
              // First launch: detect + confirm the customer's location (invisible).
              const SliverToBoxAdapter(child: LaunchLocationGate()),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              s.greeting(widget.customerName),
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w600,
                                color: AppColors.ink900,
                              ),
                            ),
                          ),
                          _HomeIcon(
                            icon: Icons.notifications_none_rounded,
                            onTap: () => context.push('/notifications'),
                          ),
                          const SizedBox(width: 10),
                          _HomeIcon(icon: Icons.receipt_long_rounded, onTap: () => context.push('/orders')),
                          const SizedBox(width: 10),
                          _HomeIcon(
                            icon: Icons.person_outline_rounded,
                            onTap: () => context.push('/profile'),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.lg),
                      // One-tap "reorder your last order" — shown only when there
                      // is a completed order to repeat (the highest-value shortcut
                      // in a food app). Silent for guests / first-time users.
                      // Static, like the greeting: the entrance belongs to the
                      // stores alone (the owner's call). Only the rows below
                      // rise.
                      const _ReorderShortcut(),
                      Text(
                        s.myStores,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.ink500,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              stores.when(
                loading: () => const SliverFillRemaining(
                  child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                ),
                error: (error, _) => SliverFillRemaining(
                  child: _Rise(
                    animation: _rise,
                    child: _ErrorState(
                      message: s.error,
                      onRetry: () => ref.invalidate(myStoresProvider),
                      retryLabel: s.retry,
                    ),
                  ),
                ),
                data: (list) => _warm != null && !_logosReady
                    // Logos still decoding (a few frames): keep the spinner
                    // rather than build rows that would race their own logos.
                    ? const SliverFillRemaining(
                        child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                      )
                    : list.isEmpty
                    ? SliverFillRemaining(
                        hasScrollBody: false,
                        child: _Rise(
                          animation: _rise,
                          child: _EmptyStores(s: s),
                        ),
                      )
                    : SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
                        sliver: SliverList.separated(
                          itemCount: list.length,
                          // The dividers ride along too, or they would sit
                          // still while the cards rise past them.
                          separatorBuilder: (_, i) => _Rise(
                            animation: _rise,
                            index: i,
                            child: const Divider(
                              height: 1,
                              thickness: 1,
                              indent: 88, // clears the icon, App Store-style
                              color: AppColors.ink100,
                            ),
                          ),
                          itemBuilder: (context, i) => _Rise(
                            animation: _rise,
                            index: i,
                            child: StoreCard(
                              store: list[i],
                              onTap: () => context.push('/s/${list[i].token}'),
                              onRemove: () async {
                                await ref.read(myStoresRepositoryProvider).hide(list[i].token);
                                ref.invalidate(myStoresProvider);
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(s.storeRemoved),
                                      behavior: SnackBarBehavior.floating,
                                    ),
                                  );
                                }
                              },
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
      // The scanner is THE primary action — it is how every store gets here.
      // Beside it, the neighbourhood map of registered stores (an app-level
      // feature, not part of any store template — owner's request 2026-12-04).
      floatingActionButton: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FloatingActionButton(
            heroTag: 'home-map',
            onPressed: () => context.push('/map'),
            backgroundColor: AppColors.ink900,
            foregroundColor: Colors.white,
            tooltip: s.mapTitle,
            child: const Icon(Icons.map_outlined),
          ),
          const SizedBox(width: 12),
          FloatingActionButton.extended(
            heroTag: 'home-scan',
            onPressed: () => context.push('/scan'),
            backgroundColor: AppColors.ink900,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.qr_code_scanner_rounded),
            label: Text(s.scanQr),
          ),
        ],
      ),
    );
  }
}

/// A prominent, dark "reorder your last order" card that stands out from the
/// white store list. One tap rebuilds the cart and opens it.
///
/// The FRAME is fixed and the CONTENT arrives: the card is on screen from
/// the first frame for a signed-in customer, at its full and final size,
/// with its label, its button and its chevron, and two empty lines holding
/// their height. When the query lands the words appear the way the owner's
/// reference (Hudhud) brings in an address line, measured frame by frame:
/// the card never changes size; the new text fades in AT ITS FINAL PLACE
/// and never slides; and the line adjacent to it settles 14 px downward
/// into its own place (43% of the way after 80 ms, 79% after 180, resting
/// at ~380 — ease-out), the fade a touch slower than the settle.
///
/// Mapped onto this card: the store name is the new line (fade, in place)
/// and the order's items are the adjacent line (fade, settling down 14 pt).
/// Before this the whole card arrived with its data, sometimes a beat after
/// the store list.
///
/// Guests have nothing to reorder and never see it; a signed-in customer
/// with no orders loses it once that is known.
class _ReorderShortcut extends ConsumerStatefulWidget {
  const _ReorderShortcut();

  @override
  ConsumerState<_ReorderShortcut> createState() => _ReorderShortcutState();
}

class _ReorderShortcutState extends ConsumerState<_ReorderShortcut> {
  /// Whether the words were already known when the card was first built. If
  /// so (returning to home with the query cached) they are simply drawn: the
  /// arrival is only animated when it actually happens after the frame.
  /// Read in initState, not lazily: a `late` field would first be touched
  /// when the words exist, and so always say they were known.
  bool _knownAtMount = false;

  @override
  void initState() {
    super.initState();
    _knownAtMount = ref.read(lastReorderableOrderProvider).value != null;
  }

  /// The adjacent line's settle, and how far it travels.
  static const _settle = Duration(milliseconds: 400);
  static const double _settleBy = 14;

  /// The fade of the words, a touch longer than the settle.
  static const _reveal = Duration(milliseconds: 450);

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    // The sign-in state is a stored-preferences read, so the very first
    // build does not know it yet. Assume signed in: that keeps the frame on
    // screen from the first frame for the customers who have orders (the
    // common case), instead of it appearing a frame later and shoving the
    // list down. A guest loses the frame one frame later, before any words.
    final signedIn = ref.watch(isSignedInProvider).value ?? true;
    final query = ref.watch(lastReorderableOrderProvider);
    final order = query.value;
    final show = signedIn && (order != null || query.isLoading);

    final names = order?.items.map((l) => l.name).toList() ?? const <String>[];
    final itemsLine = names.take(2).join('، ') + (names.length > 2 ? '…' : '');

    // Fixed size from the first frame: the two lines hold their height while
    // empty, so nothing about the card — or the list under it — ever moves.
    return !show
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.lg),
            child: Material(
              color: AppColors.ink900,
              borderRadius: BorderRadius.circular(20),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: order == null
                    ? null
                    : () {
                        AppHaptics.tick();
                        reorderAndOpenCart(context, ref, order, s);
                      },
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Container(
                        width: 46,
                        height: 46,
                        // White on the dark card, not the brand flame: the owner
                        // asked for the circle and the chevron to read as one quiet
                        // pair rather than an accent fighting the store's own name.
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.12),
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white.withValues(alpha: 0.45)),
                        ),
                        child: const Icon(Icons.refresh_rounded, color: Colors.white, size: 24),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.reorderLast,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Colors.white.withValues(alpha: 0.6),
                              ),
                            ),
                            const SizedBox(height: 2),
                            // The new line: fades in where it will stay.
                            _slot(
                              order == null ? null : (order.storeName ?? ''),
                              const TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                color: Colors.white,
                              ),
                              context,
                            ),
                            const SizedBox(height: 2),
                            // The adjacent line: fades in while settling down.
                            _slot(
                              order == null ? null : itemsLine,
                              TextStyle(fontSize: 12.5, color: Colors.white.withValues(alpha: 0.55)),
                              context,
                              settleBy: _settleBy,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(Icons.chevron_left_rounded, color: Colors.white),
                    ],
                  ),
                ),
              ),
            ),
          );
  }

  /// One text line of the card. Empty (but full height) until there are
  /// words, then the words arrive once.
  Widget _slot(String? words, TextStyle style, BuildContext context, {double settleBy = 0}) {
    final text = Text(words ?? ' ', maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    if (words == null || _knownAtMount) return text;
    return _Reveal(
      fade: AppMotion.dur(context, _reveal),
      settle: AppMotion.dur(context, _settle),
      settleBy: settleBy,
      child: text,
    );
  }
}

/// A line of text that has just arrived: fades in where it stands, once, on
/// mount, and — when asked to — settles down from [settleBy] above into its
/// place. The layout never changes; only the paint does. Sharp and
/// layer-free after it lands; a later rebuild does not replay it.
class _Reveal extends StatelessWidget {
  const _Reveal({required this.fade, required this.settle, required this.child, this.settleBy = 0});

  final Duration fade;
  final Duration settle;
  final double settleBy;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final run = fade > settle ? fade : settle;
    if (run == Duration.zero) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: run,
      child: child,
      builder: (context, t, child) {
        if (t >= 1) return child!;
        final ms = t * run.inMilliseconds;
        final opacity = Curves.easeOut.transform((ms / fade.inMilliseconds).clamp(0.0, 1.0));
        final settled = Curves.easeOutCubic.transform((ms / settle.inMilliseconds).clamp(0.0, 1.0));
        return Opacity(
          opacity: opacity,
          child: Transform.translate(offset: Offset(0, -settleBy * (1 - settled)), child: child),
        );
      },
    );
  }
}

/// One row of the store list, riding the screen's shared entrance.
///
/// Translate + fade over this row's own window of the one controller: row
/// [index] opens [stagger] later than the row above, up to [maxStagger] rows
/// deep so a long list has a bounded run and rows that scroll in later are
/// simply there. Hands the child back untouched once it has landed (no
/// Opacity layer for the rest of the screen's life) and under reduce-motion.
class _Rise extends StatelessWidget {
  const _Rise({required this.animation, required this.child, this.index = 0});

  final Animation<double> animation;
  final Widget child;
  final int index;

  /// How far below its resting place a row starts.
  static const double travel = 24;

  /// One row's own rise.
  static const perRow = Duration(milliseconds: 350);

  /// The gap between one row starting and the next.
  static const stagger = Duration(milliseconds: 60);

  /// Rows deeper than this share the last window.
  static const maxStagger = 7;

  /// The whole cascade, which is what the controller runs over.
  static final total = perRow + stagger * maxStagger;

  @override
  Widget build(BuildContext context) {
    if (AppMotion.reduced(context)) return child;
    final start = (stagger * index.clamp(0, maxStagger)).inMilliseconds / total.inMilliseconds;
    final end = start + perRow.inMilliseconds / total.inMilliseconds;
    // `drive`, not `CurvedAnimation`: this build runs on every list rebuild,
    // and a CurvedAnimation would leave a status listener behind each time.
    final own = animation.drive(CurveTween(curve: Interval(start, end, curve: Curves.easeOutCubic)));
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, child) {
        final t = own.value;
        if (t >= 1) return child!;
        return Opacity(
          opacity: t,
          child: Transform.translate(offset: Offset(0, travel * (1 - t)), child: child),
        );
      },
    );
  }
}

class _HomeIcon extends StatelessWidget {
  const _HomeIcon({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.ink100,
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Icon(icon, size: 22, color: AppColors.ink900),
        ),
      ),
    );
  }
}

class _EmptyStores extends StatelessWidget {
  const _EmptyStores({required this.s});

  final Strings s;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Icon(Icons.qr_code_2_rounded, size: 56, color: AppColors.ink300),
          const SizedBox(height: 16),
          Text(
            s.noStoresTitle,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: AppColors.ink900),
          ),
          const SizedBox(height: 8),
          Text(
            // The empty state is the whole product pitch: there is nothing to
            // browse, so it tells you the one thing that works.
            s.noStoresHint,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 14, height: 1.5, color: AppColors.ink500),
          ),
        ],
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.message, required this.onRetry, required this.retryLabel});

  final String message;
  final VoidCallback onRetry;
  final String retryLabel;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(message, style: const TextStyle(color: AppColors.ink500)),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: onRetry,
            style: OutlinedButton.styleFrom(minimumSize: const Size(140, 44)),
            child: Text(retryLabel),
          ),
        ],
      ),
    );
  }
}
