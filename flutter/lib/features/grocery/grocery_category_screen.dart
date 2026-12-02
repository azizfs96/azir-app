import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/haptics.dart';
import '../../core/localization/strings.dart';
import '../menu/cart_controller.dart';
import '../stores/data/product_feed.dart';
import '../stores/data/store_repository.dart';
import '../stores/domain/menu.dart';
import 'grocery_nav_bar.dart';
import 'grocery_product_card.dart';
import 'grocery_theme.dart';
import 'grocery_widgets.dart';

/// /s/:token/category/:id — Figma "Supermarket – Category": back and search
/// circles around a centred title, a sort pill with the product count, a row
/// of chips to narrow down ("all" first, then the department's sub-categories),
/// a 3-column grid of compact cards paged from the server with a "show more"
/// pill, and the cart bar.
///
/// Opened on a department (`group`), one sub-category (`categoryId`), the
/// deals or the best sellers. Products always come from the store's paged
/// endpoint; the storefront payload only knows the categories.
class GroceryCategoryScreen extends ConsumerStatefulWidget {
  const GroceryCategoryScreen({
    super.key,
    required this.token,
    this.categoryId,
    this.group,
    this.featured = false,
    this.deals = false,
  });

  final String token;
  final int? categoryId;

  /// One of the design's departments (its key), e.g. `beverages`.
  final String? group;

  /// Open on the merchant's featured picks ("best sellers").
  final bool featured;

  /// Open on the discounted products ("today's offers").
  final bool deals;

  @override
  ConsumerState<GroceryCategoryScreen> createState() =>
      _GroceryCategoryScreenState();
}

class _GroceryCategoryScreenState extends ConsumerState<GroceryCategoryScreen> {
  /// Which chip is active: a category id, or null for the whole department /
  /// deals / best sellers the screen was opened on.
  late int? _category = widget.categoryId;
  ProductSort _sort = ProductSort.bestSelling;

  String _sortLabel(Strings s, ProductSort sort) => switch (sort) {
    ProductSort.bestSelling => s.grocerySortBestSelling,
    ProductSort.priceAsc => s.grocerySortPriceLow,
    ProductSort.priceDesc => s.grocerySortPriceHigh,
    ProductSort.discount => s.grocerySortDiscount,
  };

