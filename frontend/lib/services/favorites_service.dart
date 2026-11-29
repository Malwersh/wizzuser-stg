import 'dart:convert';
import 'dart:developer' as developer;
import 'package:http/http.dart' as http;
import "session_service.dart";
import '../config/api_config.dart';

/// خدمة إدارة المفضلة - تتصل بـ API المفضلة المنشور في AWS
class FavoritesService {
  static String get _baseUrl {
    final url =
        ApiConfig.isProduction
            ? 'https://mdqlmnqahc.execute-api.us-east-1.amazonaws.com/production'
            : ApiConfig.baseUrl;
    if (url.isEmpty) {
      throw StateError('Missing API_URL (dart-define)');
    }
    return url;
  }

  static Future<({String userId, String token})?> _captureAccount() async {
    final session = SessionService.instance;
    final userId = session.currentUserId;
    if (userId == null || session.currentUser == null) return null;
    final token = await session.getToken();
    if (token == null || session.currentUserId != userId) return null;
    return (userId: userId, token: token);
  }

  static Uri _url(
    String userId, {
    List<String> suffix = const [],
    Map<String, String>? query,
  }) {
    final base = Uri.parse(_baseUrl);
    return base.replace(
      pathSegments: [
        ...base.pathSegments.where((segment) => segment.isNotEmpty),
        'users',
        userId,
        'favorites',
        ...suffix,
      ],
      queryParameters: query,
    );
  }

  static const _signedOut = <String, dynamic>{
    'success': false,
    'code': 'AUTH_REQUIRED',
    'error': 'يجب تسجيل الدخول أولاً',
  };

  /// إضافة مطعم للمفضلة
  static Future<Map<String, dynamic>> addToFavorites({
    required String businessId,
    required String businessName,
    required String businessImage,
    required String businessCategory,
  }) async {
    try {
      developer.log(
        '➕ إضافة مطعم للمفضلة: $businessName',
        name: 'FAVORITES_SERVICE',
      );

      final account = await _captureAccount();
      if (account == null) return _signedOut;
      final (:userId, :token) = account;

      final url = _url(userId);

      final requestBody = {
        'businessId': businessId,
        'businessName': businessName,
        'businessImage': businessImage,
        'businessCategory': businessCategory,
        'favoriteType': 'restaurant',
      };

      final response = await http
          .post(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
            body: jsonEncode(requestBody),
          )
          .timeout(const Duration(seconds: 25));
      if (SessionService.instance.currentUserId != userId) return _signedOut;

      developer.log(
        '📊 إضافة مفضلة - الحالة: ${response.statusCode}',
        name: 'FAVORITES_SERVICE',
      );

      if (response.statusCode == 201 || response.statusCode == 200) {
        final responseData = jsonDecode(response.body);
        developer.log(
          '✅ تم إضافة المطعم للمفضلة بنجاح',
          name: 'FAVORITES_SERVICE',
        );
        return {
          'success': true,
          'message': responseData['message'] ?? 'تم إضافة المطعم للمفضلة',
          'data': responseData['data'],
        };
      } else {
        final decoded = jsonDecode(response.body);
        final rawCode = decoded is Map ? decoded['code'] : null;
        final code =
            rawCode is String && RegExp(r'^[A-Z_]{1,80}$').hasMatch(rawCode)
                ? rawCode
                : null;
        developer.log(
          'Favorite save rejected: HTTP ${response.statusCode}, code=${code ?? 'UNKNOWN'}',
          name: 'FAVORITES_SERVICE',
        );
        return {
          'success': false,
          if (code != null) 'code': code,
          'error':
              decoded is Map && decoded['message'] is String
                  ? decoded['message']
                  : 'فشل في إضافة المفضلة',
        };
      }
    } catch (e) {
      developer.log('❌ خطأ في إضافة المفضلة: $e', name: 'FAVORITES_SERVICE');
      return {'success': false, 'error': 'خطأ في الاتصال: $e'};
    }
  }

