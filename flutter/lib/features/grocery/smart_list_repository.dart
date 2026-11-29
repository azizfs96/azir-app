import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../stores/domain/menu.dart';

/// ============================================================================
/// THE SMART SHOPPING LIST — API SIDE
///
/// One POST with the customer's free text; back comes one entry per product
/// they asked for, each with the store's matching products (live price,
/// stock, image — the same MenuItem shape the storefront uses, so a chosen
/// match goes straight into the ordinary cart).
/// ============================================================================

class SmartListRequest {
  const SmartListRequest({
    required this.text,
    required this.name,
    required this.quantity,
    this.brand,
    this.size,
    this.unit,
  });

  factory SmartListRequest.fromJson(Map<String, dynamic> json) => SmartListRequest(
        text: json['text'] as String? ?? '',
        name: json['name'] as String? ?? '',
        quantity: (json['quantity'] as num?)?.toInt() ?? 1,
        brand: json['brand'] as String?,
        size: json['size'] as String?,
        unit: json['unit'] as String?,
      );

  final String text;
  final String name;
  final int quantity;
  final String? brand;
  final String? size;
  final String? unit;

  /// What to show as "you asked for": the customer's words, else the parsed name.
  String get label => text.trim().isNotEmpty ? text.trim() : name;
}

/// A product offered for one request: either a match (with a confidence) or
/// an alternative (with the reason it is not a match).
class SmartListCandidate {
  const SmartListCandidate({required this.item, required this.score, this.confidence, this.reason});

  factory SmartListCandidate.fromJson(Map<String, dynamic> json) => SmartListCandidate(
        item: MenuItem.fromJson(json['item'] as Map<String, dynamic>),
        score: (json['score'] as num?)?.toDouble() ?? 0,
        confidence: json['confidence'] as String?,
        reason: json['reason'] as String?,
      );

  final MenuItem item;
  final double score;

  /// 'high' | 'medium' for matches, null for alternatives.
  final String? confidence;

  /// 'brand' | 'size' | 'similar' for alternatives, null for matches.
  final String? reason;

  bool get isAlternative => reason != null;
  bool get isHigh => confidence == 'high';
}

class SmartListEntry {
  const SmartListEntry({
    required this.index,
    required this.request,
    required this.status,
    required this.matches,
    required this.alternatives,
    this.suggestedItemId,
  });

  factory SmartListEntry.fromJson(Map<String, dynamic> json) => SmartListEntry(
        index: (json['index'] as num?)?.toInt() ?? 0,
        request: SmartListRequest.fromJson((json['request'] as Map<String, dynamic>?) ?? const {}),
        status: json['status'] as String? ?? 'unmatched',
        suggestedItemId: (json['suggested_item_id'] as num?)?.toInt(),
        matches: ((json['matches'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SmartListCandidate.fromJson)
            .toList(),
        alternatives: ((json['alternatives'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SmartListCandidate.fromJson)
            .toList(),
      );

  final int index;
  final SmartListRequest request;

  /// 'matched' | 'unavailable' | 'alternative' | 'unmatched'.
  final String status;

  /// The id the server would pre-select (an orderable high-confidence match).
  final int? suggestedItemId;
  final List<SmartListCandidate> matches;
  final List<SmartListCandidate> alternatives;

  List<SmartListCandidate> get candidates => [...matches, ...alternatives];

  bool get isMatched => status == 'matched';
  bool get isUnavailable => status == 'unavailable';
  bool get isAlternativeOnly => status == 'alternative';
  bool get isUnmatched => status == 'unmatched';
}

class SmartListResult {
  const SmartListResult({
    required this.source,
    required this.cached,
    required this.entries,
    this.notice,
  });

  factory SmartListResult.fromJson(Map<String, dynamic> json) => SmartListResult(
        source: json['source'] as String? ?? 'ai',
        cached: json['cached'] as bool? ?? false,
        notice: json['notice'] as String?,
        entries: ((json['items'] as List?) ?? const [])
            .whereType<Map<String, dynamic>>()
            .map(SmartListEntry.fromJson)
            .toList(),
      );

  final String source;
  final bool cached;

  /// A server-localized remark (e.g. "read in simplified mode"), or null.
  final String? notice;
  final List<SmartListEntry> entries;

  int get matchedCount => entries.where((e) => e.isMatched).length;
  int get alternativeCount => entries.where((e) => e.isAlternativeOnly).length;
  int get missingCount => entries.where((e) => e.isUnmatched || e.isUnavailable).length;
}

class SmartListRepository {
  const SmartListRepository(this._api);

  final ApiClient _api;

  Future<SmartListResult> analyse(String storeToken, String text) async {
    final json = await _api.post('/stores/$storeToken/smart-list', body: {'text': text});
    return SmartListResult.fromJson(json);
  }
}

final smartListRepositoryProvider = Provider<SmartListRepository>(
  (ref) => SmartListRepository(ref.watch(apiClientProvider)),
);
