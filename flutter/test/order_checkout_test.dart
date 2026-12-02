import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:wasla/core/localization/strings.dart';
import 'package:wasla/features/menu/cart_controller.dart';
import 'package:wasla/features/menu/delivery_selection.dart';
import 'package:wasla/features/menu/cart_screen.dart';
import 'package:wasla/features/menu/order_repository.dart';
import 'package:wasla/features/stores/data/store_repository.dart';
import 'package:wasla/features/stores/domain/menu.dart';
import 'package:wasla/features/stores/domain/storefront.dart';

/// ============================================================================
/// CHECKOUT (RestaurantEngine, R3) — placing an order from the cart.
///
/// The cart footer must submit only INTENTS (item id, option ids, quantity),
/// clear the cart on success, and route to tracking. It must never trust its
/// own total — the placed order's total comes back from the server.
/// ============================================================================
class _FakeOrderRepository implements OrderRepository {
  _FakeOrderRepository({
    this.fail = false,
    this.throwConnection = false,
    this.activeOrders = const [],
    this.gate,
  });

  /// Throw a plain (server-known) failure — the order was NOT created.
  bool fail;

  /// Throw a mid-flight connection timeout — the result is UNKNOWN.
  bool throwConnection;

  /// What `myOrders('active')` returns, so the reconcile path can find (or not
  /// find) the order a dropped connection may have created.
  List<OrderResult> activeOrders;

  /// When set, `place` waits on this before returning — lets a test hold the
  /// submission open to inspect the in-flight (sending) state.
  final Future<void>? gate;

  int placeCalls = 0;
  Map<String, dynamic>? lastBody;

  @override
  Future<OrderResult> place({
    required String storeToken,
    required String fulfillmentType,
    required List<CartLine> lines,
    String? notes,
    String? tableNumber,
    int? addressId,
    int? carId,
    int? branchId,
    int? partySize,
  }) async {
    placeCalls++;
    lastBody = {
      'store_token': storeToken,
      'fulfillment_type': fulfillmentType,
      'table_number': tableNumber,
      'address_id': addressId,
      'branch_id': branchId,
      'party_size': partySize,
      'notes': notes,
      'items': [
        for (final l in lines)
          {'item_id': l.item.id, 'quantity': l.quantity, 'option_ids': l.selectedOptionIds.toList()},
      ],
    };
    if (gate != null) await gate;
    if (throwConnection) {
      throw DioException(
        requestOptions: RequestOptions(path: '/orders'),
        type: DioExceptionType.receiveTimeout,
      );
    }
    if (fail) throw Exception('boom');
    return const OrderResult(
      id: 7, reference: 'WSL-7', status: 'placed', total: 41, storeToken: 'ABC');
  }

  @override
  Future<OrderResult> get(int id) async =>
      const OrderResult(id: 7, reference: 'WSL-7', status: 'placed', total: 41);

  @override
  Future<List<OrderResult>> myOrders(String filter) async => activeOrders;

  @override
  Future<OrderResult> cancel(int id) async =>
      const OrderResult(id: 7, reference: 'WSL-7', status: 'cancelled', total: 41);
}

