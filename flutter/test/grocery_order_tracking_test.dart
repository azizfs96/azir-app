import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:wasla/core/localization/strings.dart';
import 'package:wasla/features/grocery/grocery_order_tracking_screen.dart';
import 'package:wasla/features/menu/delivery_tracking_card.dart';
import 'package:wasla/features/menu/order_repository.dart';

/// The supermarket tracker (owner's Figma "Order Tracking" frames): each
/// status wears its own headline, pill and stage chip; cash-on-delivery is a
/// reminder before delivery and a receipt after; the items fold out of the
/// details card; cancel exists only while the order is merely placed.
void main() {
  OrderResult order(String status, {DateTime? out, DateTime? done, String? driver}) => OrderResult.fromJson({
        'id': 48217,
        'reference': '48217',
        'status': status,
        'total': 86.5,
        'subtotal': 81.5,
        'delivery_fee': 5,
        'fulfillment_type': 'delivery',
        'payment_method': 'cash_on_delivery',
        'prep_minutes': 25,
        'store': {'name': 'سوق البركة', 'token': 'MKT', 'type': 'supermarket'},
        'created_at': DateTime.now().subtract(const Duration(minutes: 20)).toIso8601String(),
        'accepted_at': DateTime.now().subtract(const Duration(minutes: 18)).toIso8601String(),
        'out_for_delivery_at': out?.toIso8601String(),
        'completed_at': done?.toIso8601String(),
        'delivery': {'address': 'المنزل · حي النرجس، شارع الأمير سعود'},
        if (driver != null) 'driver': {'name': driver, 'phone': '0500000000'},
        'items': [
          {'name': 'حليب المراعي 2 لتر', 'quantity': 2, 'line_total': 24},
          {'name': 'موز', 'quantity': 10, 'line_total': 57.5},
        ],
      });

  Future<({int refreshes, int cancels})> pump(WidgetTester tester, OrderResult o, {OrderTracking? tracking}) async {
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);

    var refreshes = 0;
    var cancels = 0;
    final router = GoRouter(routes: [
      GoRoute(
        path: '/',
        builder: (_, _) => GroceryOrderTrackingScreen(
          order: o,
          onRefresh: () async => refreshes++,
          onCancel: () async => cancels++,
        ),
      ),
      GoRoute(path: '/orders/:id/invoice', builder: (_, _) => const Scaffold(body: Text('INVOICE'))),
    ]);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          orderTrackingProvider.overrideWith((ref, id) async => tracking ?? OrderTracking.fromJson(const {'status': 'placed'})),
        ],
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
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    return (refreshes: refreshes, cancels: cancels);
  }

  /// The page is a lazy ListView: bring a lower card on screen before asserting on it.
  Future<void> reveal(WidgetTester tester, Finder finder) async {
    await tester.scrollUntilVisible(finder, 200, scrollable: find.byType(Scrollable).first);
    await tester.pump();
  }

  testWidgets('placed: received headline, stage 1 of 3, cash reminder and a cancel button', (tester) async {
    await pump(tester, order('placed'));

    expect(find.text('استلمنا طلبك'), findsOneWidget);
    expect(find.text('حالة الطلب'), findsNothing, reason: 'the steps live inside the hero card, without a header');
    expect(find.text('جاري التحضير'), findsWidgets);
    expect(find.textContaining('في انتظار'), findsNothing, reason: 'no progress bar before preparation starts');
    await reveal(tester, find.text('الدفع عند الاستلام'));
    expect(find.text('لا حاجة لأي دفع الآن، سنذكّرك عند خروج طلبك للتوصيل'), findsOneWidget);
    await reveal(tester, find.byKey(const ValueKey('grocery-cancel-order')));
    expect(find.text('المجموع الفرعي (12 منتج)'), findsNothing, reason: 'the design shows delivery details only once the order has left the store');
    expect(find.text('عرض الفاتورة'), findsNothing);
  });

  testWidgets('preparing: love headline and three stat tiles, no progress bar', (tester) async {
    await pump(tester, order('preparing'));

    expect(find.text('نجهّز طلبك بكل حب'), findsOneWidget);
    expect(find.textContaining('جارٍ تجهيز'), findsNothing);
    expect(find.text('25–35 د'), findsOneWidget);
    expect(find.text('86.50'), findsWidgets);
    expect(find.byKey(const ValueKey('grocery-cancel-order')), findsNothing);
  });

  testWidgets('on the way: driver card with call action, cash tip with the amount, projected arrival', (tester) async {
    final tracking = OrderTracking.fromJson({
      'status': 'out_for_delivery',
      'driver': {'name': 'محمد العتيبي', 'phone': '0500000000', 'vehicle': 'دراجة · أ ب ج 7284'},
      'eta_minutes': 12,
    });
    await pump(tester, order('out_for_delivery', out: DateTime.now().subtract(const Duration(minutes: 4)), driver: 'محمد العتيبي'), tracking: tracking);
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.text('طلبك في الطريق إليك'), findsOneWidget);
    expect(find.text('جاري التوصيل'), findsWidgets);
    expect(find.text('محمد العتيبي'), findsOneWidget);
    expect(find.text('دراجة · أ ب ج 7284'), findsOneWidget);
    expect(find.text('12 د'), findsOneWidget);
    await reveal(tester, find.text('محمد العتيبي'));
    expect(find.bySemanticsLabel('اتصال بالمندوب'), findsOneWidget);
    await reveal(tester, find.text('جهّز 86.50 ر.س نقدًا — المندوب يحمل فكّة حتى 100 ر.س'));
    await reveal(tester, find.text('المجموع الفرعي (12 منتج)'));
  });

  testWidgets('delivered: arrival headline, paid receipt with invoice link, delivery details', (tester) async {
    await pump(tester, order('completed', out: DateTime.now().subtract(const Duration(minutes: 10)), done: DateTime.now()));

    expect(find.text('وصل طلبك بالسلامة!'), findsOneWidget);
    expect(find.text('تم التوصيل'), findsWidgets);
    await reveal(tester, find.text('تم الدفع نقدًا'));
    expect(find.text('عرض الفاتورة'), findsOneWidget);
    await reveal(tester, find.text('المجموع الفرعي (12 منتج)'));
    expect(find.text('نقدًا عند الاستلام'), findsOneWidget);
  });

  testWidgets('cancelled: a plain headline, no progress and no stats', (tester) async {
    await pump(tester, order('cancelled'));

    expect(find.text('تم إلغاء الطلب'), findsOneWidget);
    expect(find.text('لم يُخصم أي مبلغ منك'), findsOneWidget);
    expect(find.textContaining('جارٍ تجهيز'), findsNothing);
    await reveal(tester, find.text('86.50'));
  });
}