  Future<void> _pickSort(Strings s) async {
    AppHaptics.tick();
    final picked = await showModalBottomSheet<ProductSort>(
      context: context,
      backgroundColor: Gr.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(s.grocerySortBy, style: Gr.text(18, weight: 800)),
              const SizedBox(height: 8),
              for (final opt in ProductSort.values)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    _sortLabel(s, opt),
                    style: Gr.text(14, weight: opt == _sort ? 700 : 500),
                  ),
                  trailing: opt == _sort
                      ? const Icon(Icons.check_rounded, color: Gr.primary)
                      : null,
                  onTap: () => Navigator.of(context).pop(opt),
                ),
            ],
          ),
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _sort = picked);
  }

  /// Asks for the next page once per page: the grid builds the trailing
  /// cards as they scroll into view, so this fires right before the end.
  void _loadMoreSoon(ProductQuery query, ProductFeed? feed) {
    if (feed == null || !feed.hasMore || feed.loadingMore) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(productFeedProvider(query).notifier).loadMore();
    });
  }

  /// The department this screen lives in: given, or the opened category's.
  String? _groupKey(Menu menu) =>
      widget.group ??
      menu.categories
          .where((c) => c.id == widget.categoryId)
          .firstOrNull
          ?.groupKey;

  ProductQuery _query(Menu menu) {
    final sort =
        _sort == ProductSort.bestSelling && (widget.deals || widget.featured)
        ? null
        : _sort;
    if (_category != null) {
      return ProductQuery(
        token: widget.token,
        categoryId: _category,
        sort: sort,
      );
    }
    if (widget.deals) {
      return ProductQuery(token: widget.token, deals: true, sort: sort);
    }
    if (widget.featured) {
      return ProductQuery(token: widget.token, featured: true, sort: sort);
    }
    final group = _groupKey(menu);
    return ProductQuery(token: widget.token, group: group, sort: sort);
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final store = ref.watch(storefrontProvider(widget.token)).value;
    final menu = store?.menu ?? const Menu(categories: [], uncategorised: []);
    final glyphOf = glyphByCategory(menu);
    final cart = ref.watch(cartForStoreProvider(widget.token));

    final groupKey = _groupKey(menu);
    final group = menu.groups.where((g) => g.key == groupKey).firstOrNull;
    // The chips: the department's sub-categories (or every category when the
    // store has no departments and nothing narrower was asked for).
    final chips = groupKey != null
        ? menu.categories
              .where((c) => c.groupKey == groupKey && c.count > 0)
              .toList()
        : (widget.deals || widget.featured
              ? const <MenuCategory>[]
              : menu.categories.where((c) => c.count > 0).toList());
    final current = menu.categories.where((c) => c.id == _category).firstOrNull;

    final title = widget.deals && _category == null
        ? s.groceryTodayOffers
        : widget.featured && _category == null
        ? s.groceryBestSellers
        : current?.name ?? group?.name ?? s.groceryAllProducts;

    final query = _query(menu);
    final feed = ref.watch(productFeedProvider(query));
    final items = feed.value?.items ?? const <MenuItem>[];
    final total =
        feed.value?.total ?? (current?.count ?? group?.itemCount ?? 0);

    final width = MediaQuery.sizeOf(context).width;
    final cellW = (width - Gr.pageX * 2 - 10 * 2) / 3;
    final cellH = GroceryProductCard.heightFor(cellW, GroceryCardStyle.compact);

    // The back / title / search row, the sort row and the chips stay put; only
    // the product grid scrolls underneath them.
    final header = Container(
      color: Gr.bg,
      padding: EdgeInsets.fromLTRB(
        0,
        MediaQuery.paddingOf(context).top + 4,
        0,
        12,
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Gr.pageX),
            child: Column(
              children: [
                // Top bar: back (start), centred title, search (end).
                Row(
                  children: [
                    GrCircleButton(
                      icon: 'back',
                      flipForRtl: true,
                      onTap: () => context.canPop()
                          ? context.pop()
                          : context.go('/s/${widget.token}'),
                    ),
                    Expanded(
                      child: Text(
                        title,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Gr.text(20, weight: 800, height: 1.25),
                      ),
                    ),
                    GrCircleButton(
                      icon: 'search',
                      onTap: () => context.push('/s/${widget.token}/search'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                // Sort row.
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => _pickSort(s),
                      child: Container(
                        padding: const EdgeInsetsDirectional.fromSTEB(
                          14,
                          8,
                          12,
                          8,
                        ),
                        decoration: BoxDecoration(
                          color: Gr.surface,
                          borderRadius: BorderRadius.circular(Gr.pill),
                          boxShadow: Gr.pillShadow,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const GrIcon('sliders_small', size: 16),
                            const SizedBox(width: 6),
                            Text(
                              _sortLabel(s, _sort),
                              style: Gr.text(13, weight: 600, height: 1.25),
                            ),
                            const SizedBox(width: 6),
                            const GrIcon('sort', size: 14),
                          ],
                        ),
                      ),
                    ),
                    const Spacer(),
                    Text(
                      s.groceryProductsCountShort(total),
                      style: Gr.text(13, color: Gr.ink3),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (chips.isNotEmpty) ...[
            const SizedBox(height: 16),
            // Chips: "all" (the whole department) first, then its sub-categories.
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: Gr.pageX),
                children: [
                  GrChip(
                    label: s.groceryAllChip,
                    selected: _category == null,
                    onTap: () => setState(() => _category = null),
                  ),
                  for (final c in chips) ...[
                    const SizedBox(width: 8),
                    GrChip(
                      label: c.name,
                      selected: _category == c.id,
                      onTap: () => setState(() => _category = c.id),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );

    return Scaffold(
      backgroundColor: Gr.bg,
      body: Stack(
        children: [
          Column(
            children: [
              header,
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: Gr.pageX),
                      sliver: SliverGrid(
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 20,
                          mainAxisExtent: cellH,
                        ),
                        delegate: SliverChildBuilderDelegate((_, i) {
                          // Infinite scroll: building one of the last cards means
                          // the customer is near the end — fetch the next page.
                          if (i >= items.length - 6) {
                            _loadMoreSoon(query, feed.value);
                          }
                          return GroceryProductCard(
                            token: widget.token,
                            item: items[i],
                            s: s,
                            style: GroceryCardStyle.compact,
                            fallbackGlyph: items[i].categoryId == null
                                ? '🛒'
                                : (glyphOf[items[i].categoryId!] ?? '🛒'),
                          );
                        }, childCount: items.length),
                      ),
                    ),
                    if (feed.isLoading && items.isEmpty)
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Gr.pageX,
                        ),
                        sliver: SliverGrid(
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: 3,
                                crossAxisSpacing: 10,
                                mainAxisSpacing: 20,
                                mainAxisExtent: cellH,
                              ),
                          delegate: SliverChildBuilderDelegate(
                            (_, _) => const _CardSkeleton(),
                            childCount: 6,
                          ),
                        ),
                      ),
                    if (feed.hasError && items.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(40),
                          child: Column(
                            children: [
                              Text(
                                s.error,
                                textAlign: TextAlign.center,
                                style: Gr.text(14, color: Gr.ink3),
                              ),
                              const SizedBox(height: 12),
                              _Pill(
                                label: s.retry,
                                onTap: () =>
                                    ref.invalidate(productFeedProvider(query)),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (feed.hasValue && items.isEmpty)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.all(40),
                          child: Center(
                            child: Text(
                              s.noResults,
                              style: Gr.text(14, color: Gr.ink3),
                            ),
                          ),
                        ),
                      ),
                    if (feed.value?.hasMore == true)
                      const SliverToBoxAdapter(
                        child: Padding(
                          padding: EdgeInsets.only(top: 20),
                          child: Center(
                            child: SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.4,
                                color: Gr.primary,
                              ),
                            ),
                          ),
                        ),
                      ),
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: groceryBottomClearance(
                          context,
                          hasCart: !cart.isEmpty,
                          withTabBar: false,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (!cart.isEmpty)
            Align(
              alignment: Alignment.bottomCenter,
              child: Padding(
                padding: EdgeInsets.only(
                  bottom: GroceryNavBar.bottomInset(context),
                ),
                child: GroceryCartBar(token: widget.token),
              ),
            ),
        ],
      ),
    );
  }
}

class _Pill extends StatelessWidget {
  const _Pill({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 9),
      decoration: BoxDecoration(
        color: Gr.surface,
        borderRadius: BorderRadius.circular(Gr.pill),
        border: Border.all(color: Gr.primary.withValues(alpha: 0.15)),
      ),
      child: Text(
        label,
        style: Gr.text(13, weight: 600, color: Gr.primary, height: 1.25),
      ),
    ),
  );
}

/// A grey placeholder in the card's shape while the first page loads.
class _CardSkeleton extends StatelessWidget {
  const _CardSkeleton();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      AspectRatio(
        aspectRatio: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Gr.surface2,
            borderRadius: BorderRadius.circular(Gr.rCardCompact),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Container(
        height: 12,
        width: 80,
        decoration: BoxDecoration(
          color: Gr.surface2,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
      const SizedBox(height: 6),
      Container(
        height: 10,
        width: 48,
        decoration: BoxDecoration(
          color: Gr.surface2,
          borderRadius: BorderRadius.circular(6),
        ),
      ),
    ],
  );
}
