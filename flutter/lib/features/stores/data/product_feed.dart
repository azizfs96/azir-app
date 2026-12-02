import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/menu.dart';
import 'store_repository.dart';

/// ============================================================================
/// PAGED PRODUCTS — a supermarket holds tens of thousands of products, so the
/// storefront payload only summarises them and every grid pages through
/// `GET /stores/{token}/items` with one of these queries.
/// ============================================================================

enum ProductSort { bestSelling, priceAsc, priceDesc, discount }

/// One way of asking for products. Immutable and comparable, so it can key a
/// provider family (the same query shares one feed across widgets).
class ProductQuery {
  const ProductQuery({
    required this.token,
    this.categoryId,
    this.group,
    this.search,
    this.deals = false,
    this.featured = false,
    this.ids,
    this.sort,
    this.perPage = 30,
  });

  final String token;
  final int? categoryId;
  final String? group;
  final String? search;
  final bool deals;
  final bool featured;
  final List<int>? ids;
  final ProductSort? sort;
  final int perPage;

  ProductQuery copyWith({int? categoryId, String? group, ProductSort? sort, bool clearCategory = false}) => ProductQuery(
        token: token,
        categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
        group: group ?? this.group,
        search: search,
        deals: deals,
        featured: featured,
        ids: ids,
        sort: sort ?? this.sort,
        perPage: perPage,
      );

  Map<String, dynamic> toParams(int page) => {
        'page': page,
        'per_page': perPage,
        if (categoryId != null) 'category_id': categoryId,
        if (group != null) 'group': group,
        if (search != null && search!.trim().isNotEmpty) 'q': search!.trim(),
        if (deals) 'deals': 1,
        if (featured) 'featured': 1,
        if (ids != null && ids!.isNotEmpty) 'ids': ids!.join(','),
        if (sort != null)
          'sort': switch (sort!) {
            ProductSort.bestSelling => 'best_selling',
            ProductSort.priceAsc => 'price_asc',
            ProductSort.priceDesc => 'price_desc',
            ProductSort.discount => 'discount',
          },
      };

  @override
  bool operator ==(Object other) =>
      other is ProductQuery &&
      other.token == token &&
      other.categoryId == categoryId &&
      other.group == group &&
      other.search == search &&
      other.deals == deals &&
      other.featured == featured &&
      other.sort == sort &&
      other.perPage == perPage &&
      _sameIds(other.ids, ids);

  static bool _sameIds(List<int>? a, List<int>? b) {
    if (a == null || b == null) return a == b;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(token, categoryId, group, search, deals, featured, sort, perPage, ids == null ? null : Object.hashAll(ids!));
}

/// One page of products as the server returned it.
class ProductPage {
  const ProductPage({required this.items, required this.total, required this.page, required this.hasMore});

  factory ProductPage.fromJson(Map<String, dynamic> json) {
    final meta = (json['meta'] as Map<String, dynamic>?) ?? const {};
    return ProductPage(
      items: ((json['data'] as List?) ?? const []).whereType<Map<String, dynamic>>().map(MenuItem.fromJson).toList(),
      total: (meta['total'] as num?)?.toInt() ?? 0,
      page: (meta['page'] as num?)?.toInt() ?? 1,
      hasMore: meta['has_more'] as bool? ?? false,
    );
  }

  final List<MenuItem> items;
  final int total;
  final int page;
  final bool hasMore;
}

/// Everything loaded so far for one query, plus whether more pages exist.
class ProductFeed {
  const ProductFeed({required this.items, required this.total, required this.hasMore, this.loadingMore = false});

  final List<MenuItem> items;
  final int total;
  final bool hasMore;
  final bool loadingMore;

  int get remaining => (total - items.length).clamp(0, total);
}

/// A single page (search results, a strip on the home screen).
final productPageProvider = FutureProvider.autoDispose.family<ProductPage, ProductQuery>(
  (ref, query) => ref.watch(storeRepositoryProvider).items(query, page: 1),
);

/// An accumulating feed for grids: first page on build, `loadMore()` appends
/// the next one. Shared by every widget watching the same query.
final productFeedProvider = AsyncNotifierProvider.autoDispose.family<ProductFeedNotifier, ProductFeed, ProductQuery>(
  ProductFeedNotifier.new,
);

class ProductFeedNotifier extends AsyncNotifier<ProductFeed> {
  ProductFeedNotifier(this.query);

  final ProductQuery query;
  int _page = 1;

  @override
  Future<ProductFeed> build() async {
    _page = 1;
    final first = await ref.watch(storeRepositoryProvider).items(query, page: 1);
    return ProductFeed(items: first.items, total: first.total, hasMore: first.hasMore);
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null || !current.hasMore || current.loadingMore) return;
    state = AsyncData(ProductFeed(items: current.items, total: current.total, hasMore: true, loadingMore: true));
    try {
      final next = await ref.read(storeRepositoryProvider).items(query, page: _page + 1);
      _page += 1;
      state = AsyncData(ProductFeed(
        items: [...current.items, ...next.items],
        total: next.total,
        hasMore: next.hasMore,
      ));
    } catch (_) {
      // Keep what is shown; the "show more" pill simply stays tappable.
      state = AsyncData(ProductFeed(items: current.items, total: current.total, hasMore: true));
    }
  }
}
