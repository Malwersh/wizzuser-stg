import 'dart:convert';

import '../services/session_service.dart';

/// Anonymous, short-lived proof of the recommendation for one configured line.
/// Only the event service can verify the receipt signature.
class RecommendationCartReference {
  const RecommendationCartReference._({
    required this.receipt,
    required this.session,
    required this.branchId,
    required this.productId,
    required this.sectionId,
    required this.rank,
    required this.expiresAt,
    required (bool, String?) accountScope,
  }) : _accountScope = accountScope;

  final String receipt, session, branchId, productId, sectionId;
  final int rank;
  final DateTime expiresAt;
  final (bool, String?) _accountScope;

  static (bool, String?) get _currentScope {
    final session = SessionService.instance;
    return (session.isGuest, session.currentUserId);
  }

  bool get belongsToCurrentSession => _accountScope == _currentScope;

  static final _sessionPattern = RegExp(r'^[A-Za-z0-9_-]{32}$');
  static final _idPattern = RegExp(r'^[-\w]{1,128}$');
  static final _receiptPattern = RegExp(r'^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]{43}$');

  (String, String, int) get identity => (receipt, sectionId, rank);
  bool isValidAt(DateTime time) => time.isBefore(expiresAt);

  static RecommendationCartReference? read(
    Object? raw, {
    required String branchId,
    required String productId,
    required DateTime now,
  }) {
    if (raw is! Map) return null;
    final receipt = raw['receipt'];
    final session = raw['session'];
    final section = raw['sectionId'];
    final rank = raw['rank'];
    if (receipt is! String ||
        receipt.length > 18000 ||
        !_receiptPattern.hasMatch(receipt) ||
        session is! String ||
        !_sessionPattern.hasMatch(session) ||
        section is! String ||
        !_idPattern.hasMatch(section) ||
        rank is! int ||
        rank < 1)
      return null;
    try {
      final body = receipt.substring(0, receipt.indexOf('.'));
      final scope = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(body))),
      );
      if (scope is! Map ||
          scope['version'] != 1 ||
          scope['branchId'] != branchId ||
          scope['issuedAt'] is! int ||
          scope['placements'] is! List)
        return null;
      final placements = scope['placements'] as List;
      if (!placements.any(
        (entry) =>
            entry is List &&
            entry.length == 3 &&
            entry[0] == section &&
            entry[1] == productId &&
            entry[2] == rank,
      ))
        return null;
      final issuedAt = DateTime.fromMillisecondsSinceEpoch(
        scope['issuedAt'] as int,
        isUtc: true,
      );
      final expiresAt = issuedAt.add(const Duration(minutes: 30));
      if (now.isBefore(issuedAt.subtract(const Duration(minutes: 1))) ||
          !now.isBefore(expiresAt))
        return null;
      return RecommendationCartReference._(
        receipt: receipt,
        session: session,
        branchId: branchId,
        productId: productId,
        sectionId: section,
        rank: rank,
        expiresAt: expiresAt,
        accountScope: _currentScope,
      );
    } catch (_) {
      return null;
    }
  }

  Map<String, Object> toStorage() => {
    'receipt': receipt,
    'session': session,
    'sectionId': sectionId,
    'rank': rank,
  };

  Map<String, Object> removalEvent(DateTime time) => {
    'action': 'cartRemove',
    'sectionId': sectionId,
    'productId': productId,
    'rank': rank,
    'occurredAt': time.toUtc().toIso8601String(),
  };
}
