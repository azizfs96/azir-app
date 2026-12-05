import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show CurvedAnimation, Curves, Offset, SlideTransition, Tween;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../../features/auth/data/auth_repository.dart';
import 'transitions.dart';
import '../../features/auth/presentation/phone_screen.dart';
import '../../features/booking/data/booking_repository.dart';
import '../../features/booking/presentation/booking_flow_screen.dart';
import '../../features/booking/presentation/confirmation_screen.dart';
import '../../features/menu/cart_screen.dart';
import '../../features/grocery/grocery_categories_screen.dart';
import '../../features/grocery/grocery_category_screen.dart';
import '../../features/menu/order_repository.dart';
import '../../features/stores/presentation/stores_map_screen.dart';
import '../../features/menu/order_status_screen.dart';
import '../../features/menu/orders_screen.dart';
import '../../features/menu/invoice_screen.dart';
import '../../features/menu/addresses_screen.dart';
import '../../features/menu/profile_screen.dart';
import '../../features/grocery/smart_list_screen.dart';
import '../../features/menu/menu_search_screen.dart';
import '../../features/menu/cars_screen.dart';
import '../../features/menu/map_picker_screen.dart';
import '../../features/menu/notifications_screen.dart';
import '../../features/home/presentation/home_screen.dart';
import '../../features/qr_scanner/presentation/scanner_screen.dart';
import '../../features/stores/domain/storefront.dart';
import '../../features/stores/presentation/storefront_screen.dart';

/// Routing and deep links (spec §7, §38).
///
/// The path shape matches the public link exactly — wasla.sa/s/8F72K maps to
/// /s/8F72K — so an incoming Universal Link / App Link needs no translation.
///
/// NOTE what is absent (spec §46): there is no /search, /explore, /nearby or
/// /categories route. The app cannot navigate to a marketplace because none
/// exists.
/// Where /booking/confirmed may go, given what the route was handed.
///
/// A plain function rather than an inline closure so the crash it prevents —
/// `state.extra!` on a restored or hand-typed navigation — stays covered by a
/// unit test that needs no router at all.
String? confirmedRouteGuard(Object? extra) =>
    extra is BookingResult ? null : '/';

