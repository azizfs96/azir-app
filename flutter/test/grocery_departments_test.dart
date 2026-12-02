import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wasla/core/localization/strings.dart';
import 'package:wasla/features/grocery/grocery_categories_screen.dart';
import 'package:wasla/features/grocery/grocery_category_screen.dart';
import 'package:wasla/features/grocery/grocery_storefront.dart';
import 'package:wasla/features/stores/data/product_feed.dart';
import 'package:wasla/features/stores/data/store_repository.dart';
import 'package:wasla/features/stores/domain/menu.dart';
import 'package:wasla/features/stores/domain/storefront.dart';

/// A supermarket whose storefront payload is a SUMMARY (departments with
/// counts, categories without products) and whose products come paged from
/// the store's items endpoint.
void main() {
  Map<String, dynamic> product(int id, String name, {int? categoryId, double price = 5, double? was}) => {
        'id': id, 'name': name, 'price': price, 'category_id': categoryId, 'is_available': true, 'in_stock': true,
        if (was != null) ...{'compare_at_price': was, 'discount_percent': (((was - price) / was) * 100).round()},
      };

  Storefront summaryStore() => Storefront.fromJson({
        'store': {'token': 'MKT', 'name': 'سوق البركة', 'type': 'supermarket'},
        'configuration': const <String, dynamic>{},
        'flow': const <dynamic>[],
        'services': const <dynamic>[],
        'staff': const <dynamic>[],
        'branches': const <dynamic>[],
        'menu': {
          'item_count': 300,
          'groups': [
            {'key': 'fruits_vegetables', 'name': 'الخضار والفواكه', 'photo': null, 'item_count': 49},
            {'key': 'beverages', 'name': 'مشروبات', 'photo': null, 'item_count': 81},
            {'key': 'pets', 'name': 'حيوانات أليفة', 'photo': null, 'item_count': 0},
          ],
          'categories': [
            {'id': 1, 'name': 'الخضار والفواكه', 'item_count': 49, 'group': {'key': 'fruits_vegetables', 'name': 'الخضار والفواكه'}},
            {'id': 2, 'name': 'العصائر', 'item_count': 30, 'group': {'key': 'beverages', 'name': 'مشروبات'}},
            {'id': 3, 'name': 'الماء والثلج', 'item_count': 51, 'group': {'key': 'beverages', 'name': 'مشروبات'}},
          ],
          'uncategorised': const <dynamic>[],
          'featured': [product(10, 'موز مميز', categoryId: 1)],
          'deals': [product(20, 'عصير برتقال', categoryId: 2, price: 8, was: 10)],
        },
      });

  Future<ProviderContainer> pump(WidgetTester tester, Widget home, {ProductPage Function(ProductQuery, int)? items}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    final store = summaryStore();
    final container = ProviderContainer(overrides: [
      storeRepositoryProvider.overrideWithValue(_FakeStores(store, items)),
    ]);
    addTearDown(container.dispose);
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      GoRoute(path: '/s/:token/category/:cid', builder: (_, s) => Scaffold(body: Text('CATEGORY ${s.pathParameters['cid']} ${s.uri.queryParameters['key'] ?? ''}'))),
      GoRoute(path: '/s/:token/categories', builder: (_, _) => const Scaffold(body: Text('CATEGORIES'))),
      GoRoute(path: '/s/:token/search', builder: (_, _) => const Scaffold(body: Text('SEARCH'))),
      GoRoute(path: '/s/:token/cart', builder: (_, _) => const Scaffold(body: Text('CART'))),
      GoRoute(path: '/s/:token/smart-list', builder: (_, _) => const Scaffold(body: Text('SMART'))),
    ]);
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
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return container;
  }

  testWidgets('the home shows the departments and the server-picked strips, not every category', (tester) async {
    final store = summaryStore();
    await pump(tester, Scaffold(body: GroceryStorefront(store: store, s: const Strings(Locale('ar')), token: 'MKT', onShare: () {})));

    expect(find.text('مشروبات'), findsWidgets, reason: 'department tile');
    expect(find.text('الخضار والفواكه'), findsWidgets);
    expect(find.text('حيوانات أليفة'), findsNothing, reason: 'empty departments are hidden');
    expect(find.text('عروض اليوم'), findsWidgets);
    expect(find.text('عصير برتقال'), findsOneWidget, reason: 'the deals strip comes from the server');
    expect(find.text('الأكثر مبيعاً'), findsWidgets);
    expect(find.text('موز مميز'), findsOneWidget);
    expect(find.text('العصائر'), findsNothing, reason: 'no per-category sections in summary mode');

    await tester.tap(find.text('مشروبات').first);
    await tester.pumpAndSettle();
    expect(find.text('CATEGORY group beverages'), findsOneWidget);
  });

  testWidgets('the departments screen leads with the first department and grids the rest', (tester) async {
    await pump(tester, const GroceryCategoriesScreen(token: 'MKT'));

    expect(find.text('13 قسم • أكثر من 300 منتج'), findsNothing);
    expect(find.text('2 قسم • أكثر من 300 منتج'), findsOneWidget);
    expect(find.text('الخضار والفواكه'), findsOneWidget, reason: 'the featured card');
    expect(find.text('طازج يوميًا'), findsOneWidget);
    expect(find.text('كل الأقسام'), findsOneWidget);
    expect(find.text('مشروبات'), findsOneWidget);
    expect(find.text('81 منتج'), findsOneWidget);

    await tester.tap(find.text('مشروبات'));
    await tester.pumpAndSettle();
    expect(find.text('CATEGORY group beverages'), findsOneWidget);
  });

  testWidgets('a department page pages its products from the server and narrows by sub-category', (tester) async {
    final calls = <ProductQuery>[];
    await pump(
      tester,
      const GroceryCategoryScreen(token: 'MKT', group: 'beverages'),
      items: (query, page) {
        calls.add(query);
        if (query.categoryId == 3) {
          return ProductPage(items: [MenuItem.fromJson(product(31, 'ماء نقي', categoryId: 3))], total: 1, page: 1, hasMore: false);
        }
        return ProductPage(
          items: [
            MenuItem.fromJson(product(21, 'عصير تفاح', categoryId: 2)),
            MenuItem.fromJson(product(32, 'ثلج', categoryId: 3)),
          ],
          total: 81,
          page: page,
          // Two pages: the grid asks for the second one by itself.
          hasMore: page < 2,
        );
      },
    );
    await tester.pumpAndSettle();

    expect(calls.first.group, 'beverages');
    expect(calls.where((q) => q.group == 'beverages').length, 2, reason: 'the second page was fetched automatically');
    expect(find.text('مشروبات'), findsOneWidget, reason: 'title');
    expect(find.text('عصير تفاح'), findsNWidgets(2), reason: 'both pages are on screen');
    expect(find.text('81 منتج'), findsOneWidget);
    // More pages exist: the grid keeps loading as it scrolls (no "show more" tap).
    expect(find.textContaining('عرض المزيد'), findsNothing);
    expect(calls.length, greaterThanOrEqualTo(1));

    // Narrow to one sub-category: a new query, its own first page.
    await tester.tap(find.text('الماء والثلج'));
    await tester.pumpAndSettle();
    expect(calls.last.categoryId, 3);
    expect(find.text('ماء نقي'), findsOneWidget);
    expect(find.text('عصير تفاح'), findsNothing);
  });
}

class _FakeStores implements StoreRepository {
  _FakeStores(this.store, this.pages);

  final Storefront store;
  final ProductPage Function(ProductQuery, int)? pages;

  @override
  Future<Storefront> resolve(String token) async => store;

  @override
  Future<ProductPage> items(ProductQuery query, {required int page}) async =>
      pages?.call(query, page) ?? const ProductPage(items: [], total: 0, page: 1, hasMore: false);

  @override
  Future<List<Slot>> availability({required String storeToken, required int serviceId, required DateTime date, int? branchId, int? staffId}) async =>
      const [];
}
