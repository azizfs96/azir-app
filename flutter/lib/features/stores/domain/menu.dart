/// ============================================================================
/// THE RESTAURANT MENU, AS THE APP CONSUMES IT (RestaurantEngine)
///
/// Mirrors the storefront payload's `menu` key: categories → items → option
/// groups → options. Only what a customer browsing and ordering needs — the
/// merchant-only flags (is_active) never leave the server.
///
/// Option PRICING is a delta on the item's base price, and the total is only
/// ever computed here for DISPLAY. The authoritative price is recomputed
/// server-side at order time (R3) — the client is never trusted with money.
/// ============================================================================
library;

class MenuOption {
  const MenuOption({
    required this.id,
    required this.name,
    required this.priceDelta,
    this.isAvailable = true,
  });

  factory MenuOption.fromJson(Map<String, dynamic> json) => MenuOption(
        id: json['id'] as int,
        name: json['name'] as String? ?? '',
        priceDelta: (json['price_delta'] as num?)?.toDouble() ?? 0,
        isAvailable: json['is_available'] as bool? ?? true,
      );

  final int id;
  final String name;
  final double priceDelta;
  final bool isAvailable;
}

class MenuOptionGroup {
  const MenuOptionGroup({
    required this.id,
    required this.name,
    required this.minSelect,
    required this.maxSelect,
    required this.options,
  });

  factory MenuOptionGroup.fromJson(Map<String, dynamic> json) => MenuOptionGroup(
        id: json['id'] as int,
        name: json['name'] as String? ?? '',
        minSelect: json['min_select'] as int? ?? 0,
        maxSelect: json['max_select'] as int? ?? 1,
        options: ((json['options'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(MenuOption.fromJson)
            .toList(),
      );

  final int id;
  final String name;
  final int minSelect;
  final int maxSelect;
  final List<MenuOption> options;

  bool get isRequired => minSelect > 0;

  /// A single-choice group (size) renders as radios; multi (extras) as checks.
  bool get isSingleChoice => maxSelect == 1;
}

class MenuItem {
  const MenuItem({
    required this.id,
    required this.name,
    required this.price,
    this.description,
    this.image,
    this.calories,
    this.categoryId,
    this.isAvailable = true,
    this.isFeatured = false,
    this.featuredAt,
    this.optionGroups = const [],
    this.compareAtPrice,
    this.discountPercent,
    this.unit,
    this.brand,
    this.stockQuantity,
    this.inStock = true,
  });

  factory MenuItem.fromJson(Map<String, dynamic> json) => MenuItem(
        id: json['id'] as int,
        name: json['name'] as String? ?? '',
        price: (json['price'] as num?)?.toDouble() ?? 0,
        description: json['description'] as String?,
        image: json['image'] as String?,
        calories: json['calories'] as int?,
        categoryId: json['category_id'] as int?,
        isAvailable: json['is_available'] as bool? ?? true,
        isFeatured: json['is_featured'] as bool? ?? false,
        featuredAt: DateTime.tryParse(json['featured_at'] as String? ?? ''),
        compareAtPrice: (json['compare_at_price'] as num?)?.toDouble(),
        discountPercent: (json['discount_percent'] as num?)?.toInt(),
        unit: json['unit'] as String?,
        brand: json['brand'] as String?,
        stockQuantity: (json['stock_quantity'] as num?)?.toInt(),
        inStock: json['in_stock'] as bool? ?? true,
        optionGroups: ((json['option_groups'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(MenuOptionGroup.fromJson)
            .toList(),
      );

  final int id;
  final String name;
  final double price;
  final String? description;
  final String? image;
  final int? calories;
  final int? categoryId;
  final bool isAvailable;
  final bool isFeatured;

  /// When the merchant marked it featured; newest picks lead "best sellers".
  final DateTime? featuredAt;
  final List<MenuOptionGroup> optionGroups;

  // Grocery fields (null / default for a restaurant dish).
  /// The "was" price a discount badge is shown against.
  final double? compareAtPrice;
  final int? discountPercent;
  /// "1 كجم", "500 جم" — printed beside the price.
  final String? unit;
  /// The brand, when the product came from the shared library (smart list results).
  final String? brand;
  /// Tracked stock; null = not tracked (never sells out by count).
  final int? stockQuantity;
  final bool inStock;

  /// Can be put in the cart right now (merchant switch AND stock).
  bool get isOrderable => isAvailable && inStock;

  bool get hasDiscount => discountPercent != null && discountPercent! > 0;
}

class MenuCategory {
  const MenuCategory({
    required this.id,
    required this.name,
    required this.items,
    this.image,
  });

  factory MenuCategory.fromJson(Map<String, dynamic> json) => MenuCategory(
        id: json['id'] as int,
        name: json['name'] as String? ?? '',
        image: json['image'] as String?,
        items: ((json['items'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(MenuItem.fromJson)
            .toList(),
      );

  final int id;
  final String name;
  final String? image;
  final List<MenuItem> items;
}

/// The whole menu tree for one restaurant storefront.
class Menu {
  const Menu({required this.categories, required this.uncategorised});

  factory Menu.fromJson(Map<String, dynamic> json) => Menu(
        categories: ((json['categories'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(MenuCategory.fromJson)
            .toList(),
        uncategorised: ((json['uncategorised'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(MenuItem.fromJson)
            .toList(),
      );

  final List<MenuCategory> categories;
  final List<MenuItem> uncategorised;

  // A menu is immutable, so the flattened / filtered views are computed once
  // per instance. A supermarket menu holds thousands of products and these
  // getters are read on every rebuild of the storefront, search and category
  // screens (each keystroke, each keyboard show/hide) — recomputing and
  // re-sorting them every time was a visible stall.
  static final _allItems = Expando<List<MenuItem>>('allItems');
  static final _featured = Expando<List<MenuItem>>('featured');
  static final _deals = Expando<List<MenuItem>>('deals');

  /// Every orderable dish flattened — used for the "الأكثر طلباً" strip.
  List<MenuItem> get allItems => _allItems[this] ??= List.unmodifiable([
        ...categories.expand((c) => c.items),
        ...uncategorised,
      ]);

  /// Featured products, the merchant's most recent picks first (ties and
  /// undated ones keep menu order). The home screen shows only a few, so the
  /// product just marked "best seller" in the dashboard must be among them.
  List<MenuItem> get featured => _featured[this] ??= _computeFeatured();

  List<MenuItem> _computeFeatured() {
    final picks = allItems.where((i) => i.isFeatured).toList();
    final order = {for (var i = 0; i < picks.length; i++) picks[i].id: i};
    picks.sort((a, b) {
      final at = a.featuredAt, bt = b.featuredAt;
      if (at != null && bt != null && at != bt) return bt.compareTo(at);
      if (at == null && bt != null) return 1;
      if (at != null && bt == null) return -1;
      return order[a.id]!.compareTo(order[b.id]!);
    });
    return List.unmodifiable(picks);
  }

  /// Discounted products, deepest discount first — "today's offers".
  List<MenuItem> get deals => _deals[this] ??= _computeDeals();

  List<MenuItem> _computeDeals() {
    final list = allItems.where((i) => i.hasDiscount).toList();
    list.sort((a, b) => b.discountPercent!.compareTo(a.discountPercent!));
    return List.unmodifiable(list);
  }

  bool get isEmpty => allItems.isEmpty;
}