/// A deep link to navigate to as soon as the router can honour it — set when the
/// customer taps a push notification. Going through the router's own
/// refreshListenable makes the navigation reliable even on a cold launch, where
/// pushing directly is dropped before the first route settles.
final pendingDeepLink = ValueNotifier<String?>(null);

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/',
    refreshListenable: pendingDeepLink,
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const HomeScreen(),
      ),
      GoRoute(
        path: '/scan',
        builder: (context, state) => const ScannerScreen(),
      ),
      GoRoute(
        path: '/signin',
        builder: (context, state) => PhoneScreen(
          redirectTo: state.uri.queryParameters['next'],
        ),
      ),

      // THE DEEP LINK TARGET. Both a QR scan and a Universal Link land here.
      GoRoute(
        path: '/s/:token',
        pageBuilder: (context, state) => tabAwarePage(
          state,
          StorefrontScreen(
            token: state.pathParameters['token']!,
            // A scan or a link means the customer has this store; the map is
            // only browsing, so entering from there must not add it (the
            // owner's rule). Its card has an explicit button, and placing an
            // order adds it server-side anyway.
            remember: state.uri.queryParameters['from'] != 'map',
          ),
        ),
        routes: [
          GoRoute(
            path: 'cart',
            pageBuilder: (context, state) => tabAwarePage(
              state,
              CartScreen(token: state.pathParameters['token']!),
            ),
          ),
          GoRoute(
            path: 'categories',
            pageBuilder: (context, state) => tabAwarePage(
              state,
              GroceryCategoriesScreen(
                token: state.pathParameters['token']!,
                initialCategory: int.tryParse(state.uri.queryParameters['category'] ?? ''),
                featured: state.uri.queryParameters['featured'] == '1',
              ),
            ),
          ),
          // Supermarket: one category's products ("deals" = today's offers,
          // "featured" = the merchant's best sellers, "group?key=" = one of
          // the design's departments).
          GoRoute(
            path: 'category/:cid',
            builder: (context, state) => GroceryCategoryScreen(
              token: state.pathParameters['token']!,
              categoryId: int.tryParse(state.pathParameters['cid'] ?? ''),
              featured: state.pathParameters['cid'] == 'featured',
              deals: state.pathParameters['cid'] == 'deals',
              group: state.pathParameters['cid'] == 'group' ? state.uri.queryParameters['key'] : null,
            ),
          ),
          GoRoute(
            path: 'search',
            builder: (context, state) => MenuSearchScreen(
              token: state.pathParameters['token']!,
            ),
          ),
          // Supermarket: type a whole shopping list, pick the matches, add in one go.
          GoRoute(
            path: 'smart-list',
            builder: (context, state) => SmartListScreen(
              token: state.pathParameters['token']!,
            ),
          ),
          GoRoute(
            path: 'book',
            builder: (context, state) => BookingFlowScreen(
              token: state.pathParameters['token']!,
              preselectedService: state.extra as StoreService?,
            ),
          ),
        ],
      ),

      GoRoute(
        path: '/orders',
        pageBuilder: (context, state) => tabAwarePage(state, const OrdersScreen()),
      ),
      // The neighbourhood stores map. It is a full-screen layer over the
      // home, not a "next page": it rises from the bottom like a sheet and
      // drops back down on close (owner's pick, option 1).
      GoRoute(
        path: '/map',
        pageBuilder: (context, state) => CustomTransitionPage<void>(
          key: state.pageKey,
          child: const StoresMapScreen(),
          transitionDuration: const Duration(milliseconds: 380),
          reverseTransitionDuration: const Duration(milliseconds: 300),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curve = CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic);
            return SlideTransition(
              position: Tween(begin: const Offset(0, 1), end: Offset.zero).animate(curve),
              child: child,
            );
          },
        ),
      ),
      GoRoute(
        path: '/orders/:id',
        builder: (context, state) => OrderStatusScreen(
          orderId: int.parse(state.pathParameters['id']!),
          // Arriving straight from checkout (`?placed=1`) opens the screen on its
          // confirmation; reaching it from the orders list is plain tracking.
          justPlaced: state.uri.queryParameters['placed'] == '1',
          // Checkout hands over the order it just received, so the tracker
          // paints immediately instead of refetching behind a skeleton.
          initial: state.extra is OrderResult ? state.extra! as OrderResult : null,
        ),
      ),
      GoRoute(
        path: '/orders/:id/invoice',
        builder: (context, state) => InvoiceScreen(
          orderId: int.parse(state.pathParameters['id']!),
        ),
      ),
      GoRoute(
        path: '/profile',
        pageBuilder: (context, state) => tabAwarePage(state, const ProfileScreen()),
      ),
      GoRoute(
        path: '/addresses',
        builder: (context, state) => const AddressesScreen(),
      ),
      GoRoute(
        path: '/addresses/new',
        builder: (context, state) => MapPickerScreen(initialCenter: state.extra as LatLng?),
      ),
      // The launch flow's picker: open to guests (no sign-in), saves the pick
      // on the device as the default location and returns it to the sheet.
      GoRoute(
        path: '/location/pick',
        builder: (context, state) => MapPickerScreen(initialCenter: state.extra as LatLng?, forLaunch: true),
      ),
      GoRoute(
        path: '/cars',
        builder: (context, state) => const CarsScreen(),
      ),
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationsScreen(),
      ),

      GoRoute(
        path: '/booking/confirmed',
        // The booking arrives as route `extra`, which survives a normal
        // pushReplacement but NOT a process restart or a hand-typed deep
        // link — `state.extra!` crashed on those. With nothing to show, home
        // is the only honest destination.
        redirect: (context, state) => confirmedRouteGuard(state.extra),
        builder: (context, state) => ConfirmationScreen(
          booking: state.extra! as BookingResult,
        ),
      ),
    ],

    /*
     * Guest browsing (spec §6, revised): opening a store link — /s/:token — and
     * browsing its menu, search and cart needs NO sign-in. A customer scans or
     * taps a link and orders as far as the checkout button; identity is only
     * required to PLACE THE ORDER (gated in the cart's place-order handler) and
     * to reach the customer's own account screens below.
     *
     * Opening a store still tries to add it to My Stores, but that call is
     * fire-and-forget and simply no-ops for a guest (added later on sign-in).
     */
    redirect: (context, state) async {
      // A tapped notification asked to open a specific screen: honour it once,
      // then fall through to the normal auth checks for that destination.
      final pending = pendingDeepLink.value;
      if (pending != null && state.matchedLocation != pending) {
        pendingDeepLink.value = null;
        return pending;
      }

      final loc = state.matchedLocation;
      // NOTE: /s/:token (and its /cart, /search children) are intentionally
      // absent — those are open to guests. Only booking and the customer's own
      // account areas require an identity.
      final needsAuth = loc.endsWith('/book') ||
          loc.startsWith('/orders') ||
          loc == '/profile' ||
          loc.startsWith('/addresses') ||
          loc == '/cars' ||
          loc == '/notifications';
      if (!needsAuth) return null;

      final signedIn = await ref.read(authRepositoryProvider).isSignedIn();
      if (signedIn) return null;

      return '/signin?next=${Uri.encodeComponent(loc)}';
    },
  );
});