void main() {
  MenuItem burger() => MenuItem.fromJson({
        'id': 1, 'name': 'برجر', 'price': 30,
        'option_groups': [
          {'id': 10, 'name': 'الحجم', 'min_select': 1, 'max_select': 1,
            'options': [{'id': 100, 'name': 'وسط', 'price_delta': 0}]},
        ],
      });

  Future<(ProviderContainer, _FakeOrderRepository, GoRouter)> pumpCart(
    WidgetTester tester, {
    bool fail = false,
    _FakeOrderRepository? repo,
  }) async {
    // Sign-in is required only at checkout (guest browsing before that). These
    // tests exercise the placed-order path, so seed a token: the gate passes and
    // _place() proceeds instead of routing to sign-in.
    SharedPreferences.setMockInitialValues({'wasla.token': 'test-token'});
    final orderRepo = repo ?? _FakeOrderRepository(fail: fail);
    // A restaurant storefront whose fulfilment pills the cart renders from.
    final store = Storefront.fromJson({
      'store': {'token': 'ABC', 'name': 'برجر', 'type': 'restaurant', 'currency': 'SAR'},
      'configuration': {'order_pickup': true, 'order_dine_in': true},
      'flow': [
        {'step': 'menu', 'required': true},
        {'step': 'cart', 'required': true},
      ],
      'branches': const [],
    });
    final container = ProviderContainer(overrides: [
      orderRepositoryProvider.overrideWithValue(orderRepo),
      storefrontProvider('ABC').overrideWith((ref) async => store),
    ]);
    addTearDown(container.dispose);

    // Pre-fill the cart for store ABC.
    container.read(cartProvider.notifier).add(
          'ABC',
          CartLine(item: burger(), selectedOptionIds: {100}, quantity: 1),
        );

    final router = GoRouter(
      initialLocation: '/s/ABC/cart',
      routes: [
        GoRoute(path: '/s/:token/cart', builder: (_, _) => const CartScreen(token: 'ABC')),
        GoRoute(path: '/orders/:id', builder: (_, state) =>
            Scaffold(body: Text('TRACK_${state.pathParameters['id']}'))),
      ],
    );

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('ar'),
        supportedLocales: Strings.supported,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
      ),
    ));
    await tester.pumpAndSettle();
    return (container, orderRepo, router);
  }

  testWidgets('placing an order submits intents, clears the cart, tracks it',
      (tester) async {
    final (container, repo, _) = await pumpCart(tester);

    await tester.tap(find.text('إتمام الطلب'));
    await tester.pumpAndSettle();

    // Submitted the right intent — item id + option ids + quantity, pickup.
    expect(repo.lastBody!['fulfillment_type'], 'pickup');
    expect((repo.lastBody!['items'] as List).single, {
      'item_id': 1, 'quantity': 1, 'option_ids': [100],
    });

    // Cart cleared and routed to tracking.
    expect(container.read(cartProvider).isEmpty, isTrue);
    expect(find.text('TRACK_7'), findsOneWidget);
  });

  testWidgets('choosing dine-in sends the fulfillment type and party size', (tester) async {
    final (container, repo, _) = await pumpCart(tester);

    await tester.tap(find.text('داخل المطعم'));
    await tester.pumpAndSettle();
    // Party size is mandatory for dine-in.
    container.read(partySizeProvider.notifier).set(3);
    await tester.tap(find.text('إتمام الطلب'));
    await tester.pumpAndSettle();

    expect(repo.lastBody!['fulfillment_type'], 'dine_in');
    expect(repo.lastBody!['party_size'], 3);
  });

  testWidgets('dine-in without a party size is blocked and explained', (tester) async {
    final (container, repo, _) = await pumpCart(tester);

    await tester.tap(find.text('داخل المطعم'));
    await tester.pumpAndSettle();
    // No party size chosen.
    await tester.tap(find.text('إتمام الطلب'));
    await tester.pumpAndSettle();

    expect(find.text('حدد عدد الأشخاص أولاً'), findsOneWidget);
    expect(repo.placeCalls, 0, reason: 'No order is placed until a party size is set.');
    expect(container.read(cartProvider).isEmpty, isFalse);
  });

  testWidgets('a failed placement keeps the cart and shows an error', (tester) async {
    final (container, _, _) = await pumpCart(tester, fail: true);

    await tester.tap(find.text('إتمام الطلب'));
    await tester.pumpAndSettle();

    expect(find.text('تعذّر إتمام الطلب. حاول مرة أخرى.'), findsOneWidget);
    expect(container.read(cartProvider).isEmpty, isFalse, reason: 'A failed order must not lose the cart.');
    expect(find.text('TRACK_7'), findsNothing);
  });

  testWidgets('a guest is sent to sign in at checkout, keeping the cart',
      (tester) async {
    // No token: browsing and cart-building are open to guests; sign-in is
    // required ONLY when they commit to the order.
    SharedPreferences.setMockInitialValues({});
    final repo = _FakeOrderRepository();
    final store = Storefront.fromJson({
      'store': {'token': 'ABC', 'name': 'برجر', 'type': 'restaurant', 'currency': 'SAR'},
      'configuration': {'order_pickup': true, 'order_dine_in': true},
      'flow': [
        {'step': 'menu', 'required': true},
        {'step': 'cart', 'required': true},
      ],
      'branches': const [],
    });
    final container = ProviderContainer(overrides: [
      orderRepositoryProvider.overrideWithValue(repo),
      storefrontProvider('ABC').overrideWith((ref) async => store),
    ]);
    addTearDown(container.dispose);
    container.read(cartProvider.notifier).add(
          'ABC',
          CartLine(item: burger(), selectedOptionIds: {100}, quantity: 1),
        );

    var wentToSignIn = false;
    final router = GoRouter(
      initialLocation: '/s/ABC/cart',
      routes: [
        GoRoute(path: '/s/:token/cart', builder: (_, _) => const CartScreen(token: 'ABC')),
        GoRoute(path: '/signin', builder: (_, _) {
          wentToSignIn = true;
          return const Scaffold(body: Text('SIGNIN'));
        }),
        GoRoute(path: '/orders/:id', builder: (_, state) =>
            Scaffold(body: Text('TRACK_${state.pathParameters['id']}'))),
      ],
    );
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        routerConfig: router,
        locale: const Locale('ar'),
        supportedLocales: Strings.supported,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('إتمام الطلب'));
    await tester.pumpAndSettle();

    expect(wentToSignIn, isTrue, reason: 'Guest checkout must route to sign-in.');
    expect(repo.lastBody, isNull, reason: 'No order is placed before sign-in.');
    expect(container.read(cartProvider).isEmpty, isFalse, reason: 'The cart survives the sign-in detour.');
  });

  testWidgets('while sending, the button shows progress and blocks a second submit',
      (tester) async {
    final gate = Completer<void>();
    final repo = _FakeOrderRepository(gate: gate.future);
    final (_, r, _) = await pumpCart(tester, repo: repo);

    await tester.tap(find.byType(FilledButton));
    await tester.pump(); // enter the sending state (place() is held open by the gate)

    expect(find.textContaining('جارٍ إرسال الطلب'), findsOneWidget,
        reason: 'The button reflects that the order is being sent.');

    // A second tap while the submission is in flight must not enqueue another.
    await tester.tap(find.byType(FilledButton));
    await tester.pump();

    gate.complete();
    await tester.pumpAndSettle();

    expect(r.placeCalls, 1, reason: 'Double-submit is prevented.');
    expect(find.text('TRACK_7'), findsOneWidget);
  });

  testWidgets('an unknown result opens the order that was created, not a duplicate',
      (tester) async {
    // The connection dropped after sending, but the order WAS created — it shows
    // up among the active orders with the same line-up.
    final created = OrderResult(
      id: 42,
      reference: 'WSL-42',
      status: 'placed',
      total: 41,
      storeToken: 'ABC',
      createdAt: DateTime.now(),
      items: const [
        OrderLineResult(name: 'برجر', quantity: 1, lineTotal: 30, itemId: 1, optionIds: [100]),
      ],
    );
    final repo = _FakeOrderRepository(throwConnection: true, activeOrders: [created]);
    final (container, r, _) = await pumpCart(tester, repo: repo);

    await tester.tap(find.text('إتمام الطلب'));
    await tester.pumpAndSettle();

    expect(find.text('TRACK_42'), findsOneWidget, reason: 'It opens the order that already exists.');
    expect(r.placeCalls, 1, reason: 'It reconciles instead of re-sending.');
    expect(container.read(cartProvider).isEmpty, isTrue);
  });

  testWidgets('an unknown result with no matching order keeps the cart and explains',
      (tester) async {
    final repo = _FakeOrderRepository(throwConnection: true, activeOrders: const []);
    final (container, _, _) = await pumpCart(tester, repo: repo);

    await tester.tap(find.text('إتمام الطلب'));
    await tester.pumpAndSettle();

    expect(find.textContaining('ضعف الاتصال'), findsOneWidget,
        reason: 'The connection failure is explained near the button.');
    expect(container.read(cartProvider).isEmpty, isFalse, reason: 'Nothing was lost.');
    expect(find.text('TRACK_7'), findsNothing);
  });
}
