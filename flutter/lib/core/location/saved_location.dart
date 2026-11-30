import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// ============================================================================
/// THE CUSTOMER'S CONFIRMED LOCATION — kept on the device.
///
/// Detected by GPS on first launch and confirmed by the customer, it exists
/// before any sign-in (browsing is for guests) and is pushed into the server
/// address book the moment the customer signs in, so checkout finds a default
/// delivery address without anyone typing one.
/// ============================================================================
class SavedLocation {
  const SavedLocation({
    required this.latitude,
    required this.longitude,
    required this.addressText,
    this.label = 'home',
    this.serverAddressId,
    required this.confirmedAt,
  });

  final double latitude;
  final double longitude;

  /// Human-readable ("حي النرجس، شارع الأمير سعود، الرياض"), or a coordinate pair.
  final String addressText;
  final String label;

  /// The /me/addresses row this location was synced to, once signed in.
  final int? serverAddressId;
  final DateTime confirmedAt;

  double metersTo(double lat, double lng) => Geolocator.distanceBetween(latitude, longitude, lat, lng);

  SavedLocation copyWith({int? serverAddressId, String? addressText}) => SavedLocation(
        latitude: latitude,
        longitude: longitude,
        addressText: addressText ?? this.addressText,
        label: label,
        serverAddressId: serverAddressId ?? this.serverAddressId,
        confirmedAt: confirmedAt,
      );

  Map<String, dynamic> toJson() => {
        'lat': latitude,
        'lng': longitude,
        'address': addressText,
        'label': label,
        'server_id': serverAddressId,
        'confirmed_at': confirmedAt.toIso8601String(),
      };

  static SavedLocation? fromJson(Map<String, dynamic> json) {
    final lat = (json['lat'] as num?)?.toDouble();
    final lng = (json['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return null;
    return SavedLocation(
      latitude: lat,
      longitude: lng,
      addressText: json['address'] as String? ?? '',
      label: json['label'] as String? ?? 'home',
      serverAddressId: (json['server_id'] as num?)?.toInt(),
      confirmedAt: DateTime.tryParse(json['confirmed_at'] as String? ?? '') ?? DateTime.now(),
    );
  }
}

/// Where and when we last asked "you seem to have moved — update?", so the
/// same spot is not asked about twice in a row.
class LocationPromptMemo {
  const LocationPromptMemo({required this.latitude, required this.longitude, required this.at});

  final double latitude;
  final double longitude;
  final DateTime at;

  Map<String, dynamic> toJson() => {'lat': latitude, 'lng': longitude, 'at': at.toIso8601String()};

  static LocationPromptMemo? fromJson(Map<String, dynamic> json) {
    final lat = (json['lat'] as num?)?.toDouble();
    final lng = (json['lng'] as num?)?.toDouble();
    final at = DateTime.tryParse(json['at'] as String? ?? '');
    if (lat == null || lng == null || at == null) return null;
    return LocationPromptMemo(latitude: lat, longitude: lng, at: at);
  }
}

/// SharedPreferences-backed persistence (same store as the session token).
class SavedLocationStore {
  const SavedLocationStore();

  static const _key = 'wasla.saved_location';
  static const _promptKey = 'wasla.location_prompt';

  Future<SavedLocation?> read() async {
    final raw = (await SharedPreferences.getInstance()).getString(_key);
    if (raw == null) return null;
    try {
      return SavedLocation.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> write(SavedLocation? location) async {
    final prefs = await SharedPreferences.getInstance();
    if (location == null) {
      await prefs.remove(_key);
    } else {
      await prefs.setString(_key, jsonEncode(location.toJson()));
    }
  }

  Future<LocationPromptMemo?> readPrompt() async {
    final raw = (await SharedPreferences.getInstance()).getString(_promptKey);
    if (raw == null) return null;
    try {
      return LocationPromptMemo.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  Future<void> writePrompt(LocationPromptMemo memo) async =>
      (await SharedPreferences.getInstance()).setString(_promptKey, jsonEncode(memo.toJson()));
}

final savedLocationStoreProvider = Provider<SavedLocationStore>((ref) => const SavedLocationStore());

/// The confirmed location, loaded once and kept in memory for the session.
class SavedLocationNotifier extends AsyncNotifier<SavedLocation?> {
  @override
  Future<SavedLocation?> build() => ref.watch(savedLocationStoreProvider).read();

  Future<void> set(SavedLocation? location) async {
    await ref.read(savedLocationStoreProvider).write(location);
    state = AsyncValue.data(location);
  }
}

final savedLocationProvider = AsyncNotifierProvider<SavedLocationNotifier, SavedLocation?>(SavedLocationNotifier.new);
