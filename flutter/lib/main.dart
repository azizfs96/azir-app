import 'dart:async' show StreamSubscription, unawaited;

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';

import 'core/config/env.dart';
import 'core/localization/strings.dart';
import 'core/push/push_service.dart';
import 'core/router/app_router.dart';
import 'core/session_cache.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/offline_banner.dart';
import 'features/menu/delivery_tracking_card.dart';
import 'features/menu/order_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // A tester may have pointed this device at another server (hidden setting).
  await Env.loadOverride();
  // Test builds: look up the live address in the background; no-op otherwise.
  unawaited(Env.discover());

  // On the web, use real URL paths (azir.sa/s/TOKEN) instead of hash routing
  // (azir.sa/#/s/TOKEN). Without this the customer link never reaches the
  // /s/:token route and lands on the empty home screen. No-op off the web.
  if (kIsWeb) {
    usePathUrlStrategy();
  }

  runApp(const ProviderScope(child: WaslaApp()));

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
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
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
