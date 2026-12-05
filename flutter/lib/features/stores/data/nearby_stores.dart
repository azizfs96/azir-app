import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';

/// ============================================================================
/// NEARBY STORES — `GET /stores/nearby?lat&lng&radius_km` for the stores map.
///
/// Read-only browse data: which registered stores have a branch around the
/// customer, where it is, whether it is open, and how far. Everything that
/// costs money (catalogue, prices, ordering) still goes through the store's
/// own endpoints once the customer taps "shop this store".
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
    this.prepMinutes,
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
      prepMinutes: (json['prep_minutes'] as num?)?.toInt(),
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
  final int? prepMinutes;
  final double distanceKm;
  final double latitude;
  final double longitude;
  final String? branchName;

  /// The first letter of the name, for the pin.
  String get initial {
    final t = name.trim();
    return t.isEmpty ? '•' : String.fromCharCode(t.runes.first);
  }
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
