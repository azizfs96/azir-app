import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/features/menu/order_repository.dart';

/// Parses real `/orders?filter=…` responses captured from the API (set
/// ORDERS_JSON_DIR to a directory holding orders_active.json / orders_past.json).
void main() {
  final dir = Platform.environment['ORDERS_JSON_DIR'];

  test('captured orders payloads parse', () {
    if (dir == null) return;
    for (final f in ['orders_active.json', 'orders_past.json']) {
      final json = jsonDecode(File('$dir/$f').readAsStringSync()) as Map<String, dynamic>;
      final data = (json['data'] as List?) ?? const [];
      final orders = [for (final o in data) OrderResult.fromJson(o as Map<String, dynamic>)];
      expect(orders.length, data.length, reason: f);
    }
  }, skip: dir == null ? 'ORDERS_JSON_DIR not set' : false);
}
