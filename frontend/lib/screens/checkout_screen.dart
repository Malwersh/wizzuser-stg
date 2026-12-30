import '../utils/scheduled_delivery_time.dart';
import '../utils/currency_format.dart';
import '../services/basket_preparation.dart';
import '../widgets/offer_replacement_sheet.dart';
import '../widgets/delivery_location_notice.dart';
import '../utils/iraqi_phone.dart';
import '../widgets/iraqi_mobile_field.dart';
import '../widgets/checkout_delivery_summary.dart';
import '../services/checkout_review_policy.dart';
import 'customer_phone_auth_screen.dart';
import '../models/cart_model.dart';
import '../models/browsing_location.dart';
import '../widgets/checkout_sign_in_panel.dart';
import '../services/point_invoice_321.dart';
import '../services/browsing_location_service.dart';
import '../services/iraqi_delivery_details.dart';
import '../widgets/checkout_address_editor.dart';
import '../widgets/discount_notice_sheet.dart';
import '../services/checkout_invoice_store.dart';
import '../services/checkout_offer_comparison.dart';
import '../services/platform_benefits_service.dart';
import '../widgets/merchant_offer_picker.dart';
import '../models/platform_benefit.dart';
import '../widgets/checkout_benefits_sheet.dart';
import '../widgets/basket_line_card.dart' show basketMoney;
import '../services/offer_checkout_failures.dart';
import '../services/storefront_pricing.dart';
import '../services/delivery_address_manager.dart';
import '../models/delivery_address.dart';
import '../widgets/storefront_value.dart';
// lib/screens/checkout_screen.dart
import '../constants/app_colors.dart';
import '../config/api_config.dart';
import '../services/business_service.dart';
import '../services/delivery_quote_checkout.dart';
import '../widgets/commercial_confirmation_sheet.dart';
import '../widgets/driver_tip_selector.dart';
import 'dart:convert';

import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/order_model.dart';
import '../models/address_model.dart';
import '../models/store_discount.dart';
import '../providers/app_state_provider.dart';
import '../services/address_service.dart';
import '../services/session_service.dart';
import '../services/order_service.dart';
import '../services/pending_offer.dart';
import '../services/business_status_service.dart';
import 'order_tracking_screen.dart';
import 'address_selection_screen.dart';

class CheckoutScreen extends StatefulWidget {
  final String? storeId;
  final String? storeName;

  const CheckoutScreen({super.key, this.storeId, this.storeName});

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  bool _identityTransition = false;
  String? _checkoutOwnerId = SessionService.instance.currentUserId;
  bool get _hasCheckoutAccount =>
      SessionService.instance.isLoggedIn &&
      !SessionService.instance.isGuest &&
      SessionService.instance.currentUserId?.isNotEmpty == true &&
      SessionService.instance.accessToken?.isNotEmpty == true;
  bool get _checkoutIdentityReady =>
      !_identityTransition &&
      _hasCheckoutAccount &&
      _checkoutOwnerId == SessionService.instance.currentUserId;

