import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/core/localization/strings.dart';
import 'package:wasla/features/auth/data/auth_repository.dart';
import 'package:wasla/features/grocery/grocery_reorder.dart';
import 'package:wasla/features/menu/cart_controller.dart';
import 'package:wasla/features/menu/order_repository.dart';
import 'package:wasla/features/stores/data/product_feed.dart';
import 'package:wasla/features/stores/data/store_repository.dart';
import 'package:wasla/features/stores/domain/menu.dart';
import 'package:wasla/features/stores/domain/storefront.dart';

/// "اطلب مرة ثانية" on the supermarket home (Figma Home v3 › Order Again).
void main() {
  Map<String, dynamic> product(int id, String name, {double price = 5, String? unit}) => {
        'id': id, 'name': name, 'price': price, 'category_id': 1, 'is_available': true, 'in_stock': true,
        if (unit != null) 'unit': unit,
      };

  OrderResult order(int id, String store, DateTime at, List<int> itemIds, {String status = 'completed'}) => OrderResult.fromJson({
        'id': id, 'reference': 'R$id', 'status': status, 'total': 10, 'created_at': at.toIso8601String(),
        'store': {'token': store, 'name': 'x', 'type': 'supermarket'},
        'items': [for (final i in itemIds) {'item_id': i, 'name': 'p$i', 'quantity': 1, 'line_total': 5}],
      });

  Storefront summaryStore() => Storefront.fromJson({
        'store': {'token': 'MKT', 'name': 'سوق البركة', 'type': 'supermarket'},
        'configuration': const <String, dynamic>{},
        'flow': const <dynamic>[], 'services': const <dynamic>[], 'staff': const <dynamic>[], 'branches': const <dynamic>[],
        'menu': {'item_count': 3, 'groups': const <dynamic>[], 'categories': const <dynamic>[], 'uncategorised': const <dynamic>[]},
      });

  Future<ProviderContainer> pump(WidgetTester tester, {required bool signedIn, required List<OrderResult> past, List<OrderResult> active = const []}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final catalogue = {
      1: MenuItem.fromJson(product(1, 'حليب المراعي', price: 11.5, unit: '2 لتر')),
      2: MenuItem.fromJson(product(2, 'كرواسون', price: 2.5)),
      3: MenuItem.fromJson(product(3, 'عصير برتقال', price: 9.95)),
    };
    final container = ProviderContainer(overrides: [
      isSignedInProvider.overrideWith((ref) async => signedIn),
      myOrdersProvider.overrideWith((ref, filter) async => filter == 'past' ? past : active),
      storeRepositoryProvider.overrideWithValue(_FakeStores(summaryStore(), catalogue)),
    ]);
    addTearDown(container.dispose);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: Strings.supported,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: const Scaffold(body: SingleChildScrollView(child: GroceryReorderSection(token: 'MKT'))),
      ),
    ));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('lists this store\'s previously ordered products, newest order first, and adds one to the cart', (tester) async {
    final container = await pump(
      tester,
      signedIn: true,
      past: [
        order(1, 'MKT', DateTime(2026, 11, 1), [1, 2]),
        order(2, 'MKT', DateTime(2026, 11, 20), [3, 1]),
        order(3, 'OTHER', DateTime(2026, 11, 25), [2]),
        order(4, 'MKT', DateTime(2026, 11, 28), [2], status: 'cancelled'),
      ],
    );
    expect(tester.takeException(), isNull);
    expect(find.text('اطلب مرة ثانية'), findsOneWidget);
    // Bubbles carry the photo and the price only (the name is the semantics label).
    expect(find.text('9.95 ر.س'), findsOneWidget, reason: 'juice');
    expect(find.text('11.50 ر.س'), findsOneWidget, reason: 'milk');
    expect(find.text('2.50 ر.س'), findsOneWidget, reason: 'croissant');
    expect(find.bySemanticsLabel(RegExp('عصير برتقال')), findsOneWidget);

    // Newest order's products lead: juice (order 2) before croissant (order 1).
    final juice = tester.getTopLeft(find.text('9.95 ر.س')).dx;
    final croissant = tester.getTopLeft(find.text('2.50 ر.س')).dx;
    expect(juice, greaterThan(croissant), reason: 'RTL: the first bubble is on the right');

    await tester.tap(find.byKey(const ValueKey('reorder-add')).first);
    await tester.pump();
    expect(container.read(cartProvider).count, 1);
  });

  testWidgets('hidden for guests', (tester) async {
    await pump(tester, signedIn: false, past: [order(1, 'MKT', DateTime(2026, 11, 1), [1])]);
    expect(find.text('اطلب مرة ثانية'), findsNothing);
  });

  testWidgets('hidden for customers without orders at this store', (tester) async {
    await pump(tester, signedIn: true, past: [order(1, 'OTHER', DateTime(2026, 11, 1), [1])]);
    expect(find.text('اطلب مرة ثانية'), findsNothing);
  });
}

class _FakeStores implements StoreRepository {
  _FakeStores(this.store, this.catalogue);

  final Storefront store;
  final Map<int, MenuItem> catalogue;

  @override
  Future<Storefront> resolve(String token) async => store;

  @override
  Future<ProductPage> items(ProductQuery query, {required int page}) async {
    final items = [for (final id in query.ids ?? const <int>[]) if (catalogue[id] != null) catalogue[id]!];
    return ProductPage(items: items, total: items.length, page: 1, hasMore: false);
  }

  @override
  Future<List<Slot>> availability({required String storeToken, required int serviceId, required DateTime date, int? branchId, int? staffId}) async =>
      const [];
}
