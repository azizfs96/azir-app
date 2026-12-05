import 'dart:async' show StreamSubscription, unawaited;

import 'package:dio/dio.dart' show DioException;
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' show MapboxOptions;

import 'core/config/env.dart';
import 'core/localization/strings.dart';
import 'core/network/api_client.dart' show sessionExpired;
import 'core/push/push_service.dart';
import 'core/router/app_router.dart';
import 'core/session_cache.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/offline_banner.dart';
import 'core/widgets/top_banner.dart';
import 'features/menu/delivery_tracking_card.dart';
import 'features/menu/order_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Covers decode large (AppImage caps at 1600 device px, ~5 MB of pixels),
  // so the default 100 MiB budget evicts thumbnails that are still on screen
  // while scrolling a catalogue. 180 MiB keeps a few covers AND the grid.
  PaintingBinding.instance.imageCache.maximumSizeBytes = 180 << 20;
  // A tester may have pointed this device at another server (hidden setting).
  await Env.loadOverride();
  // Test builds: look up the live address in the background; no-op otherwise.
  unawaited(Env.discover());
  // The stores map (Mapbox). Without a token the map screen shows a notice.
  if (Env.mapboxToken.isNotEmpty) {
    MapboxOptions.setAccessToken(Env.mapboxToken);
  }

  // On the web, use real URL paths (azir.sa/s/TOKEN) instead of hash routing
  // (azir.sa/#/s/TOKEN). Without this the customer link never reaches the
  // /s/:token route and lands on the empty home screen. No-op off the web.
  if (kIsWeb) {
    usePathUrlStrategy();
  }

  runApp(ProviderScope(retry: _retryPolicy, child: const WaslaApp()));

  // Firebase powers push notifications (order updates). Nothing on the first
  // screen needs it, so it initialises AFTER the first frame instead of
  // holding the launch; registerIfSignedIn waits for it. A failure must not
  // stop the app — iOS reads GoogleService-Info.plist itself. On web there is
  // no native Firebase config and push isn't wired, so skip it.
  if (!kIsWeb) {
    firebaseReady = Firebase.initializeApp().then((_) => true).catchError((_) => false);
  }
}

/// Resolves once Firebase has initialised (false when it could not).
Future<bool> firebaseReady = Future.value(false);

/// Riverpod retries a failed provider with exponential back-off by default.
/// A 4xx answer is final (401 for a guest, 404, 422): retrying it ten times
/// only hammers the server, so those stop at once. Network and 5xx failures
/// keep the default back-off.
Duration? _retryPolicy(int retryCount, Object error) {
  if (error is DioException) {
    final status = error.response?.statusCode;
    if (status != null && status >= 400 && status < 500) return null;
  }
  return ProviderContainer.defaultRetry(retryCount, error);
}

/// Wasla — وصلة
///
///   امسح، وادخل مباشرة  ·  Scan, and enter directly
///
/// One customer app, many merchants, each reached by their own QR code.
class WaslaApp extends ConsumerStatefulWidget {
  const WaslaApp({super.key});

  @override
  ConsumerState<WaslaApp> createState() => _WaslaAppState();
}

class _WaslaAppState extends ConsumerState<WaslaApp> {
  StreamSubscription<int>? _orderUpdates;

  @override
  void dispose() {
    _orderUpdates?.cancel();
    sessionExpired.removeListener(_onSessionExpired);
    super.dispose();
  }

  /// The server rejected the stored token (account gone, or the app now talks
  /// to another server): every signed-in cache flips to the guest state and
  /// the customer is told, instead of a silent half-signed-in limbo where
  /// "my stores" stays empty and nothing explains why.
  void _onSessionExpired() {
    if (!mounted) return;
    invalidateUserCaches(ref);
    final ctx = ref.read(appRouterProvider).routerDelegate.navigatorKey.currentContext;
    if (ctx == null) return;
    final s = Strings.of(ctx);
    showTopBanner(ctx, title: s.sessionExpiredTitle, message: s.sessionExpiredHint);
  }

  @override
  void initState() {
    super.initState();
    sessionExpired.addListener(_onSessionExpired);
    // Keep an already-signed-in customer's push token fresh on every launch,
    // and send a tapped order notification to that order's tracking screen.
    if (!kIsWeb) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!await firebaseReady || !mounted) return;
        final push = ref.read(pushServiceProvider);
        push.registerIfSignedIn();
        push.wireOrderTaps((orderId) => pendingDeepLink.value = '/orders/$orderId');
        // An order update arrived: refetch that order (and the lists it sits
        // in) exactly once. The tracking screen never polls — the push is the
        // signal, so the server only hears from the app when something changed.
        _orderUpdates = push.orderUpdates.listen((orderId) {
          if (!mounted) return;
          ref.invalidate(orderProvider(orderId));
          ref.invalidate(orderTrackingProvider(orderId));
          invalidateOrderCaches(ref);
        });
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: 'easy app',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      routerConfig: ref.watch(appRouterProvider),

      // A single global offline bar layered above every screen.
      builder: (context, child) => Stack(
        children: [
          ?child,
          const Positioned(top: 0, left: 0, right: 0, child: OfflineBanner()),
        ],
      ),

      /*
       * Arabic-first (spec §32, §33).
       *
       * ar is listed first, so it is chosen for any device whose language is
       * not English. Directionality flows from the locale, and every screen is
       * laid out RTL-first and checked LTR — that ordering catches the bugs
       * that a translated-afterwards app ships with.
       */
      locale: const Locale('ar'),
      supportedLocales: Strings.supported,
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
    );
  }
}
