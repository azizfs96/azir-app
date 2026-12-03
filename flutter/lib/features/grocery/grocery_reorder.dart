import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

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
///   │ photo│ │ photo│ │ photo│   ← 116pt white cards, 96×84 photo
///   │ name │ │ name │ │ name │     name 11/700 (2 lines), unit 10 grey
///   │ unit │ │ unit │ │ unit │
///   │ 9.95 ⊕│ │ … ⊕ │ │ … ⊕ │   ← price 13/800 + 28pt add
///   └──────┘ └──────┘ └──────┘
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
              onSeeAll: () => context.push('/orders'),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 190,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.symmetric(horizontal: Gr.pageX),
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 10),
              itemBuilder: (_, i) => _ReorderCard(token: token, item: items[i]),
            ),
          ),
        ],
      ),
    );
  }
}

/// `Product Card – Reorder`: 116pt wide, soft shadow, 20pt radius.
class _ReorderCard extends ConsumerWidget {
  const _ReorderCard({required this.token, required this.item});

  final String token;
  final MenuItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
        child: Container(
          width: 116,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), boxShadow: Gr.cardShadow),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 96,
                  height: 84,
                  child: item.image == null
                      ? const Icon(Icons.shopping_basket_outlined, size: 32, color: Gr.ink3)
                      : AppImage(url: logoUrlOf(item.image), fit: BoxFit.contain, placeholderColor: Colors.white),
                ),
              ),
              const SizedBox(height: 5),
              SizedBox(
                height: 30,
                child: Text(item.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: Gr.text(11, weight: 700, height: 1.35)),
              ),
              const SizedBox(height: 3),
              Text(item.unit ?? ' ', maxLines: 1, overflow: TextOverflow.ellipsis, style: Gr.text(10, color: Gr.ink3)),
              const Spacer(),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(item.price.toStringAsFixed(2), maxLines: 1, overflow: TextOverflow.ellipsis, style: Gr.text(13, weight: 800, color: Gr.primary)),
                  ),
                  GestureDetector(
                    key: const ValueKey('reorder-add'),
                    onTap: add,
                    child: Container(
                      width: 28,
                      height: 28,
                      decoration: BoxDecoration(color: orderable ? Gr.primary : Gr.surface2, shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: orderable
                          ? const GrIcon('plus', size: 15, color: Colors.white)
                          : const Icon(Icons.add_rounded, size: 16, color: Gr.ink3),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
