import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/core/network/api_client.dart';
import 'package:wasla/core/storage/token_store.dart';
import 'package:wasla/features/stores/data/nearby_stores.dart';

/// Riyadh holds three registered stores today and they sit up to 20 km apart,
/// so a customer whose own neighbourhood has none would otherwise open the map
/// on an empty city. The search widens once, to the server's own cap, rather
/// than showing nothing.
void main() {
  Map<String, dynamic> store(String token, double km) => {
        'token': token,
        'name': token,
        'type': 'supermarket',
        'is_open': true,
        'distance_km': km,
        'branch': {'latitude': 24.81, 'longitude': 46.61},
      };

  Future<List<NearbyStore>> load(_FakeApi api, {double radiusKm = 8}) async {
    final container = ProviderContainer(overrides: [apiClientProvider.overrideWithValue(api)]);
    addTearDown(container.dispose);
    return container.read(
      nearbyStoresProvider(NearbyQuery(latitude: 24.79, longitude: 46.81, radiusKm: radiusKm)).future,
    );
  }

  test('a neighbourhood with no store at all is retried across the city', () async {
    final api = _FakeApi({
      '8.0': const [],
      '30.0': [store('MKT', 20.2), store('BRG', 5.8)],
    });

    final stores = await load(api);

    expect(api.radii, ['8.0', '30.0']);
    expect(stores.map((x) => x.token), ['MKT', 'BRG']);
  });

  test('one or two lonely stores still widen the search', () async {
    final api = _FakeApi({
      '8.0': [store('BRG', 5.8)],
      '30.0': [store('BRG', 5.8), store('MKT', 20.2), store('AST', 12.0)],
    });

    final stores = await load(api);

    expect(api.radii.length, 2);
    expect(stores, hasLength(3), reason: 'the far stores joined the near one');
  });

  test('a full neighbourhood is left alone', () async {
    final api = _FakeApi({
      '8.0': [store('A', 1), store('B', 2), store('C', 3)],
    });

    final stores = await load(api);

    expect(api.radii, ['8.0'], reason: 'no second request: there is plenty to show');
    expect(stores, hasLength(3));
  });

  test('a search already at the cap is not repeated', () async {
    final api = _FakeApi({'30.0': const []});

    final stores = await load(api, radiusKm: 30);

    expect(api.radii, ['30.0']);
    expect(stores, isEmpty);
  });
}

/// Answers `/stores/nearby` from a table keyed by the requested radius, and
/// records every radius it was asked for.
class _FakeApi extends ApiClient {
  _FakeApi(this.byRadius) : super(TokenStore());

  final Map<String, List<Map<String, dynamic>>> byRadius;
  final List<String> radii = [];

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, dynamic>? query}) async {
    expect(path, '/stores/nearby');
    final radius = query!['radius_km'] as String;
    radii.add(radius);
    return {'data': byRadius[radius] ?? (throw StateError('unexpected radius $radius'))};
  }
}
