// lib/models/cart_model.dart

import 'package:flutter/foundation.dart';
import 'package:collection/collection.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';
import 'cart_item.dart';
import '../services/session_service.dart';

enum GuestCheckoutCartResult { restored, conflict, accountChanged }

/// One-use continuation for an anonymous basket or the same returning account.
class GuestCheckoutCartSnapshot {
  final List<Map<String, dynamic>> _items;
  final String? storeName;
  final String? _account;
  bool _consumed = false;
  GuestCheckoutCartSnapshot._(this._items, this.storeName, this._account);
  int get itemCount =>
      _items.fold(0, (sum, row) => sum + (row['quantity'] as int));
}

class CartModel extends ChangeNotifier {
  final List<CartItem> _items = [];
  bool _isLoaded = false;
  Future<void> _storageQueue = Future.value();
  int _revision = 0;

  /// اسم المطعم صاحب السلة (لعرضه في نافذة تعارض المطاعم المختلفة)
  String? _storeName;
  String? get storeName => _storeName;

  /// عناصر السلة
  List<CartItem> get items => List.unmodifiable(_items);

  /// المجموع الكلي
  double get totalAmount =>
      _items.fold(0.0, (sum, item) => sum + item.totalPrice);

  /// عدد العناصر في السلة
  int get itemCount => _items.fold(0, (sum, item) => sum + item.quantity);

  /// المعرّف الحالي للمتجر (null إذا كانت السلة فارغة)
  String? get currentStoreId => _items.isEmpty ? null : _items.first.storeId;

  /// هل تم تحميل السلة من التخزين المحلي
  bool get isLoaded => _isLoaded;

  /// الحصول على مفتاح السلة للمستخدم الحالي
  Future<String> _getCartKey() async {
    final sessionService = SessionService.instance;
    final userId = sessionService.currentUserId;
    final isGuest = sessionService.isGuest;

    if (isGuest) {
      return 'cart_items_guest';
    } else if (userId != null) {
      return 'cart_items_$userId';
    } else {
      return 'cart_items_anonymous';
    }
  }

  /// تحميل السلة من التخزين المحلي
  Future<void> loadFromStorage() async {
    final revision = _revision;
    final loadingKey = await _getCartKey();
    try {
      await _storageQueue;
      final prefs = await SharedPreferences.getInstance();
      final cartKey = await _getCartKey();
      if (cartKey != loadingKey || revision != _revision) return;
      final cartData = prefs.getString(cartKey);

      // تنظيف السلة الحالية أولاً
      _items.clear();

      if (cartData != null) {
        final List<dynamic> jsonList = json.decode(cartData);

        for (final itemJson in jsonList) {
          try {
            final cartItem = CartItem.fromFullJson(
              itemJson as Map<String, dynamic>,
            );
            _items.add(cartItem);
          } catch (e) {
            debugPrint('خطأ في تحميل عنصر السلة: $e');
          }
        }

        // استرجاع اسم المطعم من البيانات الوصفية
        try {
          final metaData = prefs.getString('${cartKey}_meta');
          if (metaData != null) {
            final meta = json.decode(metaData) as Map<String, dynamic>;
            _storeName = meta['storeName'] as String?;
          }
        } catch (_) {}

        debugPrint(
          'تم تحميل ${_items.length} عنصر من السلة للمستخدم: $cartKey',
        );
      } else {
        debugPrint('لا توجد سلة محفوظة للمستخدم: $cartKey');
      }
    } catch (e) {
      if (revision != _revision) return;
      debugPrint('خطأ في تحميل السلة من التخزين: $e');
      // في حالة الخطأ، تنظيف السلة للحماية
      _items.clear();
    } finally {
      _isLoaded = true;
      notifyListeners();
    }
  }

  /// حفظ السلة في التخزين المحلي
  Future<void> saveToStorage() {
    // Capture account and data before awaiting I/O. Serialize writes so an older
    // tap cannot overwrite a newer quantity or resurrect a cleared basket.
    final session = SessionService.instance;
    final key =
        session.isGuest
            ? 'cart_items_guest'
            : session.currentUserId != null
            ? 'cart_items_${session.currentUserId}'
            : 'cart_items_anonymous';
    final data = json.encode(_items.map((item) => item.toJson()).toList());
    final metadata = json.encode({'storeName': _storeName});
    return _storageQueue = _storageQueue
        .then((_) async {
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(key, data);
          await prefs.setString('${key}_meta', metadata);
        })
        .catchError((Object e) {
          debugPrint('Cart persistence failed: $e');
        });
  }

  void setStoreName(String? name) {
    final trimmed = name?.trim();
    if (trimmed == null || trimmed.isEmpty || _storeName == trimmed) return;
    _storeName = trimmed;
    notifyListeners();
    saveToStorage();
  }

  Future<void> clearStorage() {
    final session = SessionService.instance;
    final key =
        session.isGuest
            ? 'cart_items_guest'
            : session.currentUserId != null
            ? 'cart_items_${session.currentUserId}'
            : 'cart_items_anonymous';
    return _storageQueue = _storageQueue
        .then((_) async {
          final prefs = await SharedPreferences.getInstance();
          await prefs.remove(key);
          await prefs.remove('${key}_meta');
        })
        .catchError((Object e) {
          debugPrint('Cart persistence failed: $e');
        });
  }

