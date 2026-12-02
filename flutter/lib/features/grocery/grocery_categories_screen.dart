import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/localization/strings.dart';
import '../../core/widgets/app_image.dart';
import '../menu/cart_controller.dart';
import '../stores/data/store_repository.dart';
import '../stores/domain/menu.dart';
import 'category_glyph.dart';
import 'grocery_category_screen.dart';
import 'grocery_nav_bar.dart';
import 'grocery_theme.dart';
import 'grocery_widgets.dart';

/// /s/:token/categories — Figma "Supermarket – Main Categories": the title
/// with the store's counts and the dark cart button, the search pill, the
/// first department as a featured dark-green card (two photos, "fresh daily"
/// chip, count, "shop now"), then "all departments" as a 3-column grid of
/// photo cards. A store without the design's groups (hand-typed categories)
/// gets the same grid with its own categories.
///
/// `?category=` / `?featured=1` open the category's product page directly
/// (older links and the home page's "see all").
class GroceryCategoriesScreen extends ConsumerWidget {
  const GroceryCategoriesScreen({super.key, required this.token, this.initialCategory, this.featured = false});

  final String token;
  final int? initialCategory;
  final bool featured;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (initialCategory != null || featured) {
      return GroceryCategoryScreen(token: token, categoryId: initialCategory, featured: featured);
    }

    final s = Strings.of(context);
    final store = ref.watch(storefrontProvider(token)).value;
    final menu = store?.menu ?? const Menu(categories: [], uncategorised: []);
    final groups = menu.groups.where((g) => g.itemCount > 0).toList();
    final categories = menu.categories.where((c) => c.count > 0).toList();
    final cart = ref.watch(cartForStoreProvider(token));

    final hero = groups.firstOrNull;
    final rest = groups.length > 1 ? groups.sublist(1) : const <MenuGroup>[];

    final width = MediaQuery.sizeOf(context).width;
    final cellW = (width - Gr.pageX * 2 - 12 * 2) / 3;
    final cellH = cellW + 8 + 13 * 1.25 * 2 + 11 * 1.25 + 4;

    void openGroup(MenuGroup g) => context.push('/s/$token/category/group?key=${g.key}');
    void openCategory(MenuCategory c) => context.push('/s/$token/category/${c.id}');

    return Scaffold(
      backgroundColor: Gr.bg,
      body: Stack(
        children: [
          CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(Gr.pageX, MediaQuery.paddingOf(context).top + 4, Gr.pageX, 0),
                sliver: SliverList.list(children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.groceryShopByCategory, style: Gr.text(26, weight: 800, height: 1.25)),
                            Text(
                              groups.isNotEmpty
                                  ? s.groceryGroupsSummary(groups.length, menu.totalItems)
                                  : s.groceryCategoriesSummary(categories.length, menu.totalItems),
                              style: Gr.text(13, color: Gr.ink3, height: 1.25),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      GrCircleButton(
                        icon: 'cart',
                        dark: true,
                        badge: cart.count,
                        onTap: () => context.push('/s/$token/cart'),
                        semanticLabel: s.cart,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  GrSearchPill(
                    hint: s.grocerySearchPlaceholder,
                    onTap: () => context.push('/s/$token/search'),
                    onFilter: () => context.push('/s/$token/search'),
                  ),
                  if (hero != null) ...[
                    const SizedBox(height: 16),
                    _FeaturedGroupCard(group: hero, s: s, onTap: () => openGroup(hero)),
                  ],
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Expanded(child: Text(s.groceryAllCategories, style: Gr.text(18, weight: 800, height: 1.25))),
                      Text(
                        groups.isNotEmpty ? s.groceryGroupsCount(rest.length) : s.groceryGroupsCount(categories.length),
                        style: Gr.text(13, color: Gr.ink3),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                ]),
              ),
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: Gr.pageX),
                sliver: SliverGrid(
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 3,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 18,
                    mainAxisExtent: cellH,
                  ),
                  delegate: groups.isNotEmpty
                      ? SliverChildBuilderDelegate(
                          (_, i) => GrPhotoCard(
                            photo: rest[i].photo,
                            name: rest[i].name,
                            count: s.groceryProductsCountShort(rest[i].itemCount),
                            emoji: categoryGlyph(rest[i].name),
                            onTap: () => openGroup(rest[i]),
                          ),
                          childCount: rest.length,
                        )
                      : SliverChildBuilderDelegate(
                          (_, i) => GrPhotoCard(
                            photo: categories[i].photo ?? categories[i].image,
                            name: categories[i].name,
                            count: s.groceryProductsCountShort(categories[i].count),
                            emoji: categoryGlyph(categories[i].name),
                            onTap: () => openCategory(categories[i]),
                          ),
                          childCount: categories.length,
                        ),
                ),
              ),
              SliverToBoxAdapter(
                child: SizedBox(height: groceryBottomClearance(context, hasCart: !cart.isEmpty)),
              ),
            ],
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!cart.isEmpty) ...[GroceryCartBar(token: token), const SizedBox(height: 12)],
                GroceryNavBar(token: token, active: GroceryTab.categories),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Figma "Featured – Fruits & Vegetables": a dark-green card with two tilted
