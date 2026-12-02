import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/core/localization/strings.dart';
import 'package:wasla/features/menu/menu_view.dart';
import 'package:wasla/features/stores/domain/menu.dart';

/// ============================================================================
/// THE MENU RENDERS LIKE JAHEZ (RestaurantEngine, R2)
///
///  · A top chip bar (best-sellers + each category) for navigation.
///  · Each section ALSO carries an inline header — the reference shows both.
///  · Best-sellers is a fixed 2-column grid; category items follow a
///    large(default) / compact-grid view toggle.
/// ============================================================================
void main() {
  Menu menu() => Menu.fromJson({
        'categories': [
          {
            'id': 1,
            'name': 'الحلويات',
            'items': [
              {'id': 1, 'name': 'بقلاوة', 'price': 99, 'is_featured': true, 'calories': 300,
                'description': 'حلوى شرقية'},
              {'id': 2, 'name': 'كنافة', 'price': 45},
            ],
          },
          {
            'id': 2,
            'name': 'المشروبات',
            'items': [
              {'id': 3, 'name': 'قهوة', 'price': 15},
            ],
          },
        ],
        'uncategorised': const [],
      });

  Future<void> pump(WidgetTester tester, {Menu? m}) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: Strings.supported,
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: Scaffold(
          // MenuView is a sliver (its filter bar pins), so it lives in a
          // CustomScrollView rather than a box scroll view.
          body: CustomScrollView(
            slivers: [
              MenuView(
                storeToken: 'ABC',
                menu: m ?? menu(),
                brand: Colors.black,
                s: const Strings(Locale('ar')),
              ),
            ],
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('a chip AND an inline header exist for each section', (tester) async {
    await pump(tester);

    // Best-sellers: one chip + one section header = two occurrences.
    expect(find.text('الأكثر مبيعاً'), findsNWidgets(2));
    // Each category likewise appears as a chip and a header.
    expect(find.text('الحلويات'), findsNWidgets(2));
    expect(find.text('المشروبات'), findsNWidgets(2));
  });

  testWidgets('all sections are visible at once (chips navigate, not filter)',
      (tester) async {
    await pump(tester);

    // Dishes from every category are on screen together.
    expect(find.text('كنافة'), findsOneWidget); // الحلويات
    expect(find.text('قهوة'), findsOneWidget); // المشروبات
    // The featured dish shows in the best-sellers grid AND its own category.
    expect(find.text('بقلاوة'), findsNWidgets(2));
  });

  testWidgets('default: best-sellers is a grid, categories are list rows', (tester) async {
    await pump(tester);

    // Only the featured dish is on a grid card (the best-sellers grid); the
    // categories default to list rows — the design system's default view.
    expect(find.byType(DishCard), findsOneWidget);
    // Grid cards show just name + price; calories live on the list row, and the
    // dish with calories is listed once in its category.
    expect(find.text('300 سعرة'), findsOneWidget);
    // The "menu items" head carries the view toggle (currently: switch to grid).
    expect(find.text('أصناف القائمة'), findsOneWidget);
    expect(find.byIcon(Icons.grid_view_rounded), findsOneWidget);
  });

  testWidgets('the toggle switches categories to the grid', (tester) async {
    await pump(tester);
    expect(find.byType(DishCard), findsOneWidget);

    await tester.ensureVisible(find.byIcon(Icons.grid_view_rounded));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.grid_view_rounded));
    await tester.pumpAndSettle();

    // Every category dish (3) joins the featured one on grid cards; grid cards
    // carry no calories, and the toggle now offers the list view back.
    expect(find.byType(DishCard), findsNWidgets(4));
    expect(find.text('300 سعرة'), findsNothing);
    expect(find.byIcon(Icons.view_agenda_outlined), findsOneWidget);
  });

  testWidgets('shows the empty state when there is no menu', (tester) async {
    await pump(tester, m: const Menu(categories: [], uncategorised: []));
    expect(find.text('لا يوجد منيو بعد'), findsOneWidget);
  });
}
