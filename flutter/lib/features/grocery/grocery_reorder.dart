import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/haptics.dart';
import '../../core/localization/strings.dart';
import '../../core/widgets/app_image.dart';
import '../auth/data/auth_repository.dart';
import '../menu/cart_controller.dart';
import '../menu/order_repository.dart';
import '../stores/data/product_feed.dart';
import '../stores/data/store_repository.dart';
import '../stores/domain/menu.dart';
import '../stores/presentation/store_avatar.dart';
import 'grocery_product_sheet.dart';
import 'grocery_theme.dart';
import 'grocery_widgets.dart';

/// ============================================================================
/// "اطلب مرة ثانية" — Figma "Supermarket – Home v3" › Order Again (115:955).
///
///   ↻ اطلب مرة ثانية                      عرض الكل ›
///   ┌──────┐ ┌──────┐ ┌──────┐
///   │ photo│ │ photo│ │ photo│   ← 98pt white cards, hairline border,
///   │⊕     │ │⊕     │ │⊕     │     white 30pt add button on the end corner
///   └──────┘ └──────┘ └──────┘
///   9.95 ر.س  52.95 ر.س  2.50 ر.س ← price 14/700
///
/// The products the signed-in customer has ordered before at THIS store, most
/// recent first, re-read from the live catalogue so the price, photo and
/// stock are today's. Hidden for guests and for customers with no orders here.
/// ============================================================================

/// At most this many products are shown.
const kReorderLimit = 12;

final previouslyOrderedProvider = FutureProvider.autoDispose.family<List<MenuItem>, String>((ref, token) async {
  if (!await ref.watch(isSignedInProvider.future)) return const [];

  final lists = await Future.wait([
    ref.watch(myOrdersProvider('active').future),
    ref.watch(myOrdersProvider('past').future),
  ]);
  final orders = [for (final l in lists) ...l]
    ..sort((a, b) => (b.createdAt ?? DateTime(0)).compareTo(a.createdAt ?? DateTime(0)));

  // Distinct product ids, newest order first, this store only.
  final ids = <int>[];
  for (final order in orders) {
    if (order.storeToken != token) continue;
    if (order.status == 'cancelled' || order.status == 'rejected') continue;
    for (final line in order.items) {
      final id = line.itemId;
      if (id != null && !ids.contains(id)) ids.add(id);
    }
    if (ids.length >= kReorderLimit) break;
  }
  if (ids.isEmpty) return const [];
  final wanted = ids.take(kReorderLimit).toList();

  // Today's product rows for those ids (a product the merchant removed is
  // simply gone from the strip).
  final menu = (await ref.watch(storefrontProvider(token).future)).menu;
  final byId = <int, MenuItem>{};
  if (menu == null || menu.isSummary) {
    final page = await ref.watch(storeRepositoryProvider).items(ProductQuery(token: token, ids: wanted, perPage: kReorderLimit), page: 1);
    for (final item in page.items) {
      byId[item.id] = item;
    }
  } else {
    for (final item in menu.allItems) {
      if (wanted.contains(item.id)) byId[item.id] = item;
    }
  }
  return [for (final id in wanted) if (byId[id] != null) byId[id]!];
});

/// The whole section (header + strip), including its top spacing; renders
/// nothing while loading, for guests, or when there is nothing to reorder.
class GroceryReorderSection extends ConsumerWidget {
  const GroceryReorderSection({super.key, required this.token, this.topGap = 24});

  final String token;
  final double topGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context);
    final items = ref.watch(previouslyOrderedProvider(token)).value ?? const <MenuItem>[];
    if (items.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.only(top: topGap),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gr.pageX),
            child: GrSectionHeader(
              title: s.groceryOrderAgain,
              size: 18,
              icon: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(color: Gr.lime, borderRadius: BorderRadius.circular(10)),
                child: const Icon(Icons.refresh_rounded, size: 18, color: Gr.onLime),
              ),
              // The design hides "see all" here (Figma 115:963, 2026-12-03).
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 132,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.symmetric(horizontal: Gr.pageX),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 12),
              itemBuilder: (_, i) => _ReorderItem(token: token, item: items[i]),
            ),
          ),
        ],
      ),
    );
  }
}

/// `Reorder Item` (Figma 130:955): a 98pt white card with a hairline border
/// holding the photo, a white 30pt add button on its bottom-end corner, and
/// the price underneath.
class _ReorderItem extends ConsumerWidget {
  const _ReorderItem({required this.token, required this.item});

  final String token;
  final MenuItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = Strings.of(context);
    final orderable = item.isOrderable;

    void add() {
      if (!orderable) return;
      ref.read(cartProvider.notifier).add(token, CartLine(item: item, selectedOptionIds: const {}, quantity: 1));
      AppHaptics.addedToCart();
    }

    return Semantics(
      button: true,
      label: '${item.name}, ${item.price}',
      child: GestureDetector(
        onTap: () => showGroceryProductSheet(context, token: token, item: item),
        behavior: HitTestBehavior.opaque,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 98,
              height: 98,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFFE5E8E3)),
              ),
              clipBehavior: Clip.antiAlias,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(9, 7, 9, 11),
                      child: item.image == null
                          ? const Icon(Icons.shopping_basket_outlined, size: 28, color: Gr.ink3)
                          : AppImage(url: logoUrlOf(item.image), fit: BoxFit.contain, placeholderColor: Colors.white),
                    ),
                  ),
                  PositionedDirectional(
                    end: 5,
                    top: 61,
                    child: GestureDetector(
                      key: const ValueKey('reorder-add'),
                      onTap: add,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.15), offset: const Offset(0, 2), blurRadius: 8)],
                        ),
                        alignment: Alignment.center,
                        child: GrIcon('plus', size: 16, color: orderable ? Gr.primary : Gr.ink3),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(Gr.price(item.price, s.sar), maxLines: 1, style: Gr.text(14, weight: 700)),
          ],
        ),
      ),
    );
  }
}
