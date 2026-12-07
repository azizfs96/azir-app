import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The home screen's store logos from the last visit, by URL.
///
/// Kept so the next cold start can warm them into the image cache while the
/// store list is still on its way from the server — the logos are then
/// already decoded when the rows come up, instead of a disk read landing a
/// beat after each row and swapping its monogram for the logo. A URL list
/// only: no store data, nothing the server does not re-send every visit.
class HomeLogoMemo {
  const HomeLogoMemo();

  static const _key = 'wasla.home_logos';

  Future<List<String>> recall() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getStringList(_key) ?? const [];
  }

  Future<void> remember(List<String> urls) async {
    final prefs = await SharedPreferences.getInstance();
    if (urls.isEmpty) {
      await prefs.remove(_key);
    } else {
      await prefs.setStringList(_key, urls);
    }
  }
}

final homeLogoMemoProvider = Provider<HomeLogoMemo>((ref) => const HomeLogoMemo());