/// photo tiles on the start side, a lime "fresh daily" chip, the department
/// name in white, its product count and a lime "shop now" pill.
class _FeaturedGroupCard extends StatelessWidget {
  const _FeaturedGroupCard({required this.group, required this.s, required this.onTap});

  final MenuGroup group;
  final Strings s;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final photo = group.photo;
    // The design shows two photos for this card; the second is the group's
    // companion image when the server ships it (…_b.jpg), else the same photo.
    final second = photo?.replaceFirst(RegExp(r'_a\.jpg$'), '_b.jpg');
    Widget tile(String? url, double angle) => Transform.rotate(
          angle: angle,
          child: Container(
            width: 92,
            height: 92,
            decoration: BoxDecoration(color: Gr.surface, borderRadius: BorderRadius.circular(18), boxShadow: Gr.cardShadow),
            clipBehavior: Clip.antiAlias,
            child: url == null
                ? const SizedBox.shrink()
                : Padding(
                    padding: const EdgeInsets.all(6),
                    child: AppImage(url: url, fit: BoxFit.contain, placeholderColor: Gr.surface, error: const SizedBox.shrink()),
                  ),
          ),
        );

    return GestureDetector(
      onTap: onTap,
      child: Container(
        height: 150,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(Gr.rHero),
          gradient: const LinearGradient(
            begin: AlignmentDirectional.centerStart,
            end: AlignmentDirectional.centerEnd,
            colors: [Color(0xFF0E3B2E), Color(0xFF1C6A4F)],
          ),
          boxShadow: Gr.heroShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          children: [
            PositionedDirectional(
              end: -40,
              top: -40,
              child: Container(
                width: 160,
                height: 160,
                decoration: BoxDecoration(shape: BoxShape.circle, color: Colors.white.withValues(alpha: 0.06)),
              ),
            ),
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(18, 16, 18, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                          decoration: BoxDecoration(color: Gr.lime, borderRadius: BorderRadius.circular(Gr.pill)),
                          child: Text(s.groceryFreshDaily, style: Gr.text(11, weight: 700, color: Gr.onLime)),
                        ),
                        const SizedBox(height: 8),
                        Text(group.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Gr.text(20, weight: 800, color: Colors.white, height: 1.25)),
                        Text(s.groceryProductsCountShort(group.itemCount), style: Gr.text(12, color: Colors.white.withValues(alpha: 0.75), height: 1.25)),
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                          decoration: BoxDecoration(color: Gr.lime, borderRadius: BorderRadius.circular(Gr.pill)),
                          child: Text(s.groceryShopNow, style: Gr.text(13, weight: 700, color: Gr.onLime)),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  SizedBox(
                    width: 130,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        PositionedDirectional(start: 0, child: tile(second, -0.12)),
                        PositionedDirectional(end: 0, child: tile(photo, 0.1)),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
