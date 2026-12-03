import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/core/localization/strings.dart';
import 'package:wasla/features/grocery/grocery_product_sheet.dart';
import 'package:wasla/features/menu/cart_controller.dart';
import 'package:wasla/features/stores/data/product_feed.dart';
import 'package:wasla/features/stores/data/store_repository.dart';
import 'package:wasla/features/stores/domain/menu.dart';
import 'package:wasla/features/stores/domain/storefront.dart';

/// The product details sheet (Figma "Product Details (Bottom Sheet)").
void main() {
  MenuItem product(int id, String name, {double price = 5, double? was, bool inStock = true, String? unit, int categoryId = 2}) =>
      MenuItem.fromJson({
        'id': id, 'name': name, 'price': price, 'category_id': categoryId, 'is_available': true, 'in_stock': inStock,
        if (unit != null) 'unit': unit,
        if (was != null) ...{'compare_at_price': was, 'discount_percent': (((was - price) / was) * 100).round()},
      });

  Future<ProviderContainer> pump(WidgetTester tester, MenuItem item, {List<MenuItem> similar = const []}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(overrides: [
      storeRepositoryProvider.overrideWithValue(_FakeStores(similar)),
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
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showGroceryProductSheet(context, token: 'MKT', item: item),
              child: const Text('OPEN'),
            ),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('OPEN'));
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets('shows the product, its discount and similar products, and adds the chosen quantity', (tester) async {
    final container = await pump(
      tester,
      product(1, 'عصير برتقال', price: 9.95, was: 11.5, unit: '1.4 لتر'),
      similar: [product(1, 'عصير برتقال'), product(2, 'عصير مانجو', price: 8.75), product(3, 'نكتار جوافا', price: 3.25)],
    );
    expect(tester.takeException(), isNull);

    expect(find.text('عصير برتقال'), findsOneWidget, reason: 'the product itself is not among the similar ones');
    expect(find.text('9.95'), findsOneWidget);
    expect(find.text('11.50'), findsOneWidget, reason: 'compare-at price');
    expect(find.text('خصم 13%'), findsOneWidget);
    expect(find.text('متوفر'), findsOneWidget);
    expect(find.text('1.4 لتر'), findsOneWidget);
    expect(find.text('منتجات مشابهة'), findsOneWidget);
    expect(find.text('عصير مانجو'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.add_rounded));
    await tester.pump();
    await tester.tap(find.text('أضف للسلة'));
    await tester.pumpAndSettle();
    expect(container.read(cartProvider).count, 2);
    expect(find.text('أضف للسلة'), findsNothing, reason: 'the sheet closes after adding');
  });

  testWidgets('a sold-out product cannot be added', (tester) async {
    final container = await pump(tester, product(1, 'بيض', inStock: false));
    expect(tester.takeException(), isNull);
    expect(find.text('غير متوفر'), findsOneWidget);
    await tester.tap(find.text('نفد'));
    await tester.pump();
    expect(container.read(cartProvider).count, 0);
  });
}

class _FakeStores implements StoreRepository {
  _FakeStores(this.similar);

  final List<MenuItem> similar;

  @override
  Future<Storefront> resolve(String token) => throw UnimplementedError();

  @override
  Future<ProductPage> items(ProductQuery query, {required int page}) async =>
      ProductPage(items: similar, total: similar.length, page: 1, hasMore: false);

  @override
  Future<List<Slot>> availability({required String storeToken, required int serviceId, required DateTime date, int? branchId, int? staffId}) async =>
      const [];
}