  /// إضافة عنصر مع التحقق من المطعم
  void addItem(CartItem newItem) {
    // إذا السلة ليست فارغة ومطعم الطلب الجديد مختلف
    if (currentStoreId != null && currentStoreId != newItem.storeId) {
      // لا نفعل شيء هنا، بل نوفّر التحقق في واجهة المستخدم
      return;
    }

    final existing = _items.firstWhereOrNull(
      (item) => item.lineKey == newItem.lineKey,
    );

    if (existing != null) {
      final idx = _items.indexOf(existing);
      final updatedQuantity = existing.quantity + newItem.quantity;
      final unitPrice = existing.unitPrice;
      _items[idx] = CartItem(
        storeId: existing.storeId,
        dish: existing.dish,
        quantity: updatedQuantity,
        unitPrice: unitPrice,
        totalPrice: unitPrice * updatedQuantity,
        selectedOptions: existing.selectedOptions,
        specialInstructions: existing.specialInstructions,
      );
    } else {
      _items.add(newItem);
    }

    _revision++;
    notifyListeners();
    saveToStorage(); // حفظ تلقائي
  }

  void updateItemQuantity(CartItem item, int newQuantity) {
    final idx = _items.indexWhere((r) => r.lineKey == item.lineKey);
    if (idx == -1) return;
    if (newQuantity <= 0) {
      _items.removeAt(idx);
    } else {
      final existing = _items[idx];
      _items[idx] = CartItem(
        storeId: existing.storeId,
        dish: existing.dish,
        quantity: newQuantity,
        unitPrice: existing.unitPrice, // يبقى ثابت
        totalPrice: existing.unitPrice * newQuantity, // فقط هذا يتغير
        selectedOptions: existing.selectedOptions,
        specialInstructions: existing.specialInstructions,
      );
    }
    _revision++;
    notifyListeners();
    saveToStorage(); // حفظ تلقائي
  }

  void changeItemQuantity(CartItem item, int delta) {
    final current = _items.firstWhereOrNull((r) => r.lineKey == item.lineKey);
    if (current == null || delta == 0) return;
    updateItemQuantity(current, current.quantity + delta);
  }

  void removeItem(CartItem item) {
    _items.removeWhere((r) => r.lineKey == item.lineKey);
    _revision++;
    notifyListeners();
    saveToStorage(); // حفظ تلقائي
  }

  void clear() {
    _items.clear();
    _revision++;
    _storeName = null;
    notifyListeners();
    clearStorage(); // مسح من التخزين أيضاً
  }

  GuestCheckoutCartSnapshot captureGuestCheckout() {
    final session = SessionService.instance;
    if (session.isLoggedIn ||
        (!session.isGuest && session.currentUserId != null)) {
      throw StateError('GUEST_CHECKOUT_ONLY');
    }
    return _captureCheckout();
  }

  GuestCheckoutCartSnapshot captureAccountCheckout() {
    final session = SessionService.instance;
    final account = session.currentUserId;
    if (session.isGuest || account == null || account.isEmpty) {
      throw StateError('ACCOUNT_CHECKOUT_ONLY');
    }
    return _captureCheckout(account);
  }

  GuestCheckoutCartSnapshot _captureCheckout([String? account]) {
    final rows =
        (jsonDecode(jsonEncode(_items.map((e) => e.toJson()).toList())) as List)
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList();
    return GuestCheckoutCartSnapshot._(rows, _storeName, account);
  }

  Future<GuestCheckoutCartResult> restoreGuestCheckout(
    GuestCheckoutCartSnapshot snapshot,
    String expectedUserId, {
    bool replaceSavedBasket = false,
  }) async {
    bool sameAccount() =>
        SessionService.instance.isLoggedIn &&
        !SessionService.instance.isGuest &&
        SessionService.instance.currentUserId == expectedUserId &&
        expectedUserId.isNotEmpty;
    await _storageQueue;
    if (!sameAccount() ||
        snapshot._consumed ||
        (snapshot._account != null && snapshot._account != expectedUserId))
      return GuestCheckoutCartResult.accountChanged;
    final current = jsonEncode(_items.map((e) => e.toJson()).toList());
    if (_items.isNotEmpty &&
        current != jsonEncode(snapshot._items) &&
        !replaceSavedBasket) {
      return GuestCheckoutCartResult.conflict;
    }
    _revision++; // A delayed previous account load cannot overwrite this basket.
    _items
      ..clear()
      ..addAll(
        snapshot._items.map(
          (e) => CartItem.fromFullJson(
            Map<String, dynamic>.from(jsonDecode(jsonEncode(e)) as Map),
          ),
        ),
      );
    _storeName = snapshot.storeName;
    _isLoaded = true;
    notifyListeners();
    await saveToStorage();
    if (!sameAccount()) return GuestCheckoutCartResult.accountChanged;
    snapshot._consumed = true;
    return GuestCheckoutCartResult.restored;
  }

  /// مسح السلة عند تغيير الجلسة (بدلاً من الحذف، نحمل السلة الصحيحة)
  Future<void> clearOnSessionChange() async {
    // Invalidate any previous account load before switching baskets.
    _revision++;
    _items.clear();
    _storeName = null;

    // إعادة تحميل السلة المناسبة للمستخدم الجديد
    // هذا سيحمل السلة الفارغة للمستخدم الجديد أو سلته المحفوظة
    await loadFromStorage();

    debugPrint('تم تبديل السلة بسبب تغيير الجلسة');
  }
}
