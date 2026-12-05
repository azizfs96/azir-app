import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';

/// ============================================================================
/// NEARBY STORES — `GET /stores/nearby?lat&lng&radius_km` for the stores map.
///
/// Read-only browse data: which registered stores have a branch around the
/// customer, where it is, whether it is open, how far, and what the store
/// card shows (delivery terms, deepest discount, top picks). Everything that
/// costs money (catalogue, prices, ordering) still goes through the store's
/// own endpoints once the customer enters the store.
/// ============================================================================
class NearbyStore {
  const NearbyStore({
    required this.token,
    required this.name,
    required this.type,
    required this.latitude,
    required this.longitude,
    required this.distanceKm,
    required this.isOpen,
    this.logo,
    this.brandColor,
    this.closesAt,
    this.opensAt,
    this.prepMinutes,
    this.deliveryFee,
    this.minOrder,
    this.discountPercent,
    this.featured = const [],
    this.branchName,
  });

  factory NearbyStore.fromJson(Map<String, dynamic> json) {
    final branch = json['branch'] as Map<String, dynamic>? ?? const {};
    return NearbyStore(
      token: json['token'] as String? ?? '',
      name: json['name'] as String? ?? '',
      type: json['type'] as String? ?? '',
      logo: json['logo'] as String?,
      brandColor: json['brand_color'] as String?,
      isOpen: json['is_open'] as bool? ?? false,
      closesAt: json['closes_at'] as String?,
      opensAt: json['opens_at'] as String?,
      prepMinutes: (json['prep_minutes'] as num?)?.toInt(),
      deliveryFee: (json['delivery_fee'] as num?)?.toDouble(),
      minOrder: (json['min_order'] as num?)?.toDouble(),
      discountPercent: (json['discount_percent'] as num?)?.toInt(),
      featured: [
        for (final p in (json['featured'] as List?) ?? const [])
          NearbyProduct.fromJson(p as Map<String, dynamic>),
      ],
      distanceKm: (json['distance_km'] as num?)?.toDouble() ?? 0,
      latitude: (branch['latitude'] as num?)?.toDouble() ?? 0,
      longitude: (branch['longitude'] as num?)?.toDouble() ?? 0,
      branchName: branch['name'] as String?,
    );
  }

  final String token;
  final String name;

  /// `supermarket` | `restaurant` | `beauty_wellness`.
  final String type;
  final String? logo;
  final String? brandColor;
  final bool isOpen;

  /// "2:00 ص" — today's closing time while open; null when closed.
  final String? closesAt;

  /// "4:00 م" — the next opening time while closed; null when open.
  final String? opensAt;
  final int? prepMinutes;
  final double? deliveryFee;
  final double? minOrder;

  /// The deepest discount among the store's live products, if any.
  final int? discountPercent;

  /// The merchant's top picks (≤ 4), for the card's "most ordered" strip.
  final List<NearbyProduct> featured;
  final double distanceKm;
  final double latitude;
  final double longitude;
  final String? branchName;

  bool get hasDiscount => (discountPercent ?? 0) > 0;

  /// The first letter of the name, for the pin.
  String get initial {
    final t = name.trim();
    return t.isEmpty ? '•' : String.fromCharCode(t.runes.first);
  }
}

/// One of a nearby store's top picks (price and photo only; the real product
/// row is fetched when the customer enters the store).
class NearbyProduct {
  const NearbyProduct({required this.id, required this.name, required this.price, this.image, this.inStock = true});

  factory NearbyProduct.fromJson(Map<String, dynamic> json) => NearbyProduct(
        id: json['id'] as int,
        name: json['name'] as String? ?? '',
        price: (json['price'] as num?)?.toDouble() ?? 0,
        image: json['image'] as String?,
        inStock: json['in_stock'] as bool? ?? true,
      );

  final int id;
  final String name;
  final double price;
  final String? image;
  final bool inStock;
}

class NearbyQuery {
  const NearbyQuery({required this.latitude, required this.longitude, this.radiusKm = 5});

  final double latitude;
  final double longitude;
  final double radiusKm;

  @override
  bool operator ==(Object other) =>
      other is NearbyQuery &&
      other.latitude == latitude &&
      other.longitude == longitude &&
      other.radiusKm == radiusKm;

  @override
  int get hashCode => Object.hash(latitude, longitude, radiusKm);
}

final nearbyStoresProvider = FutureProvider.autoDispose.family<List<NearbyStore>, NearbyQuery>((ref, q) async {
  final json = await ref.watch(apiClientProvider).get('/stores/nearby', query: {
    'lat': q.latitude.toStringAsFixed(6),
    'lng': q.longitude.toStringAsFixed(6),
    'radius_km': q.radiusKm.toString(),
  });
  final data = (json['data'] as List?) ?? const [];
  return [for (final s in data) NearbyStore.fromJson(s as Map<String, dynamic>)];
});