  /// إزالة مطعم من المفضلة
  static Future<Map<String, dynamic>> removeFromFavorites({
    required String favoriteId,
  }) async {
    try {
      developer.log(
        '➖ إزالة مطعم من المفضلة: $favoriteId',
        name: 'FAVORITES_SERVICE',
      );

      final account = await _captureAccount();
      if (account == null) return _signedOut;
      final (:userId, :token) = account;

      final url = _url(userId, suffix: [favoriteId]);

      final response = await http
          .delete(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 25));
      if (SessionService.instance.currentUserId != userId) return _signedOut;

      developer.log(
        '📊 إزالة مفضلة - الحالة: ${response.statusCode}',
        name: 'FAVORITES_SERVICE',
      );

      if (response.statusCode == 200 ||
          (response.statusCode == 404 &&
              jsonDecode(response.body)['message'] == 'المفضلة غير موجودة')) {
        final responseData = jsonDecode(response.body);
        developer.log(
          '✅ تم إزالة المطعم من المفضلة بنجاح',
          name: 'FAVORITES_SERVICE',
        );
        return {
          'success': true,
          'message': responseData['message'] ?? 'تم إزالة المطعم من المفضلة',
        };
      } else {
        final errorData = jsonDecode(response.body);
        developer.log(
          '❌ فشل في إزالة المفضلة: ${errorData['message']}',
          name: 'FAVORITES_SERVICE',
        );
        return {
          'success': false,
          'error': errorData['message'] ?? 'فشل في إزالة المفضلة',
        };
      }
    } catch (e) {
      developer.log('❌ خطأ في إزالة المفضلة: $e', name: 'FAVORITES_SERVICE');
      return {'success': false, 'error': 'خطأ في الاتصال: $e'};
    }
  }

  /// جلب قائمة المفضلة للمستخدم
  static Future<Map<String, dynamic>> getUserFavorites() async {
    try {
      developer.log('📋 جلب قائمة المفضلة للمستخدم', name: 'FAVORITES_SERVICE');

      final account = await _captureAccount();
      if (account == null) return _signedOut;
      final (:userId, :token) = account;

      final url = _url(userId, query: {'type': 'restaurant'});

      final response = await http
          .get(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 25));
      if (SessionService.instance.currentUserId != userId) return _signedOut;

      developer.log(
        '📊 جلب المفضلة - الحالة: ${response.statusCode}',
        name: 'FAVORITES_SERVICE',
      );

      if (response.statusCode == 200) {
        final responseData = jsonDecode(response.body);
        final favorites = responseData['data']['favorites'] ?? [];
        developer.log(
          '✅ تم جلب المفضلة بنجاح: ${favorites.length} مطعم',
          name: 'FAVORITES_SERVICE',
        );
        return {
          'success': true,
          'data': {'favorites': favorites},
        };
      } else {
        final errorData = jsonDecode(response.body);
        developer.log(
          '❌ فشل في جلب المفضلة: ${errorData['message']}',
          name: 'FAVORITES_SERVICE',
        );
        return {
          'success': false,
          'error': errorData['message'] ?? 'فشل في جلب المفضلة',
        };
      }
    } catch (e) {
      developer.log('❌ خطأ في جلب المفضلة: $e', name: 'FAVORITES_SERVICE');
      return {'success': false, 'error': 'خطأ في الاتصال: $e'};
    }
  }

  /// فحص ما إذا كان مطعم معين مفضل
  static Future<Map<String, dynamic>> checkFavoriteStatus({
    required String businessId,
  }) async {
    try {
      developer.log(
        '🔍 فحص حالة المفضلة للمطعم: $businessId',
        name: 'FAVORITES_SERVICE',
      );

      final account = await _captureAccount();
      if (account == null) return _signedOut;
      final (:userId, :token) = account;

      final url = _url(userId, suffix: ['check', businessId]);

      final response = await http
          .get(
            url,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $token',
            },
          )
          .timeout(const Duration(seconds: 10));
      if (SessionService.instance.currentUserId != userId) return _signedOut;

      developer.log(
        '📊 فحص المفضلة - الحالة: ${response.statusCode}',
        name: 'FAVORITES_SERVICE',
      );

      if (response.statusCode == 200) {
        final responseData = jsonDecode(response.body);
        final isFavorite = responseData['data']['is_favorite'] ?? false;
        final favoriteId = responseData['data']['favorite_id'];

        developer.log(
          '✅ حالة المفضلة: ${isFavorite ? 'مفضل' : 'غير مفضل'}',
          name: 'FAVORITES_SERVICE',
        );
        return {
          'success': true,
          'data': {'is_favorite': isFavorite, 'favoriteId': favoriteId},
        };
      } else {
        final errorData = jsonDecode(response.body);
        developer.log(
          '❌ فشل في فحص المفضلة: ${errorData['message']}',
          name: 'FAVORITES_SERVICE',
        );
        return {
          'success': false,
          'error': errorData['message'] ?? 'فشل في فحص المفضلة',
        };
      }
    } catch (e) {
      developer.log('❌ خطأ في فحص المفضلة: $e', name: 'FAVORITES_SERVICE');
      return {'success': false, 'error': 'خطأ في الاتصال: $e'};
    }
  }

  /// تبديل حالة المفضلة (إضافة أو إزالة)
  static Future<Map<String, dynamic>> toggleFavorite({
    required String businessId,
    required String businessName,
    required String businessImage,
    required String businessCategory,
  }) async {
    try {
      developer.log(
        '🔄 تبديل حالة المفضلة للمطعم: $businessName',
        name: 'FAVORITES_SERVICE',
      );

      final userId = SessionService.instance.currentUserId;
      // أولاً فحص الحالة الحالية
      final statusResult = await checkFavoriteStatus(businessId: businessId);

      if (SessionService.instance.currentUserId != userId) return _signedOut;
      if (!statusResult['success']) {
        return statusResult;
      }

      final isFavorite = statusResult['data']?['is_favorite'] ?? false;
      final favoriteId = statusResult['data']?['favoriteId'];

      if (isFavorite && favoriteId != null) {
        // إزالة من المفضلة
        return await removeFromFavorites(favoriteId: favoriteId);
      } else {
        // إضافة للمفضلة
        return await addToFavorites(
          businessId: businessId,
          businessName: businessName,
          businessImage: businessImage,
          businessCategory: businessCategory,
        );
      }
    } catch (e) {
      developer.log('❌ خطأ في تبديل المفضلة: $e', name: 'FAVORITES_SERVICE');
      return {'success': false, 'error': 'خطأ في تبديل المفضلة: $e'};
    }
  }
}
