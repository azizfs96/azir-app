import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geocoding/geocoding.dart' as geo;

/// Reverse-geocode a point into the short address the app shows everywhere
/// ("حي النرجس، شارع الأمير سعود، الرياض"). Null when the native geocoder is
/// unavailable (web) or has no answer (offline, open desert).
Future<String?> describePoint(double latitude, double longitude) async {
  if (kIsWeb) return null;
  try {
    final marks = await geo.placemarkFromCoordinates(latitude, longitude);
    final p = marks.firstOrNull;
    if (p == null) return null;
    final parts = [p.subLocality, p.thoroughfare, p.locality].where((s) => (s ?? '').trim().isNotEmpty).cast<String>();
    final text = parts.join('، ');
    return text.isEmpty ? null : text;
  } catch (_) {
    return null;
  }
}

/// "24.71360, 46.67530" — the honest fallback when no address text exists.
String coordinateText(double latitude, double longitude) =>
    '${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
