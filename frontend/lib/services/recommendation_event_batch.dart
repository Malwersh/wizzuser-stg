import 'dart:async';
import 'dart:convert';
import 'dart:math';

import '../widgets/recommendation_exposure.dart';

class RecommendationEventBatch {
  RecommendationEventBatch({required this.requestId, required this.send});

  final String requestId;
  final Future<bool> Function(List<Map<String, Object>>) send;
  final _pending = <Map<String, Object>>[];
  final _seen = <(String, String, RecommendationAction)>{};
  Timer? _timer;
  bool _sending = false;
  bool _closed = false;

  static String newSession() {
    final random = Random.secure();
    return base64Url.encode(List.generate(24, (_) => random.nextInt(256)));
  }

  void record(RecommendationEvent event) {
    final p = event.placement;
    if ((_closed && event.action != RecommendationAction.cartRemove) ||
        p.requestId != requestId ||
        _seen.length >= 120)
      return;
    if (!_seen.add((p.sectionId, p.productId, event.action))) return;
    _pending.add({
      'action': event.action.name,
      'sectionId': p.sectionId,
      'productId': p.productId,
      'rank': p.rank,
      'occurredAt': event.occurredAt.toIso8601String(),
    });
    if (_closed) {
      unawaited(_flush());
      return;
    }
    _timer ??= Timer(const Duration(milliseconds: 400), () {
      _timer = null;
      unawaited(_flush());
    });
  }

  Future<void> _flush() async {
    if (_sending) return;
    _sending = true;
    try {
      while (_pending.isNotEmpty) {
        final batch = _pending.take(12).toList();
        _pending.removeRange(0, batch.length);
        if (!await send(batch)) {
          await send(batch);
        }
      }
    } finally {
      _sending = false;
    }
  }

  void close() {
    _closed = true;
    _timer?.cancel();
    _timer = null;
    unawaited(_flush());
  }
}