  Future<void> _verifyCheckoutIdentity() async {
    if (_identityTransition || _hasCheckoutAccount) return;
    final appState = context.read<AppStateProvider>();
    final session = SessionService.instance;
    final previousAccount = session.isGuest ? null : session.currentUserId;
    final selectedPoint = BrowsingLocationService.instance.selection;
    setState(() => _identityTransition = true);
    try {
      final snapshot =
          previousAccount == null
              ? appState.cart.captureGuestCheckout()
              : appState.cart.captureAccountCheckout();
      final done = await Navigator.push<bool>(
        context,
        MaterialPageRoute(
          builder: (_) => const CustomerPhoneAuthScreen(returnToCaller: true),
        ),
      );
      if (!mounted) return;
      if (done != true || !_hasCheckoutAccount) {
        if (_hasCheckoutAccount) Navigator.pop(context);
        return;
      }
      final account = SessionService.instance.currentUserId!;
      await appState.waitForCheckoutCartIdentity();
      if (!mounted) return;
      var restored = await appState.cart.restoreGuestCheckout(
        snapshot,
        account,
      );
      if (!mounted) return;
      if (restored == GuestCheckoutCartResult.conflict) {
        final replace = await showModalBottomSheet<bool>(
          context: context,
          showDragHandle: true,
          backgroundColor: Colors.white,
          builder:
              (context) => Directionality(
                textDirection: TextDirection.rtl,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'لديك سلة محفوظة لحسابك',
                        style: TextStyle(
                          fontSize: 20,
                          color: AppColors.secondaryDark,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        'هل تريد متابعة سلة ${snapshot.storeName ?? widget.storeName ?? 'هذا الطلب'} بدل السلة المحفوظة؟',
                      ),
                      const SizedBox(height: 20),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: AppColors.primary,
                          foregroundColor: AppColors.secondaryDark,
                        ),
                        onPressed: () => Navigator.pop(context, true),
                        child: const Text('متابعة بسلة الطلب الحالية'),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.secondaryDark,
                        ),
                        onPressed: () => Navigator.pop(context, false),
                        child: const Text('الرجوع إلى السلة المحفوظة'),
                      ),
                    ],
                  ),
                ),
              ),
        );
        if (!mounted) return;
        if (replace != true) {
          Navigator.pop(context);
          return;
        }
        restored = await appState.cart.restoreGuestCheckout(
          snapshot,
          account,
          replaceSavedBasket: true,
        );
      }
      if (!mounted) return;
      if (restored != GuestCheckoutCartResult.restored ||
          account != SessionService.instance.currentUserId) {
        Navigator.pop(context);
        return;
      }
      if (selectedPoint != null) {
        // Retain the chosen public pin, never an old account's saved-address identity.
        await BrowsingLocationService.instance.select(
          BrowsingLocation(
            regionId: selectedPoint.regionId,
            regionName: selectedPoint.regionName,
            source: 'region',
            latitude: selectedPoint.latitude,
            longitude: selectedPoint.longitude,
            addressText: selectedPoint.regionName,
          ),
        );
      }
      if (!mounted || account != SessionService.instance.currentUserId) return;
      _checkoutOwnerId = account;
      _selectedAddress = null;
      _editingDeliveryDetails = true;
      _isLoggedInWithEmail = false;
      _isLoggedInWithPhone = false;
      _guestNameController.clear();
      _guestPhoneController.clear();
      _guestEmailController.clear();
      _guestName = '';
      _guestPhone = '';
      _guestEmail = '';
      await _quotedCheckout.restore();
      await _initializeUserData();
    } catch (_) {
      if (mounted)
        _showMessage(
          'تعذر استعادة المتابعة. سلتك محفوظة؛ ارجع إليها وحاول مجددًا.',
          isError: true,
        );
    } finally {
      if (mounted) {
        setState(() => _identityTransition = false);
        if (_checkoutIdentityReady) {
          unawaited(_loadUserAddress());
          unawaited(_loadStoreDiscounts());
        }
      }
    }
  }

  final OrderService _orderService = OrderService();
  late final DeliveryQuoteCheckout _quotedCheckout;
  StreamSubscription<DeliveryAddress?>? _activeAddressUpdates;
  bool get _quotesEnabled => ApiConfig.deliveryQuotesEnabled;
  String? _branchId(AppStateProvider state) =>
      widget.storeId ??
      (state.cartItems.isEmpty
          ? null
          : state.cartItems.first['store_id'] as String?);
  Map<String, dynamic>? _invoice;
  String? _invoiceScope;
  String? _invoiceError;
  bool _invoiceLoading = false;
  Timer? _invoiceDebounce;
  Timer? _invoiceRefreshTimer;
  int _invoiceGeneration = 0;
  final _invoices = CheckoutInvoiceStore.instance;
  final _pointInvoices = PointInvoice321.instance;
  Map<String, dynamic>? _confirmedPricingPoint;
  String? _pricingSelectionKey;
  Timer? _pointInvoiceDebounce;
  String? _automaticDeliveryId() {
    final state = context.read<AppStateProvider>();
    final branch = _branchId(state);
    if (branch == null) return null;
    final request = PointInvoice321.basketRequest(branch, state.cartItems);
    final pending = PendingOffer.current;
    if (request == null || pending?.automaticDelivery != true) return null;
    final point = request['pricingPoint'];
    if (!pending!.matchesBasket(
      branch,
      state.cartItems,
      point['latitude'],
      point['longitude'],
    ))
      return null;
    final address = _selectedAddress;
    if (address != null &&
        !_editingDeliveryDetails &&
        (address.latitude != point['latitude'] ||
            address.longitude != point['longitude']))
      return null;
    return pending.offer['id'] as String?;
  }

  Map<String, dynamic>? _pointInvoiceRequest() {
    if (!PointInvoice321.enabled || !_checkoutIdentityReady) return null;
    final state = context.read<AppStateProvider>(),
        selection = BrowsingLocationService.instance.selection;
    final selected = _selectedAddress;
    final point =
        !_editingDeliveryDetails &&
                selected?.latitude != null &&
                selected?.longitude != null
            ? {'latitude': selected!.latitude, 'longitude': selected.longitude}
            : (_pricingSelectionKey == jsonEncode(selection?.toJson())
                    ? _confirmedPricingPoint
                    : null) ??
                (selection?.hasPoint == true
                    ? {
                      'latitude': selection!.latitude,
                      'longitude': selection.longitude,
                    }
                    : null);
    final branch = _branchId(state);
    if (point == null || branch == null || state.cartItems.isEmpty) return null;
    final request = invoiceRequest(
      branch: branch,
      items: state.cartItems,
      address: {},
      storeName:
          widget.storeName ?? state.cartItems.first['store_name'] ?? 'المطعم',
      storeAddress:
          state.cartItems.first['store_address'] ?? 'العنوان غير محدد',
      tip: _driverTipIqd,
      discount: _effectiveDiscount,
      discountId: _selectedDiscountId,
      platformDiscountId:
          _selectedBenefit?.isDelivery == false
              ? _selectedBenefit!.id
              : _platformDiscountId,
      deliveryBenefitId:
          _selectedBenefit?.isDelivery == true
              ? _selectedBenefit!.id
              : (_deliveryBenefitId ?? _automaticDeliveryId()),
      promoCode: _appliedPromoCode,
      merchantOfferCode: _merchantOfferCode,
      offerSlideId:
          PendingOffer.current?.merchantId == branch &&
                  PendingOffer.current?.slideId.isNotEmpty == true
              ? PendingOffer.current?.slideId
              : null,
    );
    request.remove('deliveryAddress');
    request['pricingPoint'] = point;
    return request;
  }

  void _schedulePointInvoice() {
    if (_pointInvoiceDebounce?.isActive == true ||
        !ApiConfig.commercialPricingEnabled)
      return;
    final request = _pointInvoiceRequest();
    if (request == null || _pointInvoices.peek(request) != null) return;
    _pointInvoiceDebounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        final latest = _pointInvoiceRequest();
        if (latest != null) unawaited(_pointInvoices.ensure(latest));
      }
    });
  }

  Map<String, dynamic>? _invoiceRequest() {
    if (!_checkoutIdentityReady) return null;
    if (!mounted || _selectedAddress == null || _editingDeliveryDetails)
      return null;
    final state = context.read<AppStateProvider>();
    final branch = _branchId(state);
    if (branch == null || state.cartItems.isEmpty) return null;
    return invoiceRequest(
      branch: branch,
      items: state.cartItems,
      storeName:
          widget.storeName ?? state.cartItems.first['store_name'] ?? 'المطعم',
      storeAddress:
          state.cartItems.first['store_address'] ?? 'العنوان غير محدد',
      address: {
        'id': _selectedAddress!.id,
        'latitude': _selectedAddress!.latitude,
        'longitude': _selectedAddress!.longitude,
        'fullAddress': _selectedAddress!.fullAddress,
      },
      tip: _driverTipIqd,
      discount: _effectiveDiscount,
      discountId: _selectedDiscountId,
      platformDiscountId:
          _selectedBenefit?.isDelivery == false
              ? _selectedBenefit!.id
              : _platformDiscountId,
      deliveryBenefitId:
          _selectedBenefit?.isDelivery == true
              ? _selectedBenefit!.id
              : (_deliveryBenefitId ?? _automaticDeliveryId()),
      promoCode: _appliedPromoCode,
      merchantOfferCode: _merchantOfferCode,
      offerSlideId:
          PendingOffer.current?.merchantId == branch &&
                  PendingOffer.current?.slideId.isNotEmpty == true
              ? PendingOffer.current?.slideId
              : null,
    );
  }

  String _invoiceKey() {
    final request = _invoiceRequest();
    return request == null ? '' : _invoices.key(request);
  }

  void _invoiceStoreChanged() {
    if (mounted) setState(() {});
  }

  void _scheduleInvoice() {
    if (_pointInvoiceRequest() != null) return;
    if (!mounted ||
        !ApiConfig.commercialPricingEnabled ||
        !_quotesEnabled ||
        !_quotedCheckout.ready ||
        _quotedCheckout.pending ||
        _quotedCheckout.busy ||
        _isLoading ||
        _preparingReview ||
        _invoiceLoading ||
        _invoiceDebounce?.isActive == true)
      return;
    final request = _invoiceRequest();
    if (request == null ||
        _invoices.peek(request) != null ||
        _invoices.loading(request) ||
        _invoices.error(request) != null)
      return;
    _invoiceDebounce = Timer(
      const Duration(milliseconds: 250),
      _refreshInvoice,
    );
  }

  Future<void> _refreshInvoice({
    bool retry = false,
    bool refresh = false,
  }) async {
    if (!mounted ||
        !_quotedCheckout.ready ||
        _quotedCheckout.busy ||
        _quotedCheckout.pending ||
        _isLoading ||
        _preparingReview ||
        !_discountCurrent)
      return;
    final request = _invoiceRequest();
    if (request == null) return;
    final scope = _invoices.key(request), generation = ++_invoiceGeneration;
    setState(() {
      _invoiceLoading = true;
    });
    final result = await _invoices.ensure(
      request,
      retry: retry,
      refresh: refresh,
    );
    if (!mounted || generation != _invoiceGeneration) return;
    setState(() {
      _invoiceLoading = false;
      if (scope == _invoiceKey()) {
        final quote = result?.quote ?? _invoices.routeQuote(request);
        if (quote != null) {
          _quotedCheckout.adoptCachedQuote(
            quote,
            SessionService.instance.currentUserId!,
          );
        }
        if (result != null) {
          _invoice = result.proposal;
          _invoiceScope = scope;
        }
        _invoiceError = _invoices.error(request);
      }
    });
  }

  void _rememberReviewedInvoice(Map<String, dynamic> proposal) {
    final request = _invoiceRequest(), quote = _quotedCheckout.quote;
    if (request == null || quote == null) return;
    _invoices.remember(request, proposal, quote);
    setState(() {
      _invoice = Map<String, dynamic>.from(proposal);
      _invoiceScope = _invoices.key(request);
      _invoiceError = null;
      _invoiceLoading = false;
    });
  }

  void _quoteChanged() {
    _scheduleInvoice();
    if (mounted &&
        (PendingOffer.current != null ||
            ApiConfig.commercialPricingEnabled && _quotedCheckout.ready)) {
      _pendingCartChanged();
    }
    if (mounted)
      setState(() {
        final pendingTip = _quotedCheckout.pendingTipIqd;
        if (pendingTip != null) _driverTipIqd = pendingTip;
      });
  }

  Future<void> _syncActiveAddress() async {
    final a = _selectedAddress;
    if (a == null || a.latitude == null || a.longitude == null) return;
    final current = DeliveryAddressManager.instance.activeAddress;
    if (current?.addressId == a.id &&
        current?.latitude == a.latitude &&
        current?.longitude == a.longitude)
      return;
    await DeliveryAddressManager.instance.setActiveAddress(
      DeliveryAddress.fromJson({
        'addressId': a.id,
        'userId': a.userId,
        'formattedAddress': a.fullAddress,
        'latitude': a.latitude,
        'longitude': a.longitude,
        'label': a.name,
        'city': a.district,
        'regionId': a.regionId,
        'source': 'saved',
        'timestamp': a.updatedAt.toIso8601String(),
      }),
    );
  }

  Future<void> _loadQuote({bool renew = false}) async {
    if (!_checkoutIdentityReady) return;
    if (!_quotesEnabled ||
        !mounted ||
        _selectedAddress == null ||
        _editingDeliveryDetails)
      return;
    await SessionService.instance.getToken();
    if (!mounted) return;
    await _syncActiveAddress();
    if (!mounted) return;
    final state = context.read<AppStateProvider>();
    final branch = _branchId(state);
    if (branch != null) {
      // Prepare the binding quote while the customer reviews the form. The final
      // review still checks expiry and the server prices the exact basket.
      if (!ApiConfig.commercialPricingEnabled) {
        await _quotedCheckout.ensureFresh(branch, _selectedAddress!.id);
        return;
      }
      final point = _pointInvoiceRequest();
      if (point != null) {
        unawaited(_pointInvoices.ensure(point));
        return;
      }
      final request = _invoiceRequest();
      final cached = request == null ? null : _invoices.peek(request);
      if (cached != null)
        _quotedCheckout.adoptCachedQuote(
          cached.quote,
          SessionService.instance.currentUserId!,
        );
      if (cached == null) {
        await _refreshInvoice(retry: renew);
      }
      _scheduleInvoice();
    }
  }

  Future<void> _ensureQuoteFresh(
    String branch,
    String address, {
    bool prepareInvoice = false,
  }) async {
    if (!_checkoutIdentityReady) return;
    await SessionService.instance.getToken();
    if (!mounted) return;
    final request = _invoiceRequest();
    if (prepareInvoice &&
        ApiConfig.commercialPricingEnabled &&
        request != null) {
      final cached = _invoices.peek(request);
      final fresh =
          cached != null &&
                  cached.quote.expiresAt.difference(DateTime.now()) >=
                      const Duration(seconds: 45)
              ? cached
              : await _invoices.ensure(request, refresh: true, retry: true);
      if (!mounted) return;
      if (fresh != null)
        _quotedCheckout.adoptCachedQuote(
          fresh.quote,
          SessionService.instance.currentUserId!,
        );
    }
    await _quotedCheckout.ensureFresh(branch, address);
  }

  bool _quoteMatches(AppStateProvider state) =>
      _selectedAddress != null &&
      _branchId(state) != null &&
      _quotedCheckout.matches(_branchId(state)!, _selectedAddress!.id);

  double get _actualDeliveryFee =>
      _quotesEnabled ? (_quotedCheckout.quote?.fee ?? 0) : 10.0;
  PlatformBenefit? _selectedBenefit;
  String? _validatedDiscountContext;
  String? _pendingAttemptContext;
  bool _applyingPending = false;
  String? _autoItemContext, _autoItemId;
  bool _autoItemsEnabled = true;
  AppStateProvider? _cartListener;
  String _discountContext({bool includeTip = false}) {
    final state = context.read<AppStateProvider>();
    return jsonEncode([
      SessionService.instance.currentUserId,
      _branchId(state),
      state.cartItems,
      _selectedAddress?.id,
      _actualDeliveryFee,
      // Tips change final consent, but are not inputs to discount eligibility.
      if (includeTip) _driverTipIqd,
      if (includeTip) _selectedBenefit?.id,
      if (includeTip) _selectedDiscountId,
      if (includeTip) _appliedPromoCode,
      if (includeTip) _merchantOfferCode,
    ]);
  }

  bool get _discountCurrent =>
      (_selectedDiscountId == null &&
          _appliedPromoCode == null &&
          _platformDiscountId == null &&
          _deliveryBenefitId == null &&
          _selectedBenefit == null) ||
      (_validatedDiscountContext == _discountContext() &&
          (!_quotesEnabled || _quoteMatches(context.read<AppStateProvider>())));
  double get _effectiveDiscount => _discountCurrent ? _discount : 0;
  DetailedAddress? _selectedAddress;
  bool _editingDeliveryDetails = false;
  bool? _deliveryStep;
  bool _savingDeliveryStep = false;
  final _addressEditorController = CheckoutAddressEditorController();
  Map<String, dynamic>? _displayedCommercialInvoice;
  String? _displayedCommercialScope;
  bool get _deliveryReady =>
      _selectedAddress != null &&
      (BrowsingLocationService.instance.selection == null ||
          _completeDeliveryDetails) &&
      _guestNameController.text.trim().isNotEmpty &&
      IraqiPhone.valid(_guestPhoneController.text);

  void _openDeliveryStep() {
    if (_quotedCheckout.pending || _preparingReview || _isLoading) return;
    setState(() => _deliveryStep = true);
  }

  Future<void> _continueToPayment() async {
    if (_savingDeliveryStep || !_checkoutIdentityReady) return;
    FocusScope.of(context).unfocus();
    if (_guestNameController.text.trim().isEmpty ||
        !IraqiPhone.valid(_guestPhoneController.text)) {
      _showMessage('أدخل اسم المستلم ورقم هاتف صحيح', isError: true);
      return;
    }
    _guestPhoneController.text = IraqiPhone.normalize(
      _guestPhoneController.text,
    );
    _guestPhone = _guestPhoneController.text;
    FocusScope.of(context).unfocus();
    setState(() => _savingDeliveryStep = true);
    try {
      if (_editingDeliveryDetails || _selectedAddress == null) {
        if (!_addressEditorController.attached) {
          _showMessage('اختر عنوان التوصيل أولًا', isError: true);
          return;
        }
        final saved = await _addressEditorController.submit();
        if (!mounted || !saved || !_checkoutIdentityReady) return;
      }
      if (!_deliveryReady) {
        _showMessage(
          'أكمل الحي وأقرب نقطة دالة وحدد موقع التوصيل',
          isError: true,
        );
        return;
      }
      final address = _selectedAddress;
      if (address?.latitude != null && address?.longitude != null) {
        final accepted = await confirmDeliveryDistance(
          context,
          address!.latitude!,
          address.longitude!,
        );
        if (!mounted ||
            !accepted ||
            !_checkoutIdentityReady ||
            _selectedAddress != address)
          return;
      }
      await _autoApplyOffer();
      if (!mounted) return;
      setState(() => _deliveryStep = false);
    } finally {
      if (mounted) setState(() => _savingDeliveryStep = false);
    }
  }

  bool get _completeDeliveryDetails =>
      !_editingDeliveryDetails &&
      _selectedAddress != null &&
      IraqiDeliveryDetails.meaningful(_selectedAddress!.neighborhood) &&
      IraqiDeliveryDetails.meaningful(_selectedAddress!.landmark);
  PaymentMethod _selectedPaymentMethod = PaymentMethod.cash;
  String get _deliveryInstructions => _instructionsController.text.trim();
  int _driverTipIqd = 0;
  DateTime? _scheduledDeliveryAt;
  bool _isLoading = false;
  bool _preparingReview = false;

  // Merchant discounts
  List<StoreDiscount> _availableDiscounts = [];
  String? _selectedDiscountId;
  double _discount = 0.0;
  bool _isLoadingDiscounts = false;
  String? _discountLoadError;
  int _discountAttempt = 0;
  bool _isValidatingDiscount = false;

  // Platform promo code
  String? _merchantOfferCode;
  final TextEditingController _promoCodeController = TextEditingController();
  String? _appliedPromoCode;
  String? _platformDiscountId;
  String? _deliveryBenefitId;
  double _deliveryBenefitSaving = 0;
  double get _effectiveDeliveryBenefitSaving =>
      _deliveryBenefitId != null && _discountCurrent
          ? _deliveryBenefitSaving
          : 0;
  List<dynamic> _discountLines = [];

  // Kept separately so a failed switch between discount types
  // restores the previously applied amount instead of wiping it
  double _promoDiscountAmount = 0.0;
  double _merchantDiscountAmount = 0.0;

  // User information for checkout
  bool _isGuestUser = false;
  String _guestName = '';
  String _guestPhone = '';
  String _guestEmail = '';

  // User login type detection
  bool _isLoggedInWithEmail = false;
  bool _isLoggedInWithPhone = false;
  String _userExistingEmail = '';
  String _userExistingPhone = '';

  final TextEditingController _instructionsController = TextEditingController();
  final _restaurantNotesController = TextEditingController();
  final TextEditingController _guestNameController = TextEditingController();
  final TextEditingController _guestPhoneController = TextEditingController();
  final TextEditingController _guestEmailController = TextEditingController();
  final GlobalKey<FormState> _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    BrowsingLocationService.instance.addListener(_browsingSelectionChanged);
    StorefrontPricing.instance.addListener(_quoteChanged);
    _invoices.addListener(_invoiceStoreChanged);
    _pointInvoices.addListener(_invoiceStoreChanged);
    _invoiceRefreshTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      if (!mounted ||
          ModalRoute.of(context)?.isCurrent != true ||
          WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
          _quotedCheckout.busy ||
          _isLoading ||
          _preparingReview ||
          _invoiceLoading)
        return;
      final point = _pointInvoiceRequest();
      if (point != null) {
        unawaited(_pointInvoices.warmRequest(point));
        return;
      }
      final request = _invoiceRequest();
      if (request == null) return;
      final invoice = _invoices.peek(request);
      if (invoice == null ||
          invoice.expiresAt.difference(DateTime.now()) <=
              const Duration(seconds: 30)) {
        unawaited(_refreshInvoice(refresh: true));
      }
    });
    _quotedCheckout = DeliveryQuoteCheckout(
      account: () => SessionService.instance.currentUserId,
      token: () => SessionService.instance.accessToken,
    )..addListener(_quoteChanged);
    _activeAddressUpdates = DeliveryAddressManager.instance.addressStream
        .listen((address) {
          if (!mounted ||
              address == null ||
              _selectedAddress == null ||
              _quotedCheckout.pending)
            return;
          if (address.addressId == _selectedAddress!.id &&
              address.latitude == _selectedAddress!.latitude &&
              address.longitude == _selectedAddress!.longitude)
            return;
          _discountAttempt++;
          _quotedCheckout.invalidate();
          unawaited(_loadUserAddress());
        });
    if (_quotesEnabled && _checkoutIdentityReady) {
      _quotedCheckout.restore().then((_) {
        if (mounted) _loadQuote();
      });
    }
    // تأخير تهيئة البيانات لتحسين الأداء
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _cartListener = context.read<AppStateProvider>();
      _cartListener!.addListener(_pendingCartChanged);
      PendingOffer.revision.addListener(_pendingCartChanged);
      if (_checkoutIdentityReady) {
        _initializeUserData().then((_) => _autoApplyOffer());
      }
      _loadStoreDiscounts();
      _clearLegacyPendingPromo();
    });
  }

  /// If the user tapped a promo code on the home-screen floating card,
  /// it is stored as pending — prefill and apply it automatically here.
  void _pendingCartChanged() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _autoApplyOffer();
    });
  }

  Future<void> _autoApplyOffer() async {
    if (!_checkoutIdentityReady) return;
    if (!mounted ||
        _isValidatingDiscount ||
        _applyingPending ||
        _selectedAddress == null)
      return;
    var pending = PendingOffer.current;
    final browsing = BrowsingLocationService.instance.selection;
    final cart = context.read<AppStateProvider>();
    if (pending != null &&
        pending.offer['automaticBasketScope'] != null &&
        !pending.matchesBasket(
          _branchId(cart) ?? '',
          cart.cartItems,
          browsing?.latitude ?? _selectedAddress?.latitude,
          browsing?.longitude ?? _selectedAddress?.longitude,
        )) {
      PendingOffer.clear(dismissAutomatic: false);
      pending = null;
    }
    if (pending?.automaticDelivery == true && _automaticDeliveryId() != null) {
      final request = _pointInvoiceRequest();
      if (request != null) await _pointInvoices.ensure(request);
      if (!mounted ||
          PendingOffer.current != pending ||
          _automaticDeliveryId() == null)
        return;
      final invoice = request == null ? null : _pointInvoices.peek(request);
      if (invoice == null) return;
      setState(() {
        _deliveryBenefitId = pending!.offer['id'] as String;
        _deliveryBenefitSaving =
            (pending.offer['savingMinor'] as num).toDouble() / 1000;
        _validatedDiscountContext = _discountContext();
      });
      return;
    }
    if (pending == null) {
      await _autoApplyItemOffer();
      return;
    }
    final state = context.read<AppStateProvider>();
    if ((pending.merchantId.isNotEmpty &&
            pending.merchantId != _branchId(state)) ||
        state.cartItems.isEmpty)
      return;
    if (_quotesEnabled && !_quoteMatches(state)) {
      final branch = _branchId(state);
      if (branch == null) return;
      await _quotedCheckout.ensureFresh(branch, _selectedAddress!.id);
      if (!mounted || !_quoteMatches(state)) return;
    }
    final key = _discountContext();
    if (_pendingAttemptContext == key) return;
    _pendingAttemptContext = key;
    _applyingPending = true;
    try {
      final offer = pending.offer;
      if (offer['deliveryBenefitId'] is String)
        _deliveryBenefitId = offer['deliveryBenefitId'] as String;
      if (offer['source'] == 'merchant') {
        await _selectDiscount(
          StoreDiscount(
            discountId: offer['id'],
            businessId: pending.merchantId,
            title: offer['title'] ?? '',
            description: offer['description'] ?? '',
            type: offer['type'] ?? 'percentage',
            value: (offer['value'] as num?)?.toDouble() ?? 0,
          ),
        );
      } else {
        _promoCodeController.text = offer['code'] ?? '';
        await _applyPromoCode();
      }
    } finally {
      _applyingPending = false;
      if (mounted) {
        setState(() => _isValidatingDiscount = false);
        if (key != _discountContext()) _pendingCartChanged();
      }
    }
  }

  Future<void> _autoApplyItemOffer() async {
    if (!mounted ||
        !_autoItemsEnabled ||
        _isValidatingDiscount ||
        _applyingPending ||
        _selectedAddress == null ||
        _selectedBenefit != null ||
        _appliedPromoCode != null ||
        _platformDiscountId != null ||
        _deliveryBenefitId != null)
      return;
    if (_selectedDiscountId != null && _selectedDiscountId != _autoItemId)
      return;
    final state = context.read<AppStateProvider>(),
        branch = _branchId(context.read<AppStateProvider>());
    if (branch == null || state.cartItems.isEmpty) return;
    if (_quotesEnabled && ApiConfig.commercialPricingEnabled) {
      await _autoCompareCommercialOffers(branch);
      return;
    }
    if (_quotesEnabled && !_quoteMatches(state)) {
      if (!_availableDiscounts.any(
        (d) =>
            ['specificItems', 'specificCategories'].contains(d.applicability),
      ))
        return;
      await _quotedCheckout.ensureFresh(branch, _selectedAddress!.id);
      if (!mounted || !_quoteMatches(state)) return;
    }
    final key = _discountContext();
    if (_autoItemContext == key) return;
    final candidates =
        _availableDiscounts
            .where(
              (d) => [
                'specificItems',
                'specificCategories',
              ].contains(d.applicability),
            )
            .toList();
    if (candidates.isEmpty) return;
    _autoItemContext = key;
    _applyingPending = true;
    setState(() => _isValidatingDiscount = true);
    try {
      StoreDiscount? best;
      Map<String, dynamic>? bestPreview;
      double savings = 0;
      for (var offset = 0; offset < candidates.length; offset += 4) {
        final group = candidates.skip(offset).take(4).toList();
        final results = await Future.wait(
          group.map(
            (d) => _orderService.validateDiscount(
              storeId: branch,
              discountId: d.discountId,
              orderTotal: state.cartTotal,
              items: List<Map<String, dynamic>>.from(state.cartItems),
              deliveryFee: _actualDeliveryFee,
              addressId: _selectedAddress!.id,
            ),
          ),
        );
        if (!mounted || key != _discountContext()) return;
        for (var i = 0; i < results.length; i++) {
          final amount = (results[i]['discount'] as num?)?.toDouble() ?? 0;
          if (results[i]['valid'] == true && amount > savings) {
            best = group[i];
            bestPreview = Map<String, dynamic>.from(results[i]);
            savings = amount;
          }
        }
      }
      if (best != null) {
        _autoItemId = best.discountId;
        await _selectDiscount(best, preview: bestPreview, previewContext: key);
      } else if (_selectedDiscountId == _autoItemId) {
        await _selectDiscount(null);
      }
    } finally {
      _applyingPending = false;
      if (mounted) {
        setState(() => _isValidatingDiscount = false);
        if (key != _discountContext()) _pendingCartChanged();
      }
    }
  }

  Future<void> _autoCompareCommercialOffers(String branch) async {
    final request = _invoiceRequest();
    final quote = _quotedCheckout.quote;
    if (request == null ||
        quote == null ||
        !_quotedCheckout.ready ||
        _quotedCheckout.busy ||
        _quotedCheckout.pending ||
        _preparingReview ||
        _isLoading ||
        !_quoteMatches(context.read<AppStateProvider>()) ||
        _isLoadingDiscounts ||
        _discountLoadError != null) {
      return;
    }
    // The server's public feed excludes private codes. Revalidate against the
    // current basket and address even when the feed already says eligible.
    final candidates = _availableDiscounts
        .where(
          (offer) => offer.businessId == branch && offer.discountId.isNotEmpty,
        )
        .map((offer) => offer.discountId)
        .toSet();
    if (candidates.isEmpty && _autoItemId == null) return;
    String scope() => jsonEncode([
      _discountContext(includeTip: true),
      _quotedCheckout.quote?.id,
      _availableDiscounts.map((offer) => offer.discountId).toList()..sort(),
    ]);
    final key = scope();
    if (_autoItemContext == key) return;
    bool scopeCurrent() =>
        mounted &&
        _checkoutIdentityReady &&
        !_editingDeliveryDetails &&
        _autoItemsEnabled &&
        PendingOffer.current == null &&
        !_quotedCheckout.pending &&
        !_preparingReview &&
        !_isLoading &&
        scope() == key;
    _autoItemContext = key;
    _applyingPending = true;
    setState(() => _isValidatingDiscount = true);
    try {
      final result = await compareCheckoutGoodsOffers(
        publicOfferIds: candidates,
        previousOfferId: _autoItemId,
        scopeCurrent: scopeCurrent,
        preview: (id) => _quotedCheckout.previewInvoice({
          ...request,
          'discountId': id,
          'discount': 0,
        }),
      );
      if (result == null || !scopeCurrent()) return;
      final invoice = result.invoice;
      final expiration = DateTime.parse(invoice['expiresAt'] as String);
      if (!DateTime.now().isBefore(expiration)) return;
      final amount = (invoice['discount']['minorAmount'] as int) / 1000;
      setState(() {
        _selectedDiscountId = _autoItemId = result.offerId;
        _merchantDiscountAmount = _discount = amount;
        _discountLines = invoice['discountLines'] as List? ?? [];
        _validatedDiscountContext = _discountContext();
        _autoItemContext = scope();
      });
      _scheduleInvoice();
    } catch (_) {
      // Keep the current selection if an invoice could not be compared.
      // A new quote or basket permits a fresh comparison.
    } finally {
      _applyingPending = false;
      if (mounted) {
        setState(() => _isValidatingDiscount = false);
        if (_autoItemContext != scope()) _pendingCartChanged();
        _scheduleInvoice();
      }
    }
  }

  Future<void> _clearLegacyPendingPromo() async {
    // Unscoped legacy selections cannot safely be attached to the current account.
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('pending_promo_code');
  }

  Future<void> _loadStoreDiscounts() async {
    if (!_checkoutIdentityReady) return;
    final appState = Provider.of<AppStateProvider>(context, listen: false);
    final storeId =
        widget.storeId ??
        (appState.cartItems.isNotEmpty
            ? appState.cartItems.first['store_id']
            : null);
    if (storeId == null || storeId.toString().isEmpty) return;

    setState(() {
      _isLoadingDiscounts = true;
      _availableDiscounts = [];
      _discountLoadError = null;
    });

    final scope = [
      SessionService.instance.currentUserId,
      storeId.toString(),
      _selectedAddress?.id,
    ];
    try {
      final discounts = await _orderService.getStoreDiscounts(
        storeId.toString(),
        addressId: _selectedAddress?.id,
      );
      if (!mounted ||
          scope[0] != SessionService.instance.currentUserId ||
          scope[1] != _branchId(context.read<AppStateProvider>()) ||
          scope[2] != _selectedAddress?.id)
        return;
      setState(() {
        _availableDiscounts = discounts;
        _isLoadingDiscounts = false;
        _discountLoadError = null;
      });
      await _autoApplyOffer();
    } catch (_) {
      if (!mounted ||
          scope[0] != SessionService.instance.currentUserId ||
          scope[1] != _branchId(context.read<AppStateProvider>()) ||
          scope[2] != _selectedAddress?.id)
        return;
      setState(() {
        _availableDiscounts = [];
        _isLoadingDiscounts = false;
        _discountLoadError = 'تعذر تحميل العروض';
      });
    }
  }

  Future<void> _applyMerchantOfferCode() async {
    if (_isValidatingDiscount || _quotedCheckout.pending) return;
    final code = _promoCodeController.text.trim();
    final state = context.read<AppStateProvider>();
    final branch = _branchId(state);
    if (code.isEmpty || branch == null) {
      _showMessage('أدخل كود خصم المطعم أولًا', isError: true);
      return;
    }
    final address = _selectedAddress;
    setState(() => _isValidatingDiscount = true);
    if (_quotesEnabled && address != null) {
      await _ensureQuoteFresh(branch, address.id);
      if (!mounted) return;
    }
    if (_quotesEnabled && !_quoteMatches(state)) {
      setState(() => _isValidatingDiscount = false);
      _showMessage(
        'تعذر التحقق من الخصم؛ حدّث عنوان التوصيل وأعد المحاولة',
        isError: true,
      );
      return;
    }
    final attempt = ++_discountAttempt;
    final scope = _discountContext();
    final result = await _orderService.validateDiscount(
      storeId: branch,
      merchantOfferCode: code,
      orderTotal: state.cartTotal,
      items: state.cartItems,
      deliveryFee: _actualDeliveryFee,
      deliveryBenefitId:
          _deliveryBenefitId ??
          _automaticDeliveryId() ??
          (_selectedBenefit?.isDelivery == true ? _selectedBenefit!.id : null),
      addressId: _selectedAddress?.id,
    );
    if (!mounted || attempt != _discountAttempt) return;
    final id = result['discountId'];
    final accepted =
        scope == _discountContext() &&
        result['valid'] == true &&
        id is String &&
        id.isNotEmpty;
    if (accepted) PendingOffer.clear(dismissAutomatic: false);
    setState(() {
      _isValidatingDiscount = false;
      if (!accepted) return;
      _selectedDiscountId = id;
      _merchantOfferCode = code;
      _appliedPromoCode = null;
      _platformDiscountId = null;
      _selectedBenefit = null;
      _promoDiscountAmount = 0;
      _merchantDiscountAmount = (result['discount'] as num).toDouble();
      _discount = _merchantDiscountAmount;
      _discountLines = result['lines'] as List? ?? [];
      _autoItemsEnabled = false;
      _validatedDiscountContext = scope;
    });
    if (scope == _discountContext() && !accepted) {
      _showMessage(
        result['message'] as String? ?? 'تعذر تطبيق كود المطعم',
        isError: true,
      );
    }
  }

  Future<void> _applyPromoCode() async {
    final code = _promoCodeController.text.trim();
    final selectedPlatformId =
        _applyingPending ? PendingOffer.current?.offer['id'] as String? : null;
    if (code.isEmpty && selectedPlatformId == null) {
      _showMessage('أدخل كود الخصم أولاً', isError: true);
      return;
    }

    final appState = Provider.of<AppStateProvider>(context, listen: false);

    setState(() {
      _isValidatingDiscount = true;
    });

    if (_quotesEnabled &&
        !_quotedCheckout.pending &&
        _selectedAddress != null) {
      final branch = _branchId(appState);
      if (branch != null) await _ensureQuoteFresh(branch, _selectedAddress!.id);
      if (!mounted) return;
    }
    if (_quotedCheckout.pending ||
        (_quotesEnabled && !_quoteMatches(appState))) {
      setState(() {
        _isValidatingDiscount = false;
      });
      _showMessage(
        _quotedCheckout.pending
            ? 'تابع محاولة تأكيد الطلب السابقة أولًا'
            : 'تعذر التحقق من الخصم؛ تحقق من الاتصال وأعد المحاولة',
        isError: true,
      );
      return;
    }
    final attempt = ++_discountAttempt;
    final validationContext = _discountContext();
    var replaceDelivery = false;
    final previousDelivery =
        _deliveryBenefitId ??
        _automaticDeliveryId() ??
        (_selectedBenefit?.isDelivery == true ? _selectedBenefit!.id : null);
    var result = await _orderService.validatePromoCode(
      code: code,
      platformDiscountId: selectedPlatformId,
      deliveryBenefitId: (_deliveryBenefitId ?? _automaticDeliveryId()),
      existingPlatformDiscountId: _platformDiscountId,
      existingDiscountId: _selectedDiscountId,
      existingPromoCode: _platformDiscountId == null ? _appliedPromoCode : null,
      storeId: _branchId(appState) ?? '',
      items: appState.cartItems,
      orderTotal: appState.cartTotal,
      deliveryFee: _actualDeliveryFee,
      addressId: _selectedAddress?.id,
    );

    if (!mounted || attempt != _discountAttempt) return;
    if (validationContext != _discountContext()) {
      setState(() {
        _isValidatingDiscount = false;
      });
      return;
    }
    if (!_applyingPending &&
        previousDelivery != null &&
        result['valid'] != true &&
        result['code'] == 'BENEFIT_STACKING_DENIED') {
      final alternative = await _orderService.validatePromoCode(
        code: code,
        platformDiscountId: selectedPlatformId,
        storeId: _branchId(appState) ?? '',
        items: appState.cartItems,
        orderTotal: appState.cartTotal,
        deliveryFee: _actualDeliveryFee,
        addressId: _selectedAddress?.id,
      );
      if (!mounted ||
          attempt != _discountAttempt ||
          validationContext != _discountContext())
        return;
      if (alternative['valid'] == true &&
          alternative['deliveryBenefit'] != true) {
        final accepted = await _confirmDeliveryReplacement(
          title: code,
          attempt: attempt,
          scope: validationContext,
          replacement: {
            'promoCode': code,
            if (selectedPlatformId != null)
              'platformDiscountId': selectedPlatformId,
            'discount': (alternative['discount'] as num?)?.toDouble() ?? 0,
          },
        );
        if (!mounted ||
            attempt != _discountAttempt ||
            validationContext != _discountContext())
          return;
        if (!accepted) {
          setState(() => _isValidatingDiscount = false);
          return;
        }
        result = alternative;
        replaceDelivery = true;
      }
    }
    Map<String, dynamic>? companion;
    if (result['valid'] == true &&
        result['deliveryBenefit'] == true &&
        _platformDiscountId != null) {
      companion = await _orderService.validatePromoCode(
        code: _appliedPromoCode ?? '',
        platformDiscountId: _platformDiscountId,
        deliveryBenefitId: selectedPlatformId,
        storeId: _branchId(appState) ?? '',
        items: appState.cartItems,
        orderTotal: appState.cartTotal,
        deliveryFee: _actualDeliveryFee,
        addressId: _selectedAddress?.id,
      );
    } else if (result['valid'] == true &&
        result['deliveryBenefit'] != true &&
        !replaceDelivery &&
        previousDelivery != null) {
      companion = await _orderService.validatePromoCode(
        code: '',
        platformDiscountId: (_deliveryBenefitId ?? _automaticDeliveryId()),
        existingPlatformDiscountId: selectedPlatformId,
        storeId: _branchId(appState) ?? '',
        items: appState.cartItems,
        orderTotal: appState.cartTotal,
        deliveryFee: _actualDeliveryFee,
        addressId: _selectedAddress?.id,
      );
    }
    if (!mounted || attempt != _discountAttempt) return;
    if (validationContext != _discountContext()) {
      setState(() => _isValidatingDiscount = false);
      return;
    }
    if (companion != null && companion['valid'] != true) result = companion;
    setState(() {
      _isValidatingDiscount = false;
      if (result['valid'] == true) {
        _validatedDiscountContext = validationContext;
        _selectedBenefit = null;
        if (replaceDelivery) {
          _deliveryBenefitId = null;
          _deliveryBenefitSaving = 0;
        } else if (result['deliveryBenefit'] != true) {
          _deliveryBenefitId = previousDelivery;
        }
        if (result['deliveryBenefit'] == true) {
          _deliveryBenefitId = selectedPlatformId;
          _deliveryBenefitSaving =
              (result['deliveryBenefitSavingAmount'] as num?)?.toDouble() ?? 0;
          if (companion != null) {
            _discountLines = companion['lines'] as List? ?? [];
            _promoDiscountAmount =
                (companion['discount'] as num?)?.toDouble() ?? 0;
            _discount = _promoDiscountAmount;
          }
        } else {
          _discountLines = result['lines'] as List? ?? [];
          _appliedPromoCode = code.isEmpty ? null : code;
          _platformDiscountId = selectedPlatformId;
          _promoDiscountAmount = (result['discount'] as num?)?.toDouble() ?? 0;
          _discount = _promoDiscountAmount;
          _selectedDiscountId = null;
          _merchantOfferCode = null;
          _merchantDiscountAmount = 0;
          if (companion != null)
            _deliveryBenefitSaving =
                (companion['deliveryBenefitSavingAmount'] as num?)
                    ?.toDouble() ??
                0;
        }
      } else if (_appliedPromoCode != null) {
        _promoCodeController.text = _appliedPromoCode!;
      }
    });

    if (result['valid'] == true) {
      if (!_applyingPending)
        PendingOffer.selectCode(
          code,
          null,
          deliveryBenefitId: _deliveryBenefitId,
        );
      _showMessage(
        result['deliveryBenefit'] == true
            ? 'تم اختيار ميزة التوصيل؛ ستُراجع الرسوم قبل التأكيد'
            : 'تم تطبيق كود الخصم بنجاح',
      );
    } else {
      await showDiscountNoticeSheet(
        context,
        message: result['message'] ?? 'كود الخصم غير صالح',
      );
    }
  }

  Future<bool> _confirmDeliveryReplacement({
    required String title,
    required int attempt,
    required String scope,
    required Map<String, dynamic> replacement,
  }) async {
    final oldRequest = _pointInvoiceRequest();
    if (oldRequest == null) return false;
    final nextRequest =
        Map<String, dynamic>.from(oldRequest)
          ..remove('deliveryBenefitId')
          ..remove('platformDiscountId')
          ..remove('promoCode')
          ..remove('merchantOfferCode')
          ..remove('offerSlideId')
          ..remove('discountId')
          ..addAll(replacement);
    await Future.wait([
      _pointInvoices.ensure(oldRequest),
      _pointInvoices.ensure(nextRequest),
    ]);
    if (!mounted || attempt != _discountAttempt || scope != _discountContext())
      return false;
    final oldTotal =
        _pointInvoices.peek(oldRequest)?['customerTotal']?['minorAmount'];
    final newTotal =
        _pointInvoices.peek(nextRequest)?['customerTotal']?['minorAmount'];
    if (oldTotal is! int || newTotal is! int) {
      _showMessage(
        'تعذر مقارنة العرضين. احتفظنا بخصمك الحالي؛ أعد المحاولة.',
        isError: true,
      );
      return false;
    }
    return confirmOfferReplacement(
      context,
      title: title,
      currentTotalMinor: oldTotal,
      replacementTotalMinor: newTotal,
    );
  }

  bool _recoveringDelivery = false;
  Future<void> _restoreAutomaticDelivery() async {
    if (!mounted ||
        _recoveringDelivery ||
        _quotedCheckout.pending ||
        PendingOffer.current != null)
      return;
    final state = context.read<AppStateProvider>();
    final branch = _branchId(state);
    if (branch == null) return;
    final items = List<Map<String, dynamic>>.from(state.cartItems);
    final signature = jsonEncode(items);
    setState(() => _recoveringDelivery = true);
    try {
      await BasketPreparation.instance.prepare(
        branch,
        items,
        current:
            () =>
                mounted &&
                branch == _branchId(state) &&
                signature == jsonEncode(state.cartItems),
      );
      if (mounted &&
          branch == _branchId(state) &&
          signature == jsonEncode(state.cartItems))
        await _autoApplyOffer();
    } finally {
      if (mounted) setState(() => _recoveringDelivery = false);
    }
  }

  void _clearPromoCode() {
    final removingAutomatic =
        PendingOffer.current?.automaticDelivery == true &&
        _appliedPromoCode == null &&
        _platformDiscountId == null &&
        _selectedDiscountId == null;
    PendingOffer.clear(dismissAutomatic: removingAutomatic);
    _pendingAttemptContext = null;
    _discountAttempt++;
    setState(() {
      _isValidatingDiscount = false;
      _appliedPromoCode = null;
      _platformDiscountId = null;
      _deliveryBenefitId = null;
      _deliveryBenefitSaving = 0;
      _promoCodeController.clear();
      _promoDiscountAmount = 0.0;
      _selectedBenefit = null;
      _validatedDiscountContext = null;
      _discount = _merchantDiscountAmount;
    });
    if (!removingAutomatic) unawaited(_restoreAutomaticDelivery());
  }

  Future<void> _selectDiscount(
    StoreDiscount? discount, {
    Map<String, dynamic>? preview,
    String? previewContext,
  }) async {
    final replacingDelivery =
        _deliveryBenefitId != null ||
        _automaticDeliveryId() != null ||
        _selectedBenefit?.isDelivery == true;
    if (!_applyingPending) {
      _autoItemsEnabled = false;
      _autoItemId = null;
    }
    if (discount == null) {
      PendingOffer.clear(dismissAutomatic: false);
      _pendingAttemptContext = null;
      _discountAttempt++;
      setState(() {
        _isValidatingDiscount = false;
        _selectedDiscountId = null;
        _merchantOfferCode = null;
        _merchantDiscountAmount = 0.0;
        if (_selectedBenefit == null) _discount = _promoDiscountAmount;
      });
      await _restoreAutomaticDelivery();
      return;
    }

    final appState = Provider.of<AppStateProvider>(context, listen: false);
    final storeId =
        widget.storeId ??
        (appState.cartItems.isNotEmpty
            ? appState.cartItems.first['store_id']
            : null);
    if (storeId == null) return;
    if (appState.cartTotal.isFinite &&
        appState.cartTotal >= 0 &&
        discount.minimumOrderAmount.isFinite &&
        appState.cartTotal < discount.minimumOrderAmount) {
      await showDiscountNoticeSheet(
        context,
        offerTitle: discount.title,
        message: 'السلة أقل من الحد الأدنى لهذا العرض.',
        minimum: discount.minimumOrderAmount,
        subtotal: appState.cartTotal,
      );
      return;
    }

    setState(() {
      _isValidatingDiscount = true;
    });

    if (_quotesEnabled &&
        !_quotedCheckout.pending &&
        _selectedAddress != null) {
      final branch = _branchId(appState);
      if (branch != null) await _ensureQuoteFresh(branch, _selectedAddress!.id);
      if (!mounted) return;
    }
    if (_quotedCheckout.pending ||
        (_quotesEnabled && !_quoteMatches(appState))) {
      setState(() {
        _isValidatingDiscount = false;
      });
      _showMessage(
        _quotedCheckout.pending
            ? 'تابع محاولة تأكيد الطلب السابقة أولًا'
            : 'تعذر التحقق من الخصم؛ تحقق من الاتصال وأعد المحاولة',
        isError: true,
      );
      return;
    }
    final attempt = ++_discountAttempt;
    final validationContext = _discountContext();
    final result =
        preview != null && previewContext == validationContext
            ? preview
            : await _orderService.validateDiscount(
              storeId: storeId.toString(),
              discountId: discount.discountId,
              orderTotal: appState.cartTotal,
              deliveryFee: _actualDeliveryFee,
              addressId: _selectedAddress?.id,
              items: appState.cartItems,
            );

    if (!mounted || attempt != _discountAttempt) return;
    if (validationContext != _discountContext()) {
      setState(() {
        _isValidatingDiscount = false;
      });
      return;
    }
    if (result['valid'] == true && replacingDelivery && !_applyingPending) {
      final accepted = await _confirmDeliveryReplacement(
        title: discount.title,
        attempt: attempt,
        scope: validationContext,
        replacement: {
          'discountId': discount.discountId,
          'discount': (result['discount'] as num?)?.toDouble() ?? 0,
        },
      );
      if (!mounted ||
          attempt != _discountAttempt ||
          validationContext != _discountContext())
        return;
      if (!accepted) {
        setState(() => _isValidatingDiscount = false);
        return;
      }
    }
    setState(() {
      _isValidatingDiscount = false;
      if (result['valid'] == true) {
        _validatedDiscountContext = validationContext;
        _discountLines = result['lines'] as List? ?? [];
        _selectedBenefit = null;
        PendingOffer.select(
          PendingOffer(
            '',
            storeId.toString(),
            {
              'source': 'merchant',
              'id': discount.discountId,
              'title': discount.title,
              'description': discount.description,
              'type': discount.type,
              'value': discount.value,
            },
            discount.validTo ?? DateTime.now().add(const Duration(minutes: 5)),
          ),
        );
        _pendingAttemptContext = validationContext;
        _selectedDiscountId = discount.discountId;
        _merchantOfferCode = null;
        _merchantDiscountAmount =
            (result['discount'] as num?)?.toDouble() ?? 0.0;
        _discount = _merchantDiscountAmount;
        // Only one discount per order: clear any applied promo code
        _appliedPromoCode = null;
        _platformDiscountId = null;
        _deliveryBenefitId = null;
        _deliveryBenefitSaving = 0;
        _promoDiscountAmount = 0.0;
        _promoCodeController.clear();
      }
      // A failed switch leaves the previous validated selection intact.
    });

    if (result['valid'] == true) {
      _showMessage(
        replacingDelivery
            ? 'تم تطبيق عرض المطعم بدل ميزة التوصيل. راجع الإجمالي المحدّث.'
            : 'تم تطبيق الخصم بنجاح',
      );
    } else {
      await showDiscountNoticeSheet(
        context,
        offerTitle: discount.title,
        message:
            result['message'] ?? 'تعذر التحقق من شروط العرض. أعد المحاولة.',
      );
    }
  }

  @override
  void didUpdateWidget(covariant CheckoutScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.storeId != widget.storeId) {
      _discountAttempt++;
      _autoItemContext = _autoItemId = null;
      _autoItemsEnabled = true;
      _selectedBenefit = null;
      _selectedDiscountId = null;
      _merchantOfferCode = null;
      _platformDiscountId = null;
      _deliveryBenefitId = null;
      _deliveryBenefitSaving = 0;
      _discountLines = [];
      _appliedPromoCode = null;
      _discount = 0;
      _merchantDiscountAmount = 0;
      _promoDiscountAmount = 0;
      _validatedDiscountContext = null;
      _isValidatingDiscount = false;
      _loadStoreDiscounts();
    }
  }

  @override
  void dispose() {
    _invoiceRefreshTimer?.cancel();
    _invoices.removeListener(_invoiceStoreChanged);
    _pointInvoices.removeListener(_invoiceStoreChanged);
    _pointInvoiceDebounce?.cancel();
    _invoiceDebounce?.cancel();
    _invoiceGeneration++;
    PendingOffer.revision.removeListener(_pendingCartChanged);
    _cartListener?.removeListener(_pendingCartChanged);
    BrowsingLocationService.instance.removeListener(_browsingSelectionChanged);
    _activeAddressUpdates?.cancel();
    StorefrontPricing.instance.removeListener(_quoteChanged);
    _quotedCheckout.removeListener(_quoteChanged);
    _quotedCheckout.dispose();
    _instructionsController.dispose();
    _restaurantNotesController.dispose();
    _guestNameController.dispose();
    _guestPhoneController.dispose();
    _guestEmailController.dispose();
    _promoCodeController.dispose();
    super.dispose();
  }

  Future<void> _initializeUserData() async {
    try {
      setState(() {
        _isLoading = true;
      });

      // Check if user is logged in
      final sessionService = SessionService.instance;

      if (sessionService.isLoggedIn && sessionService.currentUser != null) {
        // Logged in user - determine login method and load their info
        _isGuestUser = false;
        final currentUser = sessionService.currentUser!;

        // Detect login method based on user data
        final userEmail =
            currentUser['email'] ?? currentUser['userEmail'] ?? '';
        final userPhone =
            currentUser['phone'] ?? currentUser['userPhone'] ?? '';

        if (userEmail.isNotEmpty && userPhone.isNotEmpty) {
          // User has both - need to determine primary login method
          // For now, assume email is primary if it exists
          _isLoggedInWithEmail = true;
          _userExistingEmail = userEmail;
          _guestEmailController.text = userEmail;
        } else if (userEmail.isNotEmpty) {
          // Logged in with email
          _isLoggedInWithEmail = true;
          _userExistingEmail = userEmail;
          _guestEmailController.text = userEmail;
        } else if (userPhone.isNotEmpty) {
          // Logged in with phone
          _isLoggedInWithPhone = true;
          _userExistingPhone = userPhone;
          _guestPhoneController.text = userPhone;
        }

        // Set user name if available
        final userName = currentUser['name'] ?? currentUser['userName'] ?? '';
        if (userName.isNotEmpty) {
          _guestNameController.text = userName;
          _guestName = userName;
        }

        // Load user address asynchronously without blocking UI
        _loadUserAddress();
      } else {
        // Guest user - need to collect information manually
        _isGuestUser = true;
      }
    } catch (e) {
      debugPrint('خطأ في تهيئة بيانات المستخدم: $e');
      _isGuestUser = true;
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  void _browsingSelectionChanged() {
    if (!mounted || _quotedCheckout.pending) return;
    _quotedCheckout.invalidate();
    setState(() {
      _selectedAddress = null;
      _editingDeliveryDetails = true;
    });
    unawaited(_loadUserAddress());
  }

  Future<void> _loadUserAddress() async {
    if (!_checkoutIdentityReady) return;
    final browsing = BrowsingLocationService.instance.selection;
    if (browsing != null) {
      var address = BrowsingLocationService.instance.confirmedAddress;
      if (address == null &&
          browsing.source == 'saved' &&
          browsing.savedAddressId != null) {
        final service = context.read<EnhancedAddressService>();
        await service.fetchAddresses();
        for (final item in service.detailedAddresses) {
          if (item.id == browsing.savedAddressId &&
              item.regionId == browsing.regionId) {
            address = item;
            break;
          }
        }
      }
      if (!mounted || browsing != BrowsingLocationService.instance.selection)
        return;
      setState(() {
        _selectedAddress = address;
        _editingDeliveryDetails =
            address == null ||
            !IraqiDeliveryDetails.meaningful(address.neighborhood) ||
            !IraqiDeliveryDetails.meaningful(address.landmark);
      });
      if (!_editingDeliveryDetails) {
        await Future.wait([_loadQuote(), _loadStoreDiscounts()]);
      }
      return;
    }
    try {
      final addressService = Provider.of<EnhancedAddressService>(
        context,
        listen: false,
      );

      // تحميل العناوين بشكل غير متزامن لعدم حجب واجهة المستخدم
      await addressService.fetchAddresses();

      if (mounted && addressService.detailedAddresses.isNotEmpty) {
        setState(() {
          final activeId =
              DeliveryAddressManager.instance.activeAddress?.addressId;
          final matches = addressService.detailedAddresses.where(
            (a) => a.id == activeId,
          );
          _selectedAddress =
              matches.isNotEmpty
                  ? matches.first
                  : addressService.defaultAddress ??
                      addressService.detailedAddresses.first;
        });
        await Future.wait([_loadQuote(), _loadStoreDiscounts()]);
      }
    } catch (e) {
      debugPrint('خطأ في تحميل العنوان: $e');
      // If no saved addresses, the user will need to add one
      // لا نحتاج لعرض خطأ للمستخدم هنا، فقط سيضطر لإضافة عنوان جديد
    }
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: Theme.of(context).colorScheme.copyWith(
          primary: AppColors.secondaryDark,
          onPrimary: Colors.white,
          secondary: AppColors.secondaryDark,
          onSecondary: Colors.white,
          surface: Colors.white,
          onSurface: const Color(0xFF172B4D),
        ),
        textTheme: Theme.of(context).textTheme
            .apply(
              bodyColor: const Color(0xFF172B4D),
              displayColor: const Color(0xFF172B4D),
            )
            .copyWith(
              bodyMedium: const TextStyle(
                fontSize: 14,
                height: 1.45,
                color: Color(0xFF172B4D),
              ),
              bodySmall: const TextStyle(
                fontSize: 12,
                height: 1.4,
                color: Color(0xFF53627B),
              ),
            ),
        elevatedButtonTheme: ElevatedButtonThemeData(
          style: ElevatedButton.styleFrom(
            foregroundColor: Colors.white,
            backgroundColor: AppColors.secondaryDark,
            minimumSize: const Size(44, 44),
            elevation: 0,
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            foregroundColor: Colors.white,
            backgroundColor: AppColors.secondaryDark,
            minimumSize: const Size(44, 44),
            textStyle: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.secondaryDark,
            minimumSize: const Size(44, 44),
            side: const BorderSide(color: Color(0xFFDCE3EE)),
            textStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w500,
            ),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        ),
        chipTheme: Theme.of(context).chipTheme.copyWith(
          backgroundColor: const Color(0xFFF6F8FC),
          selectedColor: const Color(0xFFE8EEF8),
          labelStyle: const TextStyle(
            fontSize: 13,
            color: AppColors.secondaryDark,
          ),
          side: const BorderSide(color: Color(0xFFDCE3EE)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFFF8F9FC),
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 16,
          ),
          labelStyle: const TextStyle(color: Color(0xFF53627B), fontSize: 13),
          hintStyle: const TextStyle(color: Color(0xFF69758A), fontSize: 14),
          floatingLabelStyle: const TextStyle(color: AppColors.secondaryDark),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppColors.secondaryDark),
          ),
        ),
        textButtonTheme: TextButtonThemeData(
          style: TextButton.styleFrom(
            foregroundColor: AppColors.secondaryDark,
            minimumSize: const Size(44, 44),
            textStyle: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          ),
        ),
        progressIndicatorTheme: const ProgressIndicatorThemeData(
          color: AppColors.secondaryDark,
        ),
      ),
      child: Scaffold(
        backgroundColor: const Color(0xFFF5F7FB),
        appBar: AppBar(
          title: Text(
            (_deliveryStep ?? !_deliveryReady) ? 'بيانات التوصيل' : 'الدفع',
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w600,
              color: const Color(0xFF172B4D),
            ),
          ),
          backgroundColor: Colors.white,
          centerTitle: true,
          elevation: 0,
          leading: IconButton(
            icon: const Icon(
              Icons.arrow_back_ios,
              color: const Color(0xFF172B4D),
            ),
            onPressed: () {
              if (_deliveryStep == true && _deliveryReady) {
                setState(() => _deliveryStep = false);
              } else {
                Navigator.pop(context);
              }
            },
          ),
        ),
        body: CheckoutLoadingBody(
          busy: _isLoading || _preparingReview,
          progress: _buildLoadingWidget(),
          child: Consumer<AppStateProvider>(
            builder: (context, appState, child) {
              if (_identityTransition)
                return const Center(
                  child: CircularProgressIndicator(
                    color: AppColors.secondaryDark,
                  ),
                );
              if (!_hasCheckoutAccount)
                return CheckoutSignInPanel(
                  storeName:
                      widget.storeName ?? appState.cartStoreName ?? 'طلبك',
                  itemCount: appState.cartItems.fold(
                    0,
                    (sum, item) => sum + (item['quantity'] as num).toInt(),
                  ),
                  areaName:
                      BrowsingLocationService.instance.selection?.regionName,
                  onSignIn: _verifyCheckoutIdentity,
                );
              if (_checkoutOwnerId != SessionService.instance.currentUserId)
                return Center(
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'تغير الحساب — الرجوع إلى السلة',
                      style: TextStyle(color: AppColors.secondaryDark),
                    ),
                  ),
                );
              if (appState.cartItems.isEmpty) {
                return const Center(child: Text('السلة فارغة'));
              }

              final detailsStep =
                  !_quotedCheckout.pending &&
                  (_deliveryStep == true || !_deliveryReady);
              return Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      key: ValueKey(
                        detailsStep ? 'delivery-step' : 'payment-step',
                      ),
                      padding: const EdgeInsets.all(16),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children:
                              detailsStep
                                  ? [
                                    _buildRecipientEditor(),
                                    const SizedBox(height: 12),
                                    _buildAddressSection(),
                                  ]
                                  : [
                                    CheckoutDeliverySummary(
                                      compact: true,
                                      name: _guestNameController.text.trim(),
                                      phone: _guestPhoneController.text.trim(),
                                      address: [
                                            BrowsingLocationService
                                                    .instance
                                                    .selection
                                                    ?.regionName ??
                                                _selectedAddress
                                                    ?.regionNameAr ??
                                                '',
                                            _selectedAddress?.neighborhood ??
                                                '',
                                            if (IraqiDeliveryDetails.meaningful(
                                              _selectedAddress?.landmark,
                                            ))
                                              'قرب ${_selectedAddress!.landmark}',
                                          ]
                                          .where((v) => v.trim().isNotEmpty)
                                          .join('، '),
                                      onEdit: _openDeliveryStep,
                                    ),
                                    const SizedBox(height: 10),
                                    if (ApiConfig.scheduledDeliveryEnabled)
                                      _scheduledDeliveryTile(),
                                    _checkoutDisclosure(
                                      id: 'offers-unified',
                                      title: 'العروض والكوبون',
                                      subtitle:
                                          _effectiveDiscount > 0 ||
                                                  _effectiveDeliveryBenefitSaving >
                                                      0
                                              ? 'عرض مطبّق · التفاصيل والتغيير'
                                              : 'عرض متاح أو كود خصم؟',
                                      icon: Icons.local_offer_outlined,
                                      compact: true,
                                      child: Column(
                                        children: [
                                          _buildDiscountsSection(),
                                          if (!_isGuestUser &&
                                              ApiConfig
                                                  .commercialPricingEnabled &&
                                              _quotesEnabled)
                                            _buildPlatformBenefitSection(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 10),
                                    _buildPaymentSection(),
                                    const SizedBox(height: 12),
                                    _buildInstructionsSection(
                                      title: 'ملاحظة للمطعم',
                                      hint: 'مثال: يرجى وضع الصلصة جانباً',
                                      controller: _restaurantNotesController,
                                    ),
                                    const SizedBox(height: 12),
                                    _buildInstructionsSection(
                                      title: 'ملاحظة للسائق',
                                      hint:
                                          'مثال: يرجى الاتصال عند الوصول إلى الباب',
                                      controller: _instructionsController,
                                    ),
                                    if (ApiConfig.commercialPricingEnabled) ...[
                                      const SizedBox(height: 12),
                                      DriverTipSelector(
                                        amountIqd: _driverTipIqd,
                                        enabled:
                                            !_isLoading &&
                                            !_preparingReview &&
                                            !_quotedCheckout.pending,
                                        onChanged:
                                            (amount) => setState(
                                              () => _driverTipIqd = amount,
                                            ),
                                      ),
                                    ],
                                    const SizedBox(height: 12),
                                    _buildPriceSummary(appState),
                                  ],
                        ),
                      ),
                    ),
                  ),
                  if (detailsStep)
                    _buildDeliveryContinueButton()
                  else
                    _buildConfirmButton(appState),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildRecipientEditor() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE7EBF2)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'المستلم',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            color: AppColors.secondaryDark,
          ),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _guestNameController,
          decoration: deliveryFieldDecoration(
            'اسم المستلم',
            icon: const Icon(Icons.person_outline),
          ).copyWith(labelText: 'اسم المستلم'),
          textInputAction: TextInputAction.next,
          onChanged:
              (v) => setState(() {
                _deliveryStep = true;
                _guestName = v;
              }),
        ),
        const SizedBox(height: 12),
        IraqiMobileField(
          controller: _guestPhoneController,
          readOnly: _isLoggedInWithPhone,
          decoration: deliveryFieldDecoration('رقم الهاتف').copyWith(
            labelText: 'رقم الهاتف',
            suffixIcon:
                _isLoggedInWithPhone
                    ? const Icon(
                      Icons.verified_outlined,
                      color: Color(0xFF22744B),
                    )
                    : null,
          ),
          onChanged:
              (v) => setState(() {
                _deliveryStep = true;
                _guestPhone = v;
              }),
        ),
      ],
    ),
  );

  Widget _buildDeliveryContinueButton() => Container(
    padding: const EdgeInsets.all(16),
    color: Colors.white,
    child: SafeArea(
      top: false,
      child: SizedBox(
        width: double.infinity,
        child: ElevatedButton(
          onPressed:
              !_savingDeliveryStep && !_isLoading ? _continueToPayment : null,
          style: ElevatedButton.styleFrom(
            backgroundColor: AppColors.primary,
            foregroundColor: AppColors.secondaryDark,
            elevation: 0,
            minimumSize: const Size.fromHeight(50),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          child: Text(
            _savingDeliveryStep ? 'جارٍ تجهيز الدفع…' : 'متابعة إلى الدفع',
          ),
        ),
      ),
    ),
  );

  Widget _checkoutDisclosure({
    required String id,
    required String title,
    required String subtitle,
    required IconData icon,
    required Widget child,
    bool initiallyExpanded = false,
    bool compact = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE7EBF2)),
      ),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        key: PageStorageKey('checkout-$id'),
        maintainState: true,
        initiallyExpanded: initiallyExpanded,
        tilePadding: EdgeInsets.symmetric(
          horizontal: 14,
          vertical: compact ? 0 : 4,
        ),
        childrenPadding: const EdgeInsets.only(bottom: 4),
        shape: const Border(),
        collapsedShape: const Border(),
        iconColor: AppColors.secondaryDark,
        collapsedIconColor: AppColors.secondaryDark,
        leading:
            compact
                ? Icon(icon, size: 21, color: AppColors.secondaryDark)
                : Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: const Color(0xFFEDF2FA),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, size: 20, color: AppColors.secondaryDark),
                ),
        title: Text(
          title,
          style: const TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: Color(0xFF172B4D),
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            subtitle,
            style: const TextStyle(fontSize: 12, color: Color(0xFF53627B)),
          ),
        ),
        children: [child],
      ),
    );
  }

  Widget _buildLoadingWidget() {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(color: AppColors.primary),
          SizedBox(height: 16),
          Text(
            'جاري التحميل...',
            style: TextStyle(fontSize: 16, color: Colors.grey),
          ),
        ],
      ),
    );
  }

  Future<void> _acceptDeliveryAddress(DetailedAddress address) async {
    if (!IraqiDeliveryDetails.meaningful(address.neighborhood) ||
        !IraqiDeliveryDetails.meaningful(address.landmark)) {
      setState(() {
        _selectedAddress = address;
        _editingDeliveryDetails = true;
      });
      return;
    }
    final browsing = BrowsingLocationService.instance.selection;
    if (browsing != null && address.regionId != browsing.regionId) return;
    BrowsingLocationService.instance.confirmAddress(address);
    setState(() {
      _selectedAddress = address;
      _deliveryStep ??= true;
      _editingDeliveryDetails = false;
      _confirmedPricingPoint = {
        'latitude': address.latitude,
        'longitude': address.longitude,
      };
    });
    // Binding quotes remain address-specific. Point pricing is independent of
    // delivery instructions and stays cached when only the address text changes.
    if (_quotedCheckout.quote?.addressId != address.id) {
      _quotedCheckout.invalidate();
    }
    unawaited(_loadQuote());
    // Offer loading/validation must not hold the delivery form's continuation.
    // _loadStoreDiscounts performs auto-application after the list is ready.
    unawaited(_loadStoreDiscounts());
  }

  Widget _buildAddressSection() {
    final browsing = BrowsingLocationService.instance.selection;
    if (browsing != null) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.location_on_outlined,
                  color: AppColors.secondaryDark,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'عنوان التوصيل',
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
                  ),
                ),
                if (!_editingDeliveryDetails && _selectedAddress != null)
                  TextButton(
                    onPressed: _selectAddress,
                    child: const Text('تغيير'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_editingDeliveryDetails || _selectedAddress == null)
              CheckoutAddressEditor(
                key: ValueKey(
                  'delivery-details-${browsing.toJson()}-${_selectedAddress?.id}',
                ),
                selection: browsing,
                controller: _addressEditorController,
                onChooseSaved: _selectAddress,
                showSubmitButton: false,
                initialAddress: _selectedAddress,
                onPointConfirmed: (p) {
                  if (_confirmedPricingPoint?['latitude'] != p.latitude ||
                      _confirmedPricingPoint?['longitude'] != p.longitude)
                    setState(() {
                      _confirmedPricingPoint = {
                        'latitude': p.latitude,
                        'longitude': p.longitude,
                      };
                      _pricingSelectionKey = jsonEncode(browsing.toJson());
                    });
                },
                onConfirmed: _acceptDeliveryAddress,
              )
            else ...[
              Text(
                browsing.regionName,
                style: const TextStyle(
                  color: AppColors.secondaryDark,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(_selectedAddress!.neighborhood),
              Text('قرب ${_selectedAddress!.landmark}'),
              TextButton(
                onPressed: () {
                  setState(() => _editingDeliveryDetails = true);
                  _quotedCheckout.invalidate();
                },
                child: const Text('تعديل تفاصيل التوصيل'),
              ),
            ],
          ],
        ),
      );
    }
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE7EBF2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDF2FA),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.location_on,
                  color: AppColors.secondary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              const Text(
                'عنوان التوصيل',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFF172B4D),
                ),
              ),
              const Spacer(),
              if (_selectedAddress != null)
                TextButton(
                  onPressed: _selectAddress,
                  child: const Text(
                    'تغيير',
                    style: TextStyle(
                      color: AppColors.secondary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),

          // Show selected address if available
          if (_selectedAddress != null)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.grey[50],
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.grey.withValues(alpha: 0.2)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        _selectedAddress!.name,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                          color: const Color(0xFF172B4D),
                        ),
                      ),
                      if (_selectedAddress!.isDefault) ...[
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.green.withValues(alpha: 0.1),
                            border: Border.all(
                              color: Colors.green.withValues(alpha: 0.3),
                            ),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Text(
                            'افتراضي',
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: Colors.green,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    // عرض العنوان الكامل للضيوف أو الأجزاء المنفصلة للمستخدمين المسجلين
                    _selectedAddress!.fullAddress.isNotEmpty &&
                            (_selectedAddress!.province.isEmpty ||
                                _selectedAddress!.district.isEmpty ||
                                _selectedAddress!.neighborhood.isEmpty)
                        ? _selectedAddress!.fullAddress
                        : '${_selectedAddress!.province} - ${_selectedAddress!.district} - ${_selectedAddress!.neighborhood}',
                    style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                  ),
                  if (_selectedAddress!.detailedAddress?.isNotEmpty ==
                      true) ...[
                    const SizedBox(height: 4),
                    Text(
                      _selectedAddress!.detailedAddress ?? '',
                      style: TextStyle(fontSize: 13, color: Colors.grey[600]),
                    ),
                  ],
                  if (_selectedAddress!.landmark.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Icon(Icons.place, size: 14, color: Colors.grey[500]),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            'قرب ${_selectedAddress!.landmark}',
                            style: TextStyle(
                              fontSize: 12,
                              color: Colors.grey[500],
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            )
          else
            // No address selected - show appropriate action
            _buildNoAddressWidget(),
        ],
      ),
    );
  }

  Widget _buildNoAddressWidget() {
    if (_isGuestUser) {
      // Guest user - needs to add address manually
      return GestureDetector(
        onTap: _addNewAddress,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: AppColors.primary.withValues(alpha: 0.3),
              style: BorderStyle.solid,
            ),
          ),
          child: Column(
            children: [
              const Icon(
                Icons.add_location_alt,
                color: AppColors.secondary,
                size: 32,
              ),
              const SizedBox(height: 8),
              const Text(
                'أضف عنوان التوصيل',
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.secondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'يرجى إضافة عنوانك لإتمام الطلب',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
            ],
          ),
        ),
      );
    } else {
      // Logged in user with no saved addresses
      return GestureDetector(
        onTap: _selectAddress,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: AppColors.primary.withValues(alpha: 0.3),
              style: BorderStyle.solid,
            ),
          ),
          child: Column(
            children: [
              const Icon(
                Icons.add_location_alt,
                color: AppColors.secondary,
                size: 32,
              ),
              const SizedBox(height: 8),
              const Text(
                'اختر أو أضف عنوان',
                style: TextStyle(
                  fontSize: 14,
                  color: AppColors.secondary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'اختر من عناوينك المحفوظة أو أضف عنوان جديد',
                style: TextStyle(fontSize: 12, color: Colors.grey[600]),
              ),
            ],
          ),
        ),
      );
    }
  }

  Widget _buildPaymentSection() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFE7EBF2)),
    ),
    child: Row(
      children: [
        const Icon(
          Icons.payments_outlined,
          color: AppColors.secondaryDark,
          size: 22,
        ),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'الدفع نقدًا عند الاستلام',
            style: TextStyle(fontSize: 14),
          ),
        ),
        const Icon(
          Icons.check_circle_outline,
          color: Color(0xFF22744B),
          size: 20,
        ),
      ],
    ),
  );

  Future<void> _choosePlatformBenefit() async {
    if (_isLoading ||
        _preparingReview ||
        _isValidatingDiscount ||
        _quotedCheckout.pending)
      return;
    final state = context.read<AppStateProvider>();
    final branch = _branchId(state);
    final account = SessionService.instance.currentUserId;
    if (branch == null || account == null || _selectedAddress == null) {
      _showMessage('سجّل الدخول واختر عنوان التوصيل أولًا', isError: true);
      return;
    }
    await _syncActiveAddress();
    if (!mounted) return;
    final benefit = await showModalBottomSheet<PlatformBenefit>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder:
          (_) => FractionallySizedBox(
            heightFactor: .85,
            child: CheckoutBenefitsSheet(branchId: branch),
          ),
    );
    if (!mounted ||
        benefit == null ||
        account != SessionService.instance.currentUserId ||
        branch != _branchId(state) ||
        _quotedCheckout.pending)
      return;
    final attempt = ++_discountAttempt;
    setState(() => _isValidatingDiscount = true);
    try {
      await _ensureQuoteFresh(branch, _selectedAddress!.id);
      if (!mounted || attempt != _discountAttempt) return;
      if (!_quoteMatches(state) ||
          account != SessionService.instance.currentUserId) {
        _showMessage(
          'تعذر التحقق من الميزة؛ حدّث العنوان وأعد المحاولة',
          isError: true,
        );
        return;
      }
      final scope = _discountContext();
      final result = await _orderService.validatePromoCode(
        code: '',
        platformDiscountId: benefit.id,
        addressId: _selectedAddress!.id,
        storeId: branch,
        items: state.cartItems,
        orderTotal: state.cartTotal,
        deliveryFee: _actualDeliveryFee,
      );
      if (!mounted ||
          attempt != _discountAttempt ||
          scope != _discountContext())
        return;
      if (result['valid'] != true ||
          result['deliveryBenefit'] != benefit.isDelivery ||
          (!benefit.isDelivery && ((result['discount'] as num?) ?? 0) <= 0)) {
        _showMessage(
          result['message'] as String? ?? 'تعذر تطبيق الميزة على هذه السلة',
          isError: true,
        );
        return;
      }
      if (!benefit.isDelivery &&
          (_deliveryBenefitId != null ||
              _automaticDeliveryId() != null ||
              _selectedBenefit?.isDelivery == true)) {
        final accepted = await _confirmDeliveryReplacement(
          title: benefit.title,
          attempt: attempt,
          scope: scope,
          replacement: {
            'platformDiscountId': benefit.id,
            'discount': (result['discount'] as num?)?.toDouble() ?? 0,
          },
        );
        if (!mounted ||
            attempt != _discountAttempt ||
            scope != _discountContext())
          return;
        if (!accepted) return;
      }
      setState(() {
        PendingOffer.select(
          PendingOffer('', branch, {
            'source': 'platform',
            'id': benefit.id,
            'title': benefit.title,
            'deliverySelection': benefit.isDelivery,
          }, benefit.endAt),
        );
        _pendingAttemptContext = scope;
        _platformDiscountId = null;
        _deliveryBenefitId = null;
        _deliveryBenefitSaving = 0;
        _selectedBenefit = benefit;
        _validatedDiscountContext = scope;
        _discount =
            benefit.isDelivery ? 0 : (result['discount'] as num).toDouble();
        _selectedDiscountId = null;
        _merchantOfferCode = null;
        _appliedPromoCode = null;
        _promoCodeController.clear();
        _merchantDiscountAmount = 0;
        _promoDiscountAmount = 0;
      });
      _showMessage(
        benefit.isDelivery
            ? 'تم اختيار ميزة التوصيل؛ تظهر رسومها النهائية عند مراجعة الإجمالي'
            : 'تم تطبيق ميزة المنصة بنجاح',
      );
    } catch (_) {
      if (mounted && attempt == _discountAttempt)
        _showMessage(
          'تعذر التحقق من الميزة؛ تحقق من الاتصال وأعد المحاولة',
          isError: true,
        );
    } finally {
      if (mounted && attempt == _discountAttempt)
        setState(() => _isValidatingDiscount = false);
    }
  }

  Future<void> _compareMyBenefits() async {
    final request = _invoiceRequest();
    final quote = _quotedCheckout.quote;
    if (request == null || quote == null ||
        !_quotedCheckout.ready || _quotedCheckout.busy ||
        _quotedCheckout.pending || _isValidatingDiscount) {
      return;
    }
    final key = _invoiceKey(), attempt = ++_discountAttempt;
    bool scopeCurrent() =>
        mounted &&
        attempt == _discountAttempt &&
        _invoiceKey() == key &&
        _quotedCheckout.quote?.id == quote.id &&
        !_quotedCheckout.pending;
    final service = PlatformBenefitsService();
    setState(() => _isValidatingDiscount = true);
    try {
      await _syncActiveAddress();
      if (!scopeCurrent()) return;
      final branch = request['storeId'] as String;
      final benefits = await service.load(branchId: branch);
      if (!scopeCurrent()) return;
      final publicOffers = _availableDiscounts
          .where((offer) => offer.businessId == branch && offer.discountId.isNotEmpty)
          .toList()..sort((a, b) => a.discountId.compareTo(b.discountId));
      final alternatives = <({
        StoreDiscount? merchant,
        PlatformBenefit? goods,
        PlatformBenefit? delivery,
      })?>[
        (merchant: null, goods: null, delivery: null),
        for (final offer in publicOffers)
          (merchant: offer, goods: null, delivery: null),
        for (final choice in platformBenefitChoices(benefits, branch))
          (merchant: null, goods: choice.goods, delivery: choice.delivery),
      ];
      final base = Map<String, dynamic>.of(request)
        ..remove('merchantOfferCode')
        ..remove('promoCode')
        ..remove('offerSlideId')
        ..remove('platformDiscountId')
        ..remove('deliveryBenefitId')
        ..['discount'] = 0;
      int? currentTotal;
      final result = await compareCheckoutInvoices(
        current: null,
        candidates: alternatives,
        scopeCurrent: () => scopeCurrent() && DateTime.now().isBefore(quote.expiresAt),
        preview: (choice) async {
          final invoice = await _quotedCheckout.previewInvoice(choice == null
              ? request
              : {
                  ...base,
                  'discountId': choice.merchant?.discountId,
                  if (choice.goods != null) 'platformDiscountId': choice.goods!.id,
                  if (choice.delivery != null) 'deliveryBenefitId': choice.delivery!.id,
                });
          if (choice == null) {
            currentTotal = invoice['customerTotal']['minorAmount'] as int;
          }
          return invoice;
        },
      );
      if (!scopeCurrent()) return;
      if (result == null) {
        _showMessage('انتهت صلاحية المقارنة. أعد التحقق من العروض.', isError: true);
        return;
      }
      final choice = result.choice;
      if (choice == null) {
        _showMessage('اختيارك الحالي هو الأوفر بين الخيارات المتاحة.');
        return;
      }
      final invoice = result.invoice;
      final title = [
        if (choice.merchant != null) choice.merchant!.title,
        if (choice.goods != null) choice.goods!.title,
        if (choice.delivery != null) choice.delivery!.title,
      ].join(' + ');
      final accepted = await confirmOfferReplacement(
        context,
        title: title.isEmpty ? 'التعرفة الحالية للطلب' : title,
        currentTotalMinor: currentTotal!,
        replacementTotalMinor: invoice['customerTotal']['minorAmount'] as int,
        replacesDelivery: false,
      );
      if (!accepted || !scopeCurrent()) return;
      if (!DateTime.now().isBefore(DateTime.parse(invoice['expiresAt'] as String))) {
        _showMessage('انتهت صلاحية المقارنة. أعد التحقق من العروض.', isError: true);
        return;
      }
      final amount = (invoice['discount']['minorAmount'] as int) / 1000;
      PendingOffer.clear();
      setState(() {
        _pendingAttemptContext = null;
        _autoItemsEnabled = false;
        _autoItemId = null;
        _selectedDiscountId = choice.merchant?.discountId;
        _platformDiscountId = choice.goods?.id;
        _deliveryBenefitId = choice.delivery?.id;
        _deliveryBenefitSaving = 0;
        _selectedBenefit = choice.goods ?? choice.delivery;
        _merchantOfferCode = _appliedPromoCode = null;
        _promoCodeController.clear();
        _discount = amount;
        _merchantDiscountAmount = choice.merchant == null ? 0 : amount;
        _promoDiscountAmount = choice.goods == null ? 0 : amount;
        _discountLines = invoice['discountLines'] as List? ?? [];
        _validatedDiscountContext = _discountContext();
      });
    } catch (_) {
      if (scopeCurrent()) {
        _showMessage('تعذرت مقارنة العروض. يمكنك متابعة اختيارك الحالي.', isError: true);
      }
    } finally {
      service.dispose();
      if (mounted && attempt == _discountAttempt) {
        setState(() => _isValidatingDiscount = false);
        _scheduleInvoice();
      }
    }
  }

  Widget _buildPlatformBenefitSection() {
    final locked =
        _isLoading ||
        _preparingReview ||
        _isValidatingDiscount ||
        _recoveringDelivery ||
        _quotedCheckout.pending;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_isValidatingDiscount)
            const LinearProgressIndicator(minHeight: 2),
          if (_selectedBenefit != null) ...[
            const SizedBox(height: 8),
            Text(_selectedBenefit!.title),
            if (_selectedBenefit!.isDelivery || _deliveryBenefitId != null)
              const Text('يُحسب خصم التوصيل في مراجعة الإجمالي النهائي.'),
            if (!_discountCurrent)
              const Text(
                'تغيرت بيانات الطلب؛ أعد اختيار الميزة للتحقق من شروطها.',
                style: TextStyle(color: Colors.red),
              ),
          ],
          if (ApiConfig.commercialPricingEnabled)
            TextButton.icon(
              onPressed: locked || !_quotedCheckout.ready || _quotedCheckout.busy
                  ? null
                  : _compareMyBenefits,
              icon: const Icon(Icons.compare_arrows_rounded),
              label: const Text('قارن العروض والمزايا'),
            ),
          Row(
            children: [
              Expanded(
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.secondaryDark,
                  ),
                  onPressed: locked ? null : _choosePlatformBenefit,
                  icon: const Icon(Icons.local_offer_outlined),
                  label: Text(
                    _selectedBenefit == null ? 'استعرض مزاياك' : 'تغيير الميزة',
                  ),
                ),
              ),
              if (_selectedBenefit != null)
                TextButton(
                  onPressed: locked ? null : _clearPromoCode,
                  child: const Text('إزالة'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildDiscountsSection() {
    if (_discountLoadError != null)
      return Column(
        children: [
          Text(_discountLoadError!),
          TextButton(
            onPressed: _loadStoreDiscounts,
            child: const Text('إعادة تحميل العروض'),
          ),
        ],
      );
    if (_isLoadingDiscounts) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Center(
          child: SizedBox(
            height: 20,
            width: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE7EBF2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDF2FA),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.local_offer,
                  color: AppColors.secondary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'العروض وكود الخصم',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF172B4D),
                  ),
                ),
              ),
              if (_isValidatingDiscount) ...[
                const SizedBox(width: 8),
                const SizedBox(
                  height: 16,
                  width: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              ],
              IconButton(
                tooltip: 'تحديث العروض',
                onPressed: _isValidatingDiscount ? null : _loadStoreDiscounts,
                icon: const Icon(
                  Icons.refresh_rounded,
                  size: 20,
                  color: AppColors.secondaryDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_availableDiscounts.isEmpty)
            const Text(
              'لا توجد عروض مطعم متاحة حاليًا لهذا الطلب. يمكنك إدخال كود خصم إن توفر.',
              style: TextStyle(color: AppColors.textSecondary, height: 1.6),
            ),
          // Both code sources use the same input.
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _promoCodeController,
                  enabled:
                      _appliedPromoCode == null &&
                      _merchantOfferCode == null &&
                      !_isValidatingDiscount,
                  decoration: InputDecoration(
                    hintText: 'أدخل كود الخصم',
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: BorderSide(
                        color: Colors.grey.withValues(alpha: 0.3),
                      ),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(8),
                      borderSide: const BorderSide(
                        color: AppColors.secondaryDark,
                      ),
                    ),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton(
                onPressed:
                    _isValidatingDiscount
                        ? null
                        : _merchantOfferCode != null
                        ? () {
                          _promoCodeController.clear();
                          _selectDiscount(null);
                        }
                        : (_appliedPromoCode != null ||
                                _platformDiscountId != null ||
                                _deliveryBenefitId != null
                            ? _clearPromoCode
                            : _applyPromoCode),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFEDF2FA),
                  foregroundColor: AppColors.secondaryDark,
                  elevation: 0,
                  minimumSize: const Size(68, 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                child: Text(
                  _merchantOfferCode != null ||
                          _appliedPromoCode != null ||
                          _platformDiscountId != null ||
                          _deliveryBenefitId != null
                      ? 'إزالة'
                      : 'تطبيق',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (_merchantOfferCode == null && _appliedPromoCode == null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton(
                onPressed:
                    _isValidatingDiscount ? null : _applyMerchantOfferCode,
                child: const Text('تطبيق كود المطعم'),
              ),
            ),
          if (_availableDiscounts.isNotEmpty)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const CircleAvatar(
                backgroundColor: Color(0xFFEDF2FA),
                child: Icon(
                  Icons.local_offer_outlined,
                  color: AppColors.secondaryDark,
                ),
              ),
              title: Text(
                _selectedDiscountId == null
                    ? 'اختر عرض المطعم'
                    : _availableDiscounts
                            .where((d) => d.discountId == _selectedDiscountId)
                            .map((d) => d.title)
                            .firstOrNull ??
                        'العرض المختار',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.secondaryDark,
                ),
              ),
              subtitle: Text(
                '${formatArabicNumber(_availableDiscounts.length)} عروض متاحة • عرض بضائع واحد، وقد يضاف دعم توصيل متوافق',
              ),
              trailing: const Icon(
                Icons.chevron_left,
                color: AppColors.secondary,
              ),
              onTap:
                  _isValidatingDiscount
                      ? null
                      : () async {
                        final offer = await showModalBottomSheet<StoreDiscount>(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          backgroundColor: Colors.transparent,
                          builder:
                              (_) => MerchantOfferPicker(
                                offers: _availableDiscounts,
                                selectedId: _selectedDiscountId,
                              ),
                        );
                        if (mounted && offer != null)
                          await _selectDiscount(offer);
                      },
            ),
          if (_selectedDiscountId != null) ...[
            TextButton(
              onPressed:
                  _isValidatingDiscount ? null : () => _selectDiscount(null),
              child: const Text(
                'إزالة الخصم',
                style: TextStyle(color: Colors.red, fontSize: 12),
              ),
            ),
          ],
          if (!_discountCurrent)
            const Text('أعد اختيار الخصم بعد تغيير السلة أو سعر التوصيل'),
          if (_effectiveDiscount > 0) ...[
            const SizedBox(height: 4),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.green.withValues(alpha: 0.1),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: Colors.green.withValues(alpha: 0.3)),
              ),
              child: Row(
                children: [
                  const Icon(Icons.check_circle, color: Colors.green, size: 20),
                  const SizedBox(width: 8),
                  Text(
                    'تم تطبيق خصم ${basketMoney(_effectiveDiscount)}',
                    style: const TextStyle(
                      color: Colors.green,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildInstructionsSection({
    required String title,
    required String hint,
    required TextEditingController controller,
  }) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xffe7ebf2)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(
              Icons.notes_rounded,
              size: 22,
              color: AppColors.secondaryDark,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: AppColors.secondaryDark,
                ),
              ),
            ),
            const Text(
              'اختياري',
              style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: controller,
          minLines: 2,
          maxLines: 3,
          maxLength: 500,
          decoration: deliveryFieldDecoration(hint),
        ),
      ],
    ),
  );

  Widget _buildPriceSummary(AppStateProvider appState) {
    _scheduleInvoice();
    _schedulePointInvoice();
    final request = _invoiceRequest();
    final shared = request == null ? null : _invoices.peek(request);
    final localCurrent =
        _invoiceScope == _invoiceKey() &&
        _invoice != null &&
        DateTime.now().isBefore(DateTime.parse(_invoice!['expiresAt']));
    final pointRequest = _pointInvoiceRequest();
    final invoice =
        shared?.proposal ??
        (localCurrent ? _invoice : null) ??
        (pointRequest == null ? null : _pointInvoices.peek(pointRequest));
    _displayedCommercialInvoice =
        invoice == null ? null : Map<String, dynamic>.from(invoice);
    _displayedCommercialScope =
        invoice == null ? null : _discountContext(includeTip: true);
    final invoiceCurrent = invoice != null;
    double? invoiceAmount(String key) =>
        invoice == null ? null : (invoice[key]['minorAmount'] as num) / 1000;

    final subtotal = invoiceAmount('goodsGross') ?? appState.cartTotal;
    final normalDeliveryFee =
        _quotesEnabled
            ? (StorefrontPricing.instance.feeIqd(
                  _branchId(appState) ?? '',
                  appState.cartItems,
                  hasGoodsDiscount: _effectiveDiscount > 0,
                ) ??
                0)
            : 10.0;
    final deliveryFee = (normalDeliveryFee - _effectiveDeliveryBenefitSaving)
        .clamp(0.0, normalDeliveryFee);
    final discount = invoiceAmount('discount') ?? _effectiveDiscount;
    final total =
        invoiceAmount('customerTotal') ??
        (subtotal + deliveryFee + _driverTipIqd - discount);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE7EBF2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFEDF2FA),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Icon(
                  Icons.receipt_long,
                  color: AppColors.secondary,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.storeName ??
                          appState.cartStoreName ??
                          'ملخص الطلب',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: AppColors.secondaryDark,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${formatArabicNumber(appState.cartItems.fold<int>(0, (sum, i) => sum + (i['quantity'] as num).toInt()))} قطع · ملخص الفاتورة',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF69758A),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('المجموع الفرعي'),
              Text(basketMoney(subtotal)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('رسوم التوصيل'),
              if (invoice != null)
                Text(basketMoney(invoiceAmount('deliveryFee')!))
              else if (_effectiveDeliveryBenefitSaving > 0)
                Text(basketMoney(deliveryFee))
              else
                StorefrontValue(
                  branchId: _branchId(appState) ?? '',
                  field: StorefrontField.fee,
                  items: appState.cartItems,
                  hasGoodsDiscount: discount > 0,
                ),
            ],
          ),
          if (_driverTipIqd > 0) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('إكرامية السائق'),
                Text(basketMoney(_driverTipIqd)),
              ],
            ),
          ],
          if (discount > 0) ...[
            for (final line in _discountLines)
              Text(
                '${appState.cartItems.where((i) => i['id'] == line['itemId']).map((i) => i['name']).firstOrNull ?? 'منتج'}: توفير ${basketMoney((line['savingsFils'] as num) / 1000)}',
                style: const TextStyle(color: Colors.green),
              ),
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('الخصم', style: TextStyle(color: Colors.green)),
                Text(
                  '-${basketMoney(discount)}',
                  style: const TextStyle(color: Colors.green),
                ),
              ],
            ),
          ],
          if (ApiConfig.commercialPricingEnabled) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text('رسوم الخدمة'),
                if (invoice != null)
                  Text(basketMoney(invoiceAmount('serviceFee')!))
                else
                  Text(
                    pointRequest != null &&
                            _pointInvoices.error(pointRequest) != null
                        ? 'تعذر التحديث'
                        : 'جارٍ تحديث الفاتورة',
                    style: const TextStyle(color: AppColors.secondary),
                  ),
              ],
            ),
            if (!invoiceCurrent &&
                (pointRequest != null
                    ? _pointInvoices.error(pointRequest) != null
                    : _invoiceError != null))
              TextButton(
                onPressed: () {
                  if (pointRequest != null) {
                    unawaited(_pointInvoices.ensure(pointRequest, retry: true));
                  } else {
                    _invoiceScope = null;
                    unawaited(_refreshInvoice(retry: true));
                  }
                },
                child: Text(
                  _invoiceError?.contains('رمز الخدمة') == true
                      ? '$_invoiceError — إعادة المحاولة'
                      : 'تعذر تحديث الفاتورة — إعادة المحاولة',
                ),
              ),
          ],
          const Divider(),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'المجموع الكلي',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
              ),
              Text(
                ApiConfig.commercialPricingEnabled && !invoiceCurrent
                    ? '—'
                    : basketMoney(total),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  color: AppColors.secondary,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildConfirmButton(AppStateProvider appState) {
    final subtotal = appState.cartTotal;
    final deliveryFee = ((_quotesEnabled
                ? (_quotedCheckout.quote?.fee ?? 0)
                : 10.0) -
            _effectiveDeliveryBenefitSaving)
        .clamp(0.0, double.infinity);
    final discount = _effectiveDiscount;
    final total = subtotal + deliveryFee + _driverTipIqd - discount;
    final shownInvoice = _displayedCommercialInvoice;
    final shownTotal =
        shownInvoice != null &&
                canConfirmDisplayedInvoice(
                  displayed: shownInvoice,
                  proposed: shownInvoice,
                  sameScope:
                      _displayedCommercialScope ==
                      _discountContext(includeTip: true),
                )
            ? basketMoney(
              (shownInvoice['customerTotal']['minorAmount'] as num) / 1000,
            )
            : null;
    final bool pending = _quotesEnabled && _quotedCheckout.pending;
    final bool canConfirm =
        (pending || _deliveryReady) &&
        (BrowsingLocationService.instance.selection == null ||
            _completeDeliveryDetails) &&
        !_isValidatingDiscount &&
        !_recoveringDelivery &&
        (pending || _discountCurrent) &&
        !_isLoading &&
        !_preparingReview &&
        (pending || _selectedAddress != null);

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: Color(0xFFE7EBF2))),
      ),
      child: SafeArea(
        child: SizedBox(
          width: double.infinity,
          child: ElevatedButton(
            onPressed: canConfirm ? () => _confirmOrder(appState) : null,
            style: ElevatedButton.styleFrom(
              backgroundColor:
                  canConfirm ? AppColors.primary : Colors.grey[400],
              foregroundColor: AppColors.secondaryDark,
              disabledBackgroundColor: const Color(0xFFE9EDF3),
              disabledForegroundColor: const Color(0xFF607087),
              padding: const EdgeInsets.symmetric(vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              elevation: 0,
            ),
            child:
                _isLoading
                    ? const SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        color: Colors.white,
                        strokeWidth: 2,
                      ),
                    )
                    : Text(
                      _recoveringDelivery
                          ? 'جارٍ مراجعة خصم التوصيل…'
                          : pending
                          ? 'متابعة تأكيد الطلب السابق'
                          : ApiConfig.commercialPricingEnabled
                          ? (BrowsingLocationService.instance.selection !=
                                      null &&
                                  !_completeDeliveryDetails
                              ? 'أكمل عنوان التوصيل للمتابعة'
                              : shownTotal == null
                              ? 'مراجعة إجمالي الطلب'
                              : 'تأكيد الطلب • $shownTotal')
                          : 'تأكيد الطلب • ${basketMoney(total)}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
          ),
        ),
      ),
    );
  }

  void _selectAddress() async {
    if (_isGuestUser) {
      // For guest users, go directly to add new address
      _addNewAddress();
      return;
    }

    final selectedAddress = await Navigator.push<DetailedAddress>(
      context,
      MaterialPageRoute(
        builder:
            (context) => AddressSelectionScreen(
              currentAddress: _selectedAddress,
              regionId: BrowsingLocationService.instance.selection?.regionId,
              savedOnly: true,
            ),
      ),
    );

    if (selectedAddress != null &&
        BrowsingLocationService.instance.selection != null) {
      await _acceptDeliveryAddress(selectedAddress);
      return;
    }
    if (selectedAddress != null) {
      setState(() {
        _selectedAddress = selectedAddress;
      });
      if (_quotesEnabled) _quotedCheckout.invalidate();
      await _loadQuote();
      await _loadStoreDiscounts();
      await _autoApplyOffer();
    }
  }

  void _addNewAddress() {
    if (BrowsingLocationService.instance.selection != null) {
      setState(() => _editingDeliveryDetails = true);
      return;
    }
    // Navigate to address form screen
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('سيتم فتح نموذج إضافة عنوان جديد'),
        backgroundColor: AppColors.primary,
      ),
    );

    // TODO: Navigate to address form screen
    // For now, create a simple address form dialog
    _showAddAddressDialog();
  }

  void _showAddAddressDialog() {
    final addressController = TextEditingController();
    final landmarkController = TextEditingController();

    showDialog(
      context: context,
      builder:
          (context) => Directionality(
            textDirection: TextDirection.rtl,
            child: AlertDialog(
              title: const Text('أضف عنوان التوصيل'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: addressController,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'العنوان الكامل *',
                        hintText:
                            'اكتب عنوانك كما تريد: مثل شارع فلسطين، الكرخ، بغداد أو أي طريقة تفضلها',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.location_on),
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: landmarkController,
                      decoration: const InputDecoration(
                        labelText: 'أقرب نقطة دليلية (اختياري)',
                        hintText:
                            'مثل: قرب مطعم الصادق، بجانب الصيدلية، أمام المدرسة',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.place),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'ملاحظة: يمكنك كتابة العنوان بأي طريقة تريدها، لا حاجة لتقسيمه إلى أجزاء',
                      style: TextStyle(
                        fontSize: 12,
                        color: Colors.grey,
                        fontStyle: FontStyle.italic,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('إلغاء'),
                ),
                ElevatedButton(
                  onPressed: () {
                    final fullAddress = addressController.text.trim();
                    final landmark = landmarkController.text.trim();

                    if (fullAddress.isEmpty) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('يرجى إدخال العنوان الكامل'),
                          backgroundColor: Colors.red,
                        ),
                      );
                      return;
                    }

                    // إنشاء عنوان مؤقت للضيف بصيغة مبسطة
                    final guestAddress = DetailedAddress(
                      id: 'guest_${DateTime.now().millisecondsSinceEpoch}',
                      userId: 'guest',
                      name: 'عنوان الضيف',
                      province: '', // لا نحتاج تقسيم العنوان
                      district: '',
                      neighborhood: '',
                      landmark: landmark.isNotEmpty ? landmark : '',
                      fullAddress:
                          fullAddress, // نحفظ العنوان كما أدخله المستخدم
                      addressType: AddressType.other,
                      createdAt: DateTime.now(),
                      updatedAt: DateTime.now(),
                    );

                    setState(() {
                      _selectedAddress = guestAddress;
                    });

                    Navigator.of(context).pop();

                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('تم حفظ العنوان بنجاح'),
                        backgroundColor: Colors.green,
                      ),
                    );
                  },
                  child: const Text('حفظ'),
                ),
              ],
            ),
          ),
    );
  }

  Future<void> _selectScheduledDelivery() async {
    final now = DateTime.now().toUtc();
    final first = baghdadClock(now.add(scheduledDeliveryLead));
    final last = baghdadClock(now.add(scheduledDeliveryHorizon));
    final current = _scheduledDeliveryAt;
    final selected =
        current == null || current.isBefore(now.add(scheduledDeliveryLead))
            ? first
            : baghdadClock(current);
    final date = await showDatePicker(
      context: context,
      initialDate: DateTime(selected.year, selected.month, selected.day),
      firstDate: DateTime(first.year, first.month, first.day),
      lastDate: DateTime(last.year, last.month, last.day),
      helpText: 'اختر تاريخ التوصيل المطلوب',
    );
    if (!mounted || date == null) return;
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: selected.hour, minute: selected.minute),
      helpText: 'اختر الوقت بتوقيت بغداد',
      builder:
          (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
            child: child!,
          ),
    );
    if (!mounted || time == null) return;
    final instant = DateTime.utc(
      date.year,
      date.month,
      date.day,
      time.hour,
      time.minute,
    ).subtract(baghdadOffset);
    final latestNow = DateTime.now().toUtc();
    if (instant.isBefore(latestNow.add(scheduledDeliveryLead)) ||
        instant.isAfter(latestNow.add(scheduledDeliveryHorizon))) {
      _showMessage(
        'اختر موعدًا بعد ٤٥ دقيقة على الأقل وخلال ٧ أيام.',
        isError: true,
      );
      return;
    }
    setState(() => _scheduledDeliveryAt = instant);
  }

  Widget _scheduledDeliveryTile() {
    final at = _scheduledDeliveryAt;
    final enabled =
        !_isLoading && !_preparingReview && !_quotedCheckout.pending;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        leading: const Icon(Icons.schedule_outlined),
        title: Text(at == null ? 'التوصيل الآن' : 'موعد التوصيل المطلوب'),
        subtitle: Text(
          at == null
              ? 'يمكنك اختيار موعد لاحق'
              : '${formatScheduledDelivery(at)}\nيُرسل الموعد إلى المطعم مع طلبك.',
        ),
        onTap: enabled ? _selectScheduledDelivery : null,
        trailing:
            at == null
                ? const Icon(Icons.calendar_month_outlined)
                : IconButton(
                  tooltip: 'العودة إلى التوصيل الآن',
                  onPressed:
                      enabled
                          ? () => setState(() => _scheduledDeliveryAt = null)
                          : null,
                  icon: const Icon(Icons.close),
                ),
      ),
    );
  }

  Future<void> _confirmOrder(AppStateProvider appState) async {
    if (!_checkoutIdentityReady) {
      await _verifyCheckoutIdentity();
      return;
    }
    if (_isLoading || _preparingReview || _recoveringDelivery) return;
    FocusScope.of(context).unfocus();
    setState(() => _preparingReview = true);
    try {
      if (_quotesEnabled && _quotedCheckout.pending) {
        await _resumeQuotedOrder();
        return;
      }
      final businessStatusFuture =
          widget.storeId == null
              ? Future<Map<String, dynamic>?>.value(null)
              : BusinessStatusService.getBusinessStatus(widget.storeId!);
      if (_quotesEnabled && _selectedAddress != null) {
        if (!mounted) return;
        final branch = _branchId(appState);
        if (branch != null) {
          setState(() {
            _isLoading = true;
          });
          try {
            await _ensureQuoteFresh(
              branch,
              _selectedAddress!.id,
              prepareInvoice: true,
            );
          } finally {
            if (mounted)
              setState(() {
                _isLoading = false;
              });
          }
        }
        if (!mounted) return;
        if (!_quoteMatches(appState)) {
          _showMessage(
            _quotedCheckout.error ?? 'تعذر مراجعة إجمالي الطلب؛ أعد المحاولة',
            isError: true,
          );
          return;
        }
      }
      if (!_discountCurrent) {
        _showMessage(
          'تغير مبلغ التوصيل؛ أعد التحقق من الخصم ثم راجع الإجمالي',
          isError: true,
        );
        return;
      }
      // التحقق من صحة النموذج أولاً
      if (_formKey.currentState?.validate() != true) {
        _showMessage(
          'يرجى تعبئة جميع الحقول المطلوبة بشكل صحيح',
          isError: true,
        );
        return;
      }

      // فحص حالة المطعم أولاً
      if (widget.storeId != null) {
        final businessStatusData = await businessStatusFuture;

        if (businessStatusData != null) {
          final canAcceptOrders =
              businessStatusData['isOpen'] as bool? ?? false;
          final statusMessage = businessStatusData['message'] as String? ?? '';

          if (!canAcceptOrders) {
            _showMessage(
              statusMessage.isNotEmpty
                  ? statusMessage
                  : 'المطعم غير متاح حالياً لاستقبال الطلبات',
              isError: true,
            );
            return;
          }
        }
      }

      if (BrowsingLocationService.instance.selection != null &&
          !_completeDeliveryDetails) {
        _showMessage(
          'أكمل اسم الحي وأقرب نقطة دالة واعتمد عنوان التوصيل.',
          isError: true,
        );
        return;
      }
      // التحقق من العنوان
      if (_selectedAddress == null) {
        _showMessage('يرجى اختيار عنوان التوصيل', isError: true);
        return;
      }

      // التحقق البسيط من العنوان فقط
      if (_selectedAddress!.fullAddress.trim().isEmpty ||
          _selectedAddress!.fullAddress == 'العنوان غير مكتمل' ||
          _selectedAddress!.fullAddress == 'عنوان غير محدد') {
        _showMessage('يرجى إضافة أو اختيار عنوان صحيح للتوصيل', isError: true);
        return;
      }

      // إذا وصلنا هنا، العنوان صحيح ومكتمل
      await _createOrderWithAddress(appState);
    } finally {
      if (mounted) setState(() => _preparingReview = false);
    }
  }

  Future<void> _createOrderWithAddress(AppStateProvider appState) async {
    if (!_checkoutIdentityReady) return;
    // التحقق من معلومات المستخدم
    if (_isGuestUser) {
      // التحقق من معلومات الضيف
      if (_guestName.trim().isEmpty) {
        _showMessage('يرجى إدخال اسمك الكامل', isError: true);
        return;
      }
      if (_guestPhone.trim().isEmpty) {
        _showMessage('يرجى إدخال رقم هاتفك', isError: true);
        return;
      }
    } else {
      // التحقق من معلومات المستخدم المسجل
      if (_isLoggedInWithEmail && _guestPhone.trim().isEmpty) {
        _showMessage('يرجى إدخال رقم هاتفك (مطلوب)', isError: true);
        return;
      }
      // للمستخدمين المسجلين برقم الهاتف، البريد الإلكتروني اختياري
    }

    setState(() {
      _isLoading = true;
    });

    try {
      // تحضير بيانات المستخدم
      String? userId;
      String? customerName;
      String? customerPhone;
      String? customerEmail;

      if (_isGuestUser) {
        // مستخدم ضيف - استخدام البيانات المدخلة يدوياً
        userId = null; // null للضيوف
        customerName = _guestName.trim();
        customerPhone = _guestPhone.trim();
        customerEmail =
            _guestEmail.trim().isNotEmpty ? _guestEmail.trim() : null;
      } else {
        // مستخدم مسجل - جمع البيانات بناءً على طريقة تسجيل الدخول
        final sessionService = SessionService.instance;
        final currentUser = sessionService.currentUser;

        userId = sessionService.currentUserId;
        customerName =
            _guestName.trim().isNotEmpty
                ? _guestName.trim()
                : (currentUser?['name'] ??
                    currentUser?['full_name'] ??
                    'مستخدم');

        if (_isLoggedInWithEmail) {
          // مسجل بالإيميل - استخدام الإيميل المحفوظ ورقم الهاتف المدخل
          customerEmail = _userExistingEmail;
          customerPhone = _guestPhone.trim();
        } else if (_isLoggedInWithPhone) {
          // مسجل برقم الهاتف - استخدام رقم الهاتف المحفوظ والإيميل المدخل (إن وجد)
          customerPhone = _userExistingPhone;
          customerEmail =
              _guestEmail.trim().isNotEmpty ? _guestEmail.trim() : null;
        } else {
          // حالة افتراضية
          customerPhone =
              _guestPhone.trim().isNotEmpty
                  ? _guestPhone.trim()
                  : (currentUser?['phone'] ?? _selectedAddress!.phoneNumber);
          customerEmail =
              _guestEmail.trim().isNotEmpty
                  ? _guestEmail.trim()
                  : currentUser?['email'];
        }
      }

      // التحقق من البيانات المطلوبة قبل الإرسال
      if (customerName == null || customerName.trim().isEmpty) {
        _showMessage('خطأ: اسم العميل مطلوب', isError: true);
        return;
      }
      if (customerPhone == null || customerPhone.trim().isEmpty) {
        _showMessage('خطأ: رقم هاتف العميل مطلوب', isError: true);
        return;
      }

      // التحقق من صحة البيانات
      final storeId =
          widget.storeId ??
          (appState.cartItems.isNotEmpty
              ? appState.cartItems.first['store_id']
              : null);
      final storeName =
          widget.storeName ??
          (appState.cartItems.isNotEmpty
              ? appState.cartItems.first['store_name']
              : null);

      // الحصول على عنوان المطعم من بيانات السلة
      String storeAddress = 'العنوان غير محدد';
      if (appState.cartItems.isNotEmpty) {
        final firstItem = appState.cartItems.first;
        storeAddress =
            firstItem['store_address'] as String? ?? 'العنوان غير محدد';

        // طباعة عنوان المطعم للتشخيص
        print('🛒 CheckoutScreen - بيانات السلة:');
        print('  عدد الأصناف: ${appState.cartItems.length}');
        print('  عنوان المطعم من السلة: "$storeAddress"');
      }

      if (storeId == null || storeId.isEmpty) {
        _showMessage('خطأ: معرف المطعم غير موجود', isError: true);
        return;
      }

      if (appState.cartItems.isEmpty) {
        _showMessage('خطأ: السلة فارغة', isError: true);
        return;
      }

      print('CheckoutScreen: Creating order with data:');
      print('- Store ID: $storeId');
      print('- Store Name: $storeName');
      print('- Customer Name: $customerName');
      print('- Customer Phone: $customerPhone');
      print('- Customer Email: $customerEmail');
      print('- User ID: $userId');
      print('- Cart Items Count: ${appState.cartItems.length}');

      // الحصول على صورة المطعم من بيانات السلة
      String? storeImage;
      if (appState.cartItems.isNotEmpty) {
        final firstItem = appState.cartItems.first;
        storeImage = firstItem['store_image'] as String?;
        print('🏪 CheckoutScreen - تفاصيل صورة المطعم:');
        print('  - storeImage من السلة: "$storeImage"');
        print('  - storeImage length: ${storeImage?.length ?? 0}');
        print('  - storeImage isEmpty: ${storeImage?.isEmpty ?? true}');
        print('  - firstItem keys: ${firstItem.keys.toList()}');
        if (firstItem.containsKey('store_image')) {
          print(
            '  - store_image value type: ${firstItem['store_image'].runtimeType}',
          );
        }
      }

      final commercialScope = _discountContext(includeTip: true);
      final recommendation = appState.cart.checkoutRecommendation();
      final result = await _orderService.createOrder(
        storeId: storeId,
        storeName: storeName ?? 'المطعم',
        storeAddress: storeAddress, // عنوان المطعم للسائقين
        storeImage: storeImage, // صورة المطعم للسائقين
        cartItems: appState.cartItems,
        deliveryAddress: _selectedAddress!,
        paymentMethod: _selectedPaymentMethod,
        restaurantNotes: _restaurantNotesController.text.trim(),
        deliveryInstructions:
            _deliveryInstructions.isEmpty ? null : _deliveryInstructions,
        deliveryFee: _quotesEnabled ? _quotedCheckout.quote!.fee : 10.0,
        driverTipIqd: _driverTipIqd,
        scheduledDeliveryAt: _scheduledDeliveryAt,
        quoteCheckout: _quotesEnabled ? _quotedCheckout : null,
        initialCommercialPreview:
            _invoiceRequest() == null
                ? null
                : _invoices.peek(_invoiceRequest()!)?.proposal,
        approveCommercial: (proposal) async {
          if (!mounted || commercialScope != _discountContext(includeTip: true))
            return false;
          if (canConfirmDisplayedInvoice(
            displayed: _displayedCommercialInvoice,
            proposed: proposal,
            sameScope: _displayedCommercialScope == commercialScope,
          )) {
            _rememberReviewedInvoice(proposal);
            return true;
          }
          _rememberReviewedInvoice(proposal);
          final scope = commercialScope;
          final accepted = await showModalBottomSheet<bool>(
            context: context,
            isScrollControlled: true,
            useSafeArea: true,
            showDragHandle: true,
            backgroundColor: Colors.white,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
            ),
            builder:
                (_) => CommercialConfirmationSheet(
                  proposal: proposal,
                  storeName: storeName ?? 'المطعم',
                  customerName: customerName ?? '',
                  phone: customerPhone ?? '',
                  address: _selectedAddress!.fullAddress,
                  paymentLabel:
                      _selectedPaymentMethod == PaymentMethod.cash
                          ? 'نقدًا عند الاستلام'
                          : 'طريقة الدفع المختارة',
                  instructions: _deliveryInstructions,
                  items:
                      appState.cartItems
                          .map((item) => Map<String, dynamic>.from(item))
                          .toList(),
                ),
          );
          return mounted &&
              scope == _discountContext(includeTip: true) &&
              accepted == true;
        },
        promoCode: _appliedPromoCode,
        merchantOfferCode: _merchantOfferCode,
        platformDiscountId:
            _selectedBenefit?.isDelivery == false
                ? _selectedBenefit!.id
                : _platformDiscountId,
        deliveryBenefitId:
            _selectedBenefit?.isDelivery == true
                ? _selectedBenefit!.id
                : (_deliveryBenefitId ?? _automaticDeliveryId()),
        discountId: _selectedDiscountId,
        discount: _effectiveDiscount,
        // إضافة معلومات المستخدم الحقيقية
        userId: userId,
        customerName: customerName,
        customerPhone: customerPhone,
        customerEmail: customerEmail,
      );

      print('CheckoutScreen: Order creation result: $result');

      if (result['cancelled'] == true) return;
      if (result['success'] != true &&
          result['code'] != null &&
          !_quotedCheckout.pending) {
        _invoices.clear();
        _invoice = null;
        _invoiceScope = null;
      }
      if (result['success']) {
        _invoices.clear();
        PendingOffer.clear();
        final order = result['order'] as OrderModel;
        if (recommendation != null) {
          unawaited(BusinessService.reportRecommendationPurchase(
            orderId: order.id,
            lineIndex: recommendation.lineIndex,
            reference: recommendation.reference,
          ));
        }

        // إضافة الطلب للقائمة المحلية في OrderService
        _orderService.addOrderToList(order);

        // مسح السلة
        appState.clearCart();

        // الانتقال لشاشة تتبع الطلب
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder:
                (context) => OrderTrackingScreen(
                  orderId: order.id,
                  orderNumber: order.orderNumber,
                ),
          ),
        );
      } else if ([
        'INVALID_SCHEDULED_DELIVERY',
        'SCHEDULED_DELIVERY_UNAVAILABLE',
      ].contains(result['code'])) {
        _showMessage(
          result['code'] == 'INVALID_SCHEDULED_DELIVERY'
              ? 'اختر موعد توصيل صالحًا بعد ٤٥ دقيقة على الأقل وخلال ٧ أيام.'
              : 'جدولة التوصيل غير متاحة الآن. يمكنك العودة إلى التوصيل الآن.',
          isError: true,
        );
      } else if ([
        'COMMERCIAL_CONSENT_REQUIRED',
        'COMMERCIAL_QUOTE_EXPIRED',
        'QUOTE_INVALIDATED',
        'CART_PRICE_CHANGED',
      ].contains(result['code'])) {
        _invoices.clear();
        _invoice = null;
        _invoiceScope = null;
        _showMessage(
          'تغيّرت الفاتورة. راجع المبلغ المحدّث قبل تأكيد الطلب.',
          isError: true,
        );
        _scheduleInvoice();
      } else if (result['code'] != null) {
        if (!_quotedCheckout.pending &&
            isDefinitiveOfferRejection(
              result['code'],
              (result['statusCode'] as int?) ?? 0,
            )) {
          setState(() {
            _discountAttempt++;
            _selectedDiscountId = null;
            _merchantOfferCode = null;
            _platformDiscountId = null;
            _deliveryBenefitId = null;
            _deliveryBenefitSaving = 0;
            _appliedPromoCode = null;
            _promoCodeController.clear();
            _discount = 0;
            _merchantDiscountAmount = 0;
            _promoDiscountAmount = 0;
            _discountLines = [];
            _validatedDiscountContext = null;
            _autoItemsEnabled = false;
            _autoItemId = null;
          });
          PendingOffer.clear();
          unawaited(_loadStoreDiscounts());
          _showMessage(
            'لم يعد العرض صالحاً. أزلنا الخصم؛ اختر عرضاً آخر وراجع الإجمالي قبل التأكيد.',
            isError: true,
          );
        } else {
          _showMessage(result['message'], isError: true);
        }
      } else if (result['statusCode'] == 409 ||
          result['errorType'] == 'ACTIVE_ORDER_CONFLICT') {
        // سياسة الطلب الواحد النشط — عرض قائمة سفلية لطيفة بدل الشريط الأحمر
        _showActiveOrderSheet(
          result['message'] as String? ??
              'لديك طلب نشط بالفعل. يجب انتظار إتمام الطلب الحالي قبل إنشاء طلب جديد.',
          result['activeOrderDetails'] as Map<String, dynamic>?,
        );
      } else {
        _showMessage(result['message'] ?? 'فشل في إنشاء الطلب', isError: true);
      }
    } on TimeoutException catch (_) {
      _showMessage(
        'انتهت مهلة الاتصال - يرجى المحاولة مرة أخرى',
        isError: true,
      );
    } on FormatException catch (_) {
      _showMessage(
        'خطأ في تنسيق البيانات - يرجى المحاولة مرة أخرى',
        isError: true,
      );
    } catch (e) {
      String errorMessage;
      final eStr = e.toString();
      if (eStr.isEmpty ||
          eStr == '{}' ||
          eStr == '{().toString()}' ||
          eStr == 'null') {
        errorMessage = 'خطأ في إنشاء الطلب - يرجى المحاولة مرة أخرى';
      } else {
        errorMessage = 'خطأ في إنشاء الطلب: $eStr';
      }
      _showMessage(errorMessage, isError: true);
    } finally {
      if (mounted)
        setState(() {
          _isLoading = false;
        });
    }
  }

  Future<void> _resumeQuotedOrder() async {
    if (!_checkoutIdentityReady) return;
    setState(() {
      _isLoading = true;
    });
    try {
      final response = await _quotedCheckout.confirm(null);
      if (!mounted) return;
      final data = jsonDecode(response.body);
      if ([200, 201].contains(response.statusCode) &&
          data['success'] == true &&
          data['order'] is Map) {
        final order = OrderModel.fromJson(
          Map<String, dynamic>.from(data['order']),
        );
        _invoices.clear();
        _orderService.addOrderToList(order);
        // A restored attempt may belong to a previous cart. Keep today's cart intact.
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder:
                (_) => OrderTrackingScreen(
                  orderId: order.id,
                  orderNumber: order.orderNumber,
                ),
          ),
        );
      } else {
        _showMessage(
          _quotedCheckout.pending
              ? 'لم تتأكد النتيجة؛ أعد متابعة التأكيد. لن ننشئ محاولة أخرى'
              : 'لم يُنشأ الطلب بهذا العرض؛ حدّث السعر وراجعه ثم أكد مجددًا',
          isError: true,
        );
      }
    } catch (_) {
      if (mounted)
        _showMessage('تعذر تأكيد النتيجة؛ أعد متابعة التأكيد', isError: true);
    } finally {
      if (mounted)
        setState(() {
          _isLoading = false;
        });
    }
  }

  void _showMessage(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? Colors.red : Colors.green,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
  }

  /// قائمة سفلية لطيفة تُعرض عند محاولة إنشاء طلب جديد بينما يوجد طلب نشط
  void _showActiveOrderSheet(
    String message,
    Map<String, dynamic>? activeOrder,
  ) {
    final orderNumber =
        activeOrder?['orderNumber']?.toString() ??
        activeOrder?['orderId']?.toString();
    final storeName = activeOrder?['storeName']?.toString();
    final orderId = activeOrder?['orderId']?.toString();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        return Container(
          decoration: const BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 12,
            bottom: 20 + MediaQuery.of(sheetContext).padding.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // مقبض السحب
              Center(
                child: Container(
                  width: 44,
                  height: 5,
                  margin: const EdgeInsets.only(bottom: 20),
                  decoration: BoxDecoration(
                    color: AppColors.border,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              ),
              // أيقونة تنبيه
              Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: AppColors.warning.withValues(alpha: 0.12),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    Icons.receipt_long_rounded,
                    color: AppColors.warning,
                    size: 32,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              const Text(
                'لديك طلب نشط بالفعل',
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                  color: AppColors.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.5,
                  color: AppColors.textSecondary,
                ),
              ),
              if (orderNumber != null || storeName != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: AppColors.lightGrey,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.shopping_bag_rounded,
                        color: AppColors.secondary,
                        size: 22,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (storeName != null)
                              Text(
                                storeName,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textPrimary,
                                ),
                              ),
                            if (orderNumber != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  'رقم الطلب: $orderNumber',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    color: AppColors.textSecondary,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 20),
              // زر تتبع الطلب الحالي
              if (orderId != null)
                SizedBox(
                  height: 50,
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(sheetContext).pop();
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder:
                              (context) => OrderTrackingScreen(
                                orderId: orderId,
                                orderNumber: orderNumber ?? orderId,
                              ),
                        ),
                      );
                    },
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.primary,
                      foregroundColor: AppColors.textOnPrimary,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'تتبّع طلبي الحالي',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
              if (orderId != null) const SizedBox(height: 10),
              // زر إغلاق
              SizedBox(
                height: 50,
                child: TextButton(
                  onPressed: () => Navigator.of(sheetContext).pop(),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.textSecondary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: const Text(
                    'حسناً',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Keeps the form mounted while asynchronous review preparation blocks edits.
class CheckoutLoadingBody extends StatelessWidget {
  final bool busy;
  final Widget child, progress;
  const CheckoutLoadingBody({
    super.key,
    required this.busy,
    required this.child,
    required this.progress,
  });
  @override
  Widget build(BuildContext context) => AbsorbPointer(
    absorbing: busy,
    child: Stack(
      fit: StackFit.expand,
      children: [
        child,
        if (busy)
          Positioned.fill(
            child: ColoredBox(color: const Color(0xB3FAFAFA), child: progress),
          ),
      ],
    ),
  );
}
