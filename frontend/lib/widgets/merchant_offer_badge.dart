import 'dart:async';

import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../models/store_discount.dart';
import '../services/browsing_location_service.dart';
import '../services/delivery_address_manager.dart';
import '../services/order_service.dart';
import '../services/session_service.dart';

/// Uses the same eligible merchant offers as the store, regardless of home ads.
class MerchantOfferBadge extends StatefulWidget {
  final String branchId;

  const MerchantOfferBadge({super.key, required this.branchId});

  @override
  State<MerchantOfferBadge> createState() => _MerchantOfferBadgeState();
}

class _MerchantOfferBadgeState extends State<MerchantOfferBadge>
    with WidgetsBindingObserver {
  static final _pending = <String, Future<List<StoreDiscount>>>{};
  static Future<void> _queue = Future.value();
  Timer? _refresh;
  StreamSubscription? _addresses;
  List<StoreDiscount> _offers = [];
  int _request = 0;

  String get _scope {
    final address = DeliveryAddressManager.instance.activeAddress;
    return '${SessionService.instance.currentUserId}:${address?.addressId}:'
        '${BrowsingLocationService.instance.selection?.regionId}:${widget.branchId}';
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _addresses = DeliveryAddressManager.instance.addressStream.listen(
      (_) => _reload(),
    );
    SessionService.instance.addListener(_reload);
    BrowsingLocationService.instance.addListener(_reload);
    _schedule();
  }

  @override
  void didUpdateWidget(MerchantOfferBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.branchId != widget.branchId) _reload();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _reload();
    } else {
      _refresh?.cancel();
      _request++;
    }
  }

  void _reload() {
    _request++;
    setState(() => _offers = []);
    _schedule();
  }

  void _schedule() {
    _refresh?.cancel();
    _refresh = Timer(const Duration(milliseconds: 180), _load);
  }

  Future<void> _load() async {
    final request = ++_request;
    final route = ModalRoute.of(context);
    if (route?.isCurrent == false) {
      _refresh = Timer(const Duration(seconds: 30), _load);
      return;
    }
    final branch = widget.branchId;
    final scope = _scope;
    final activeAddress = DeliveryAddressManager.instance.activeAddress;
    final browsingRegion = BrowsingLocationService.instance.selection?.regionId;
    if (SessionService.instance.isLoggedIn &&
        browsingRegion != null &&
        browsingRegion != activeAddress?.regionId) {
      return;
    }
    final address = activeAddress?.addressId;
    // Stagger requests and skip cards scrolled away while queued.
    final previous = _queue;
    final done = Completer<void>();
    _queue = done.future;
    await previous;
    if (!mounted ||
        scope != _scope ||
        route?.isCurrent == false ||
        request != _request) {
      done.complete();
      return;
    }
    Future<List<StoreDiscount>> fetch() => OrderService()
        .getStoreDiscounts(branch, addressId: address)
        .whenComplete(() => _pending.remove(scope));
    final future = _pending.putIfAbsent(scope, fetch);
    Timer(const Duration(milliseconds: 150), done.complete);
    try {
      final offers = await future;
      if (mounted && scope == _scope && request == _request) {
        setState(() => _offers = List.of(offers));
      }
    } catch (_) {
      if (mounted && scope == _scope && request == _request) {
        setState(() => _offers = []);
      }
    }
    if (!mounted || scope != _scope || request != _request) return;
    final now = DateTime.now();
    var next = const Duration(seconds: 45);
    for (final offer in _offers) {
      final delay = offer.validTo?.difference(now);
      if (delay != null && delay > Duration.zero && delay < next) next = delay;
    }
    _refresh = Timer(next, () {
      setState(
        () => _offers.removeWhere(
          (offer) => offer.validTo?.isAfter(DateTime.now()) == false,
        ),
      );
      _load();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    SessionService.instance.removeListener(_reload);
    BrowsingLocationService.instance.removeListener(_reload);
    _addresses?.cancel();
    _refresh?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_offers.isEmpty) return const SizedBox.shrink();
    return const Text(
      'عروض متاحة',
      style: TextStyle(
        color: AppColors.primary,
        fontSize: 12,
        fontWeight: FontWeight.w700,
      ),
    );
  }
}
