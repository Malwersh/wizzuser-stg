import '../models/recommendation_cart_reference.dart';
import '../config/api_config.dart';
import '../widgets/basket_invoice.dart';
import '../widgets/rotating_search_hint.dart';
import '../models/menu_classification_focus.dart';
import '../widgets/menu_classification_focus_section.dart';
import '../widgets/platform_benefits_sheet.dart';
import '../models/store_offer_slot.dart';
import '../services/platform_benefits_service.dart';
import '../widgets/store_offers_section.dart';
import '../widgets/restaurant_offer_catalog.dart';
import '../widgets/menu_item_price.dart';
import '../services/pending_offer.dart';
import '../models/interface_layout.dart';
import '../services/interface_layout_service.dart';
import '../services/discovery_history.dart';
import '../services/recommendation_event_batch.dart';
import '../services/session_service.dart';
import '../services/browsing_location_service.dart';
import '../widgets/interface_product_section.dart';
import '../widgets/store_recommendations.dart';
import '../services/menu_offer_pricing.dart';
import '../widgets/discovery/customer_components.dart';
import '../utils/readable_colors.dart';
import '../utils/currency_format.dart';
import '../services/storefront_pricing.dart';
import '../widgets/storefront_value.dart';
import 'dart:developer' as developer;
import 'package:flutter/material.dart';
import '../constants/app_colors.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shimmer/shimmer.dart';
import '../models/store.dart';
import '../models/store_discount.dart';
import '../models/dish.dart';
import '../models/product_model.dart';
import '../models/working_hours_model.dart';
import '../models/favorites_model.dart';
import '../models/business_suggestion_data.dart';
import '../services/business_service.dart';
import '../services/working_hours_service.dart';
import '../services/restaurant_availability_service.dart';
import '../services/order_service.dart';
import '../services/subscription_manager.dart';
import '../services/status_polling_service.dart'; // 🔥 جديد
import '../providers/app_state_provider.dart';
import '../providers/versioning_providers.dart';
import '../widgets/animated_cart_bar.dart';
import '../widgets/clear_cart_sheet.dart';
import '../widgets/restaurant_menu_components.dart';
import '../services/delivery_address_manager.dart';
import 'dish_detail_screen.dart';

import 'dart:async';

// 🏗️ فئة جديدة لتحديد حالة توفر الأطباق بناءً على حالة المطعم
class DishAvailability {
  final bool isAvailable;
  final String reasonText;
  final String message;
  final IconData icon;
  final Color statusColor;

  const DishAvailability({
    required this.isAvailable,
    required this.reasonText,
    required this.message,
    required this.icon,
    required this.statusColor,
  });
}

class StoreDetailScreen extends StatefulWidget {
  final Store store;
  final String? initialCategoryName;
  final MenuClassificationFocus? initialClassification;

  const StoreDetailScreen({
    super.key,
    required this.store,
    this.initialCategoryName,
    this.initialClassification,
  });

  @override
  State<StoreDetailScreen> createState() => _StoreDetailScreenState();
}

class _StoreDetailScreenState extends State<StoreDetailScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  TabController? _tabController;
  final ScrollController _scrollCtrl = ScrollController();
  bool _collapsed = false;
  static const _primaryPink = AppColors.primary;

  /// ارتفاع الهيدر الموسع (صورة الغلاف)
  static const double _kExpandedHeight = 218.0;
  List<StoreDiscount> _storeOffers = [], _eligibleMenuOffers = [];
  List<StoreOffer> _benefitOfferCards = [];
  List<StoreOffer> _layoutOfferCards = [];
  int _layoutOfferAttempt = 0;
  String? _offerCardScope;
  Timer? _menuPriceRefresh, _offerExpiry;
  StreamSubscription? _offerAddressSubscription;
  bool _loadingMerchantOffers = true, _merchantOffersFailed = false;
  String? _merchantOfferScope;

  String get _currentMerchantOfferScope =>
      '${InterfaceLayoutService.instance.scope}:${widget.store.id}';

  /// منع تعارض الـ scroll-spy مع التنقل عبر التبويبات
  bool _isTabTapScrolling = false;

  /// أطباق سبق طلبها من هذا المطعم (قسم "طلبت من هنا من قبل")
  final _interfaceSession = InterfaceScreenSession();
  InterfaceLayout? get _interfaceLayout =>
      _interfaceSession.current(InterfaceLayoutService.instance.scope);

  // البيانات من الباك إند
  Map<String, List<ProductModel>> _categoryProducts = {};
  bool _isLoading = true;
  bool _menuRequestInProgress = false;
  Map<String, dynamic>? _recommendations;
  int _recommendationRequest = 0;
  RecommendationEventBatch? _recommendationEventBatch;
  String? _recommendationSession;

  Future<void> _loadRecommendations() async {
    if (!const bool.fromEnvironment('STORE_RECOMMENDATIONS_V9')) return;
    final branchId = widget.store.id;
    final request = ++_recommendationRequest;
    final eventSession =
        const bool.fromEnvironment('STORE_RECOMMENDATION_EVENTS') &&
                !ApiConfig.isProduction
            ? RecommendationEventBatch.newSession()
            : null;
    final data = await BusinessService.getStoreRecommendations(
      branchId,
      eventSession: eventSession,
    );
    if (!mounted ||
        request != _recommendationRequest ||
        widget.store.id != branchId) {
      return;
    }
    _recommendationEventBatch?.close();
    final receipt = data?['eventReceipt'];
    final requestId = data?['requestId'];
    _recommendationEventBatch =
        eventSession != null && receipt is String && requestId is String
            ? RecommendationEventBatch(
              requestId: requestId,
              send:
                  (events) => BusinessService.sendStoreRecommendationEvents(
                    branchId: branchId,
                    session: eventSession,
                    receipt: receipt,
                    events: events,
                  ),
            )
            : null;
    _recommendationSession = eventSession;
    setState(() => _recommendations = data);
  }

  String? _error;
  final Map<String, GlobalKey> _keys = {};
  bool _openedInitialCategory = false;
  bool _menuOffersOnly = false;
  bool _openedClassification = false, _classificationDismissed = false;
  final _classificationKey = GlobalKey();
  bool _dataLoaded = false; // إضافة متغير لتتبع حالة التحميل

  // ساعات العمل
  BusinessWorkingHours? _workingHours;
  String? _freshRating;
  String? _storeInfoAddress;
  final _storeInfoRevision = ValueNotifier(0);
  String? _freshReviewCount;
  Future<void> _refreshRating() async {
    final business = await BusinessService.getBusinessDetails(widget.store.id);
    if (!mounted || business == null) return;
    setState(() {
      _freshRating = business.ratingString;
      _storeInfoAddress =
          business.storeAddressLines.isEmpty
              ? business.fullStoreAddress
              : business.storeAddressLines.join('\n');
      _storeInfoRevision.value++;
      _freshReviewCount = business.reviewCount?.toString() ?? '';
    });
  }

  // دالة مساعدة للتحقق من وجود منتجات في الفئات
  bool _hasNoProducts() {
    if (_categoryProducts.isEmpty) return true;

    // التحقق من أن جميع الفئات فارغة
    for (final products in _categoryProducts.values) {
      if (products.isNotEmpty) {
        return false; // يوجد منتجات في هذه الفئة
      }
    }
    return true; // جميع الفئات فارغة
  }

  bool _loadingWorkingHours = true;

  Timer? _statusRefreshTimer;

  // خدمة توفر المطاعم الجديدة
  final RestaurantAvailabilityService _availabilityService =
      RestaurantAvailabilityService.instance;
  RestaurantAvailabilityStatus? _availabilityStatus;

  // SubscriptionManager للتحديثات من Polling (بدون WebSocket)
  final SubscriptionManager _subscriptionManager = SubscriptionManager.instance;
  late final String _subscriberId;
  StreamSubscription<Map<String, dynamic>>? _businessStatusSubscription;

  // 🔥 خدمة polling ومستمع لتحديثاتها
  final StatusPollingService _statusPolling = StatusPollingService.instance;
  StreamSubscription<Map<String, dynamic>>? _pollingUpdatesSubscription;

  // 🔥 تتبع آخر تحديث لتجنب تضارب التحديثات
  DateTime? _lastUpdateTime;

  String _displayCategoryTitle(String title, {int maxChars = 26}) {
    final trimmed = title.trim();
    if (trimmed.length <= maxChars) return trimmed;
    return '${trimmed.substring(0, maxChars)}...';
  }

  @override
  void initState() {
    super.initState();
    developer.log('🏗️ StoreDetailScreen initState');

    // تهيئة SubscriptionManager
    _subscriberId = _subscriptionManager.generateSubscriberId(
      'store_detail_${widget.store.id}',
    );

    // ✅ تأخير تحديد حالة المفضلة حتى بعد تحميل FavoritesModel
    WidgetsBinding.instance.addPostFrameCallback((_) {
      setState(() {
        // Favorite state is handled via Consumer widgets
      });
      developer.log(
        '✅ تم تحديد حالة المفضلة الأولية: للمطعم: ${widget.store.name}',
      );
    });

    // إضافة مستمعات
    _scrollCtrl.addListener(_updateCollapsedState);
    _scrollCtrl.addListener(_handleScrollTabSync);
    WidgetsBinding.instance.addObserver(this);

    // جلب البيانات من الباك إند
    _loadBusinessData();
    _refreshRating();
    _loadWorkingHours();
    _loadBusinessStatus();
    _startBusinessStatusUpdates();
    _loadPreviousOrderItems();
    _loadInterface(force: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) DiscoveryHistory.instance.viewedStore(widget.store.id);
    });
    SessionService.instance.addListener(_onOfferScopeChanged);
    BrowsingLocationService.instance.addListener(_onOfferScopeChanged);
    _offerAddressSubscription = DeliveryAddressManager.instance.addressStream
        .listen((_) => _onOfferScopeChanged());
    _loadMenuOffers();
    _menuPriceRefresh = Timer.periodic(const Duration(seconds: 45), (_) {
      if (mounted &&
          ModalRoute.of(context)?.isCurrent == true &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
        _loadMenuOffers();
      }
    });

    // 🔥 إعداد اشتراك SubscriptionManager (يستقبل تحديثات polling)
    _setupSubscriptionListener();

    // 🔥 بدء خدمة polling وإضافة هذا المطعم للمراقبة
    _statusPolling.start();
    _statusPolling.updateWatchedIds([widget.store.id]);

    // 🔥 الاستماع لتحديثات polling
    _listenToPollingUpdates();

    // 🆕 بدء menu polling للتحديثات الفورية
    _startMenuPolling();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    developer.log('🔄 StoreDetailScreen didChangeDependencies');
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);

    developer.log('🔄 StoreDetailScreen: تغيير حالة التطبيق: $state');

    if (state == AppLifecycleState.resumed && mounted) {
      // عند العودة للتطبيق - تحديث الحالة من الكاش
      _loadBusinessStatus();
      _refreshRating();
      _loadMenuOffers();
      _loadInterface(force: true, apply: false);
    }
  }

  // 🆕 احتفاظ بـ reference للـ provider قبل dispose
  MenuProviderWithVersioning? _menuProvider;

  @override
  void dispose() {
    _recommendationEventBatch?.close();
    developer.log('🗑️ StoreDetailScreen dispose');
    SessionService.instance.removeListener(_onOfferScopeChanged);
    BrowsingLocationService.instance.removeListener(_onOfferScopeChanged);
    _offerAddressSubscription?.cancel();
    _offerExpiry?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _tabController?.dispose();
    _scrollCtrl.dispose();
    _storeInfoRevision.dispose();
    _statusRefreshTimer?.cancel();
    _menuPriceRefresh?.cancel();
    _businessStatusSubscription?.cancel();

    // 🔥 إلغاء اشتراك polling updates
    _pollingUpdatesSubscription?.cancel();

    // 🆕 إيقاف menu polling باستخدام reference محفوظة
    _menuProvider?.removeListener(_onMenuVersionChanged);
    _menuProvider?.stopPolling();

    // إلغاء الاشتراك من SubscriptionManager
    _subscriptionManager.unsubscribeFromBusinessStatus(
      widget.store.id,
      _subscriberId,
    );

    super.dispose();
  }

  /// 🆕 بدء polling للمنيو والمخزون للتحديثات الفورية
  void _startMenuPolling() {
    // حفظ reference للـ provider قبل استخدامه
    _menuProvider = Provider.of<MenuProviderWithVersioning>(
      context,
      listen: false,
    );

    developer.log('🆕 بدء menu polling للمطعم: ${widget.store.id}');

    // بدء polling مع interval 30 ثانية
    _menuProvider!.startPolling(widget.store.id);

    _menuProvider!.addListener(_onMenuVersionChanged);
  }

  void _onMenuVersionChanged() {
    if (mounted && _dataLoaded && _menuProvider?.isLoading == false) {
      _loadBusinessData(force: true, showLoading: false);
    }
  }

  Future<void> _loadBusinessData({
    bool force = false,
    bool showLoading = true,
  }) async {
    if (!mounted || _menuRequestInProgress) return;

    // منع التحميل المتكرر إذا كانت البيانات موجودة بالفعل (إلا عند السحب للتحديث)
    if (!force &&
        _dataLoaded &&
        _categoryProducts.isNotEmpty &&
        _error == null) {
      developer.log('📋 البيانات موجودة مسبقاً - تجاهل إعادة التحميل');
      return;
    }

    _menuRequestInProgress = true;
    if (showLoading) {
      setState(() {
        _isLoading = true;
        _error = null;
      });
    } else {
      setState(() {
        _error = null;
      });
    }

    try {
      developer.log(
        '🔍 جاري تحميل منتجات المطعم: ${widget.store.name} (ID: ${widget.store.id})',
      );

      unawaited(_loadRecommendations());
      final categoryProducts =
          await BusinessService.getBusinessCategoriesAndProducts(
            widget.store.id,
            throwOnFailure: true,
          );

      if (!mounted) return;

      developer.log('📦 تم تحميل ${categoryProducts.length} فئة من المنتجات');
      for (final category in categoryProducts.keys) {
        developer.log(
          '   📂 $category: ${categoryProducts[category]?.length ?? 0} منتج',
        );
      }

      final realSections = categoryProducts.keys.toList();

      // 🔥 حفظ بيانات المطعم للاقتراحات في AppStateProvider
      final appState = Provider.of<AppStateProvider>(context, listen: false);
      final businessSuggestionData = BusinessSuggestionData(
        businessId: widget.store.id,
        businessName: widget.store.name,
        businessType: widget.store.businessType,
        availableCategories: realSections,
      );
      appState.setBusinessSuggestionData(
        widget.store.id,
        businessSuggestionData,
      );
      developer.log(
        '💾 تم حفظ بيانات المطعم للاقتراحات: $businessSuggestionData',
      );
      developer.log(
        '🔍 businessType from Store: "${widget.store.businessType}"',
      );
      developer.log(
        '🔍 isRestaurant check: ${businessSuggestionData.isRestaurant}',
      );
      developer.log(
        '📋 availableCategories (${realSections.length}): ${realSections.join(", ")}',
      );

      // إنشاء TabController جديد فقط إذا كانت هناك فئات
      TabController? newTabController;
      if (realSections.isNotEmpty) {
        newTabController = TabController(
          length: realSections.length,
          vsync: this,
        );
      }

      // حفظ مرجع للـ TabController القديم للتخلص منه بأمان
      final oldController = _tabController;

      setState(() {
        _categoryProducts = categoryProducts;
        _isLoading = false;
        _dataLoaded = true; // تعيين حالة التحميل الناجح
        _tabController = newTabController;

        // تحديث keys للفئات الحقيقية
        _keys.clear();
        for (final categoryName in realSections) {
          _keys[categoryName] = GlobalKey();
        }
      });

      _loadMenuOffers();
      if (!_openedClassification &&
          widget.initialClassification != null &&
          widget.initialCategoryName == null) {
        _openedClassification = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || _classificationDismissed) return;
          final target = _classificationKey.currentContext;
          if (target != null)
            Scrollable.ensureVisible(
              target,
              alignment: .15,
              duration: const Duration(milliseconds: 350),
              curve: Curves.easeInOut,
            );
        });
      }
      if (!_openedInitialCategory && widget.initialCategoryName != null) {
        _openedInitialCategory = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          final index = realSections.indexOf(widget.initialCategoryName!);
          if (index < 0) return;
          _tabController?.animateTo(index);
          final categoryContext =
              _keys[widget.initialCategoryName]?.currentContext;
          if (categoryContext != null)
            Scrollable.ensureVisible(
              categoryContext,
              duration: const Duration(milliseconds: 400),
              curve: Curves.easeInOut,
            );
        });
      }

      // التخلص من TabController القديم بأمان
      if (oldController != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          oldController.dispose();
        });
      }

      developer.log(
        '✅ تم تحديث الواجهة بنجاح - ${categoryProducts.length} فئة',
      );
    } catch (e) {
      developer.log('❌ خطأ في تحميل البيانات: $e');
      if (mounted) {
        setState(() {
          _isLoading = false;
          if (!_dataLoaded || showLoading) {
            _error = 'تعذر تحميل المنيو. تحقق من اتصالك وأعد المحاولة.';
          }
        });
      }
    } finally {
      _menuRequestInProgress = false;
    }
  }

  Future<void> _loadWorkingHours() async {
    if (!mounted) return;

    setState(() {
      _loadingWorkingHours = true;
    });

    try {
      developer.log('🕒 جاري تحميل ساعات العمل للمطعم: ${widget.store.id}');

      // استخدام الطريقة الجديدة للحصول على ساعات العمل لجميع الأيام
      final allWorkingHours =
          await WorkingHoursService.getAllBusinessWorkingHours(widget.store.id);

      if (mounted) {
        setState(() {
          if (allWorkingHours != null && allWorkingHours.isNotEmpty) {
            _workingHours = BusinessWorkingHours(
              businessId: widget.store.id,
              workingHours: allWorkingHours,
            );
            developer.log(
              '✅ تم تحميل ساعات العمل بنجاح - ${allWorkingHours.length} أيام',
            );
            developer.log(
              '📋 ساعات العمل: ${allWorkingHours.map((h) => '${h.weekday}: ${h.opening}-${h.closing}').join(', ')}',
            );
          } else {
            _workingHours = null;
            developer.log('⚠️ لا توجد ساعات عمل محددة للمطعم');
          }
          _loadingWorkingHours = false;
          _storeInfoRevision.value++;
        });

        if (_workingHours?.hasWorkingHours == true) {
          developer.log(
            '📅 المطعم ${_workingHours?.isOpenNow == true ? "مفتوح" : "مغلق"} حالياً',
          );
        }
      }
    } catch (e) {
      developer.log('❌ خطأ في تحميل ساعات العمل: $e');
      if (mounted) {
        setState(() {
          _loadingWorkingHours = false;
          _storeInfoRevision.value++;
          // في حالة الخطأ، ننشئ كائن فارغ
          _workingHours = BusinessWorkingHours(
            businessId: widget.store.id,
            workingHours: [],
          );
        });
      }
    }
  }

  // 🔥 الاستماع لتحديثات polling وتحديث حالة المطعم
  void _listenToPollingUpdates() {
    _pollingUpdatesSubscription = _statusPolling.statusUpdates.listen(
      (update) {
        final businessId = update['businessId'] as String?;

        if (businessId == widget.store.id && mounted) {
          developer.log(
            '🔔 StoreDetail: استلام تحديث polling للمطعم $businessId',
          );
          _handleBusinessStatusUpdate(update);
        }
      },
      onError: (error) {
        developer.log('❌ StoreDetail: خطأ في استلام تحديثات polling: $error');
      },
    );

    developer.log('✅ StoreDetail: تم إعداد الاستماع لتحديثات polling');
  }

  void _updateCollapsedState() {
    if (!_scrollCtrl.hasClients) return;

    // الهيدر منهار عندما يتجاوز التمرير (الارتفاع الموسع - ارتفاع الشريط)
    final collapseThreshold = _kExpandedHeight - kToolbarHeight;
    final isCollapsed = _scrollCtrl.offset >= collapseThreshold;

    if (isCollapsed != _collapsed) {
      setState(() {
        _collapsed = isCollapsed;
      });
    }
  }

  void _handleScrollTabSync() {
    if (_isTabTapScrolling) return; // تجاهل أثناء التنقل عبر التبويب
    if (_categoryProducts.isEmpty || _tabController == null) return;

    for (int i = 0; i < _categoryProducts.length; i++) {
      final key = _keys[_categoryProducts.keys.elementAt(i)];
      if (key?.currentContext != null) {
        final box = key!.currentContext!.findRenderObject() as RenderBox;
        final position = box.localToGlobal(Offset.zero, ancestor: null).dy;
        if (position >= 0 && position < 200) {
          if (_tabController!.index != i) {
            _tabController!.animateTo(i);
          }
          break;
        }
      }
    }
  }

  /// 🔄 السحب للأسفل لتحديث الأسعار/التوفر
  Future<void> _handleRefresh() async {
    developer.log('🔄 pull-to-refresh: إعادة تحميل بيانات المطعم');
    await Future.wait([
      _loadBusinessData(force: true, showLoading: false),
      _loadWorkingHours(),
      _loadBusinessStatus(skipCache: true),
      _loadMenuOffers(),
      _loadInterface(force: true),
    ]);
  }

  /// 🧾 تحميل أطباق سبق طلبها المستخدم من هذا المطعم (قسم إعادة الطلب)
  Future<void> _loadPreviousOrderItems() async {
    await DiscoveryHistory.instance.load();
    if (mounted) setState(() {});
  }

  Future<void> _loadInterface({bool force = false, bool apply = true}) async {
    final owner = InterfaceLayoutService.instance.scope;
    final attempt = ++_layoutOfferAttempt;
    try {
      final layout = await InterfaceLayoutService.instance.load(
        'store',
        widget.store.id,
        force: force,
      );
      if (mounted &&
          attempt == _layoutOfferAttempt &&
          owner == InterfaceLayoutService.instance.scope) {
        _interfaceSession.accept(owner, layout, apply: apply);
        setState(() {
          _layoutOfferCards = layout.offers;
          _benefitOfferCards = [];
          _offerCardScope = owner;
        });
        if (SessionService.instance.isLoggedIn &&
            layout.sections.any(
              (s) =>
                  s.source == 'offers' &&
                  s.offerSlot.sources.contains('platform'),
            )) {
          final service = PlatformBenefitsService();
          try {
            final benefits = await service.load(branchId: widget.store.id);
            if (mounted &&
                attempt == _layoutOfferAttempt &&
                owner == InterfaceLayoutService.instance.scope) {
              setState(
                () =>
                    _benefitOfferCards =
                        benefits
                            .where(
                              (b) =>
                                  b.eligible &&
                                  b.remaining > 0 &&
                                  (b.branchIds.isEmpty ||
                                      b.branchIds.contains(widget.store.id)),
                            )
                            .map(StoreOffer.fromBenefit)
                            .toList(),
              );
            }
          } catch (_) {
            /* Existing merchant/platform offers remain independent of benefit loading. */
          } finally {
            service.dispose();
          }
        }
      }
    } catch (_) {
      if (mounted &&
          attempt == _layoutOfferAttempt &&
          owner == InterfaceLayoutService.instance.scope) {
        setState(() {
          _layoutOfferCards = [];
          _benefitOfferCards = [];
        });
      }
    }
  }

  List<InterfaceSection> _storeSections() {
    final merchantOffers = InterfaceSection.fromJson({
      'id': 'merchant-offers',
      'title': 'عروض المطعم',
      'source': 'offers',
      'offerSlot': {
        'sources': ['merchant', 'shared'],
        'showSource': false,
      },
    });
    final layout = _interfaceLayout;
    if (layout?.configured == true) {
      return [
        merchantOffers,
        ...layout!.sections.where(
          (section) =>
              section.id != merchantOffers.id && section.source != 'discounted',
        ),
      ];
    }
    return [
      merchantOffers,
      ...[
            {
              'id': 'last',
              'title': 'طلبك الأخير من هنا',
              'source': 'lastOrder',
            },
            {
              'id': 'featured',
              'title': 'مختارات من القائمة',
              'source': 'featured',
            },
            {
              'id': 'menu',
              'title': 'استكشف القائمة',
              'source': 'menu',
              'layout': 'vertical',
            },
          ]
          .map(
            (j) => InterfaceSection.fromJson({
              ...j,
              'limit': 12,
              'deduplicate': true,
            }),
          )
          .toList(),
    ];
  }

  List<Widget> _buildStoreSections() {
    final output = <Widget>[],
        seen = <String>{},
        all = _categoryProducts.values.expand((p) => p).toList();
    final history = DiscoveryHistory.instance, now = DateTime.now();
    final productOffers = indexStoreOffersByProduct(
      offers: _storeOffers.map(StoreOffer.fromMerchantDiscount),
      productCategories: {
        for (final product in all) product.id: product.categoryId,
      },
      now: now,
    );
    final discoveredOffers = {
      for (final discount in _storeOffers)
        discount.discountId: StoreOffer.fromMerchantDiscount(discount),
    };
    final eligiblePrices = <String, PricedMenuOffer>{
      for (final product in all)
        if (MenuOfferPricing.instance.price(
              widget.store.id,
              product.id,
              product.price,
            )
            case final price?)
          if (price.unit.netFils < price.unit.originalFils) product.id: price,
    };
    for (final entry in eligiblePrices.entries) {
      final offer = discoveredOffers[entry.value.offer.discountId];
      if (offer == null || !offer.live(now)) continue;
      final matches = productOffers[entry.key] ?? const <StoreOffer>[];
      if (!matches.any((match) => match.key == offer.key)) {
        productOffers[entry.key] = [...matches, offer];
      }
    }
    final discounted = {...productOffers.keys, ...eligiblePrices.keys};
    final offerFilter = _menuOffersOnly && discounted.isNotEmpty;
    Widget? offerBadge(ProductModel product) =>
        _menuOfferBadge(product, productOffers[product.id] ?? const []);
    for (final section in _storeSections()) {
      if (!section.visible(SessionService.instance.isLoggedIn, now)) continue;
      if ([
        'menu',
        'search',
        'menuTabs',
        'menuContent',
      ].contains(section.source)) {
        if (section.source == 'menu' || section.source == 'search') {
          output.add(
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 16, 4),
                child: Semantics(
                  button: true,
                  label: 'ابحث في قائمة ${widget.store.name}',
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFFF2F5FA), Color(0xFFE6EDF7)],
                        begin: Alignment.centerRight,
                        end: Alignment.centerLeft,
                      ),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: _showSearchDialog,
                        borderRadius: BorderRadius.circular(18),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 15,
                          ),
                          child: Row(
                            textDirection: TextDirection.rtl,
                            children: [
                              const Icon(
                                Icons.search,
                                color: Color(0xFF00296B),
                                size: 24,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: RotatingSearchHint(
                                  hints: [
                                    'ابحث في قائمة ${widget.store.name}',
                                    'ابحث عن وجبتك المفضلة',
                                    'ماذا تشتهي من القائمة؟',
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }
        if (section.source == 'menu' || section.source == 'menuTabs') {
          output.add(_buildStickyHeader(discounted.length, offerFilter));
        }
        if (section.source == 'menu' || section.source == 'menuContent') {
          final recommendations = _recommendations;
          if (!offerFilter &&
              widget.initialClassification == null &&
              widget.initialCategoryName == null &&
              recommendations?['branchId'] == widget.store.id) {
            output.add(
              SliverToBoxAdapter(
                child: StoreRecommendations(
                  data: recommendations!,
                  onRecommendationEvent: _recommendationEventBatch?.record,
                  recommendationSession: _recommendationSession,
                  products: {
                    for (final product in all)
                      if (_getDishAvailability(product).isAvailable)
                        product.id: product,
                  },
                  canAdd: _canRestaurantAcceptOrders(),
                  onOpen: _openMenuProduct,
                  onAdd: _addToCart,
                  activeDealProductIds: {
                    if (!_merchantOffersFailed)
                      for (final discount in _storeOffers)
                        if (discount.applicability == 'specificItems' &&
                            discount.type != 'freeDelivery' &&
                            StoreOffer.fromMerchantDiscount(discount).live(now))
                          ...discount.applicableItemIds,
                  },
                  badge: offerBadge,
                ),
              ),
            );
          }
          output.add(
            SliverToBoxAdapter(
              child: Column(
                children: [
                  if (offerFilter)
                    Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        18,
                        4,
                        18,
                        4,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              offerText(
                                context,
                                'أصناف عليها عروض',
                                'Items on offer',
                              ),
                            ),
                          ),
                          TextButton(
                            onPressed:
                                () => setState(() => _menuOffersOnly = false),
                            child: Text(
                              offerText(
                                context,
                                'عرض كامل القائمة',
                                'Show full menu',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  for (final entry in _categoryProducts.entries)
                    if (!offerFilter ||
                        entry.value.any(
                          (product) => discounted.contains(product.id),
                        ))
                      _buildIntegratedSection(
                        entry.key,
                        offerFilter
                            ? entry.value
                                .where(
                                  (product) => discounted.contains(product.id),
                                )
                                .toList()
                            : entry.value,
                        (product) => _menuOfferBadge(
                          product,
                          productOffers[product.id] ?? const [],
                          inline: true,
                        ),
                      ),
                ],
              ),
            ),
          );
        }
        continue;
      }
      if (section.source == 'offers') {
        final merchantSection = section.id == 'merchant-offers';
        output.add(
          SliverToBoxAdapter(
            child:
                merchantSection &&
                        _storeOffers.isEmpty &&
                        _loadingMerchantOffers
                    ? const Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 8,
                      ),
                      child: LinearProgressIndicator(),
                    )
                    : merchantSection && _merchantOffersFailed
                    ? TextButton.icon(
                      onPressed: _loadMenuOffers,
                      icon: const Icon(Icons.refresh),
                      label: Text(
                        offerText(
                          context,
                          'تعذّر تحميل عروض المطعم. أعد المحاولة',
                          'Could not load restaurant offers. Try again.',
                        ),
                      ),
                    )
                    : _buildOfferSlot(
                      section,
                      merchantSection: merchantSection,
                    ),
          ),
        );
        continue;
      }
      final products = selectInterfaceProducts(
        section,
        all,
        discounted: discounted,
        previous: history.products(widget.store.id),
        last: history.products(widget.store.id, last: true),
        recent: history.recentProducts(widget.store.id),
        counts: _interfaceLayout?.counts ?? {},
        seen: seen,
      );
      seen.addAll(products.map((p) => p.id));
      output.add(
        SliverToBoxAdapter(
          child: InterfaceProductSection(
            section: section,
            products: products,
            offerBadge: offerBadge,
            available:
                (p) =>
                    _canRestaurantAcceptOrders() &&
                    _getDishAvailability(p).isAvailable,
            reason: (p) => _getDishAvailability(p).reasonText,
            onOpen: _openMenuProduct,
            onAdd: _addToCart,
          ),
        ),
      );
    }
    return output;
  }

  @override
  Widget build(BuildContext context) {
    developer.log(
      '🎨 بناء StoreDetailScreen: _isLoading=$_isLoading, _error=$_error, categories=${_categoryProducts.length}',
    );

    final hasMenu =
        !_isLoading &&
        _error == null &&
        _categoryProducts.isNotEmpty &&
        !_hasNoProducts();

    return Consumer<AppStateProvider>(
      builder:
          (context, appState, _) => BasketInvoiceWarmup(
            branch: widget.store.id,
            storeName: widget.store.name,
            items:
                appState.hasCartItemsForStore(widget.store.id)
                    ? List<Map<String, dynamic>>.from(appState.cartItems)
                    : const [],
            child: Directionality(
              textDirection: Directionality.of(context),
              child: Stack(
                children: [
                  Scaffold(
                    backgroundColor: Colors.white,
                    appBar:
                        _isLoading || _error != null
                            ? AppBar(title: Text(widget.store.name))
                            : null,
                    body:
                        _isLoading
                            ? _buildLoadingWidget()
                            : _error != null
                            ? _buildErrorWidget()
                            : !hasMenu
                            ? _buildEmptyWidget()
                            : _buildMainContent(),
                  ),

                  // زر السلة العائم (يظهر فقط عندما توجد عناصر لهذا المطعم)
                  if (hasMenu)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _buildCartBar(),
                    ),
                ],
              ),
            ),
          ),
    );
  }

  Widget _buildCartBar() {
    return Builder(
      builder: (context) {
        return Consumer<AppStateProvider>(
          builder: (context, appState, child) {
            final hasCartItems = appState.hasCartItemsForStore(widget.store.id);
            developer.log(
              '🛒 Consumer بناء _buildCartBar: hasCartItems=$hasCartItems',
            );

            // إظهار الشريط فقط إذا كانت هناك عناصر في السلة لهذا المطعم
            if (!hasCartItems) {
              return const SizedBox.shrink();
            }

            return AnimatedCartBar(
              storeName: widget.store.name,
              isExpanded: true,
              storeId: widget.store.id,
              stores: [widget.store],
            );
          },
        );
      },
    );
  }

  Widget _buildMainContent() {
    return Stack(
      children: [
        RefreshIndicator(
          color: _primaryPink,
          onRefresh: _handleRefresh,
          child: CustomScrollView(
            controller: _scrollCtrl,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // 1) الهيدر المنهار (SliverAppBar مع صورة الغلاف والمعلومات)
              _buildSliverAppBar(),

              SliverToBoxAdapter(
                child: Container(
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(26),
                    ),
                  ),
                  child: RestaurantHeroDetails(
                    store: widget.store,
                    ratingOverride: _freshRating,
                    reviewsOverride: _freshReviewCount,
                    addressOverride: _storeInfoAddress,
                    displayStatus: RestaurantDisplayStatus.resolve(
                      widget.store,
                      _availabilityStatus,
                    ),
                    onDetails: _showStoreInfoBottomSheet,
                  ),
                ),
              ),

              // 2) بانر "مغلق/مشغول" - يبقى الطلب معطلاً لكن الصفحة تظل مفتوحة
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 3, 16, 0),
                  child: RestaurantSummaryCard(
                    store: widget.store,
                    onDetails: _showStoreInfoBottomSheet,
                  ),
                ),
              ),
              if (widget.initialClassification != null &&
                  !_classificationDismissed)
                SliverToBoxAdapter(
                  child: MenuClassificationFocusSection(
                    key: _classificationKey,
                    focus: widget.initialClassification!,
                    products: widget.initialClassification!.productsFor(
                      widget.store.id,
                      _categoryProducts.values.expand((items) => items),
                    ),
                    available:
                        (product) =>
                            _canRestaurantAcceptOrders() &&
                            _getDishAvailability(product).isAvailable,
                    reason:
                        (product) => _getDishAvailability(product).reasonText,
                    onOpen: _openMenuProduct,
                    onAdd: _addToCart,
                    onClear:
                        () => setState(() => _classificationDismissed = true),
                  ),
                ),
              ..._buildStoreSections(),
              const SliverToBoxAdapter(child: SizedBox(height: 110)),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildLoadingWidget() {
    // ✨ هيكل تحميل shimmer (بدلاً من السبانر)
    return SingleChildScrollView(
      physics: const NeverScrollableScrollPhysics(),
      child: Shimmer.fromColors(
        baseColor: Colors.grey.shade300,
        highlightColor: Colors.grey.shade100,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // صورة الغلاف
            Container(
              height: _kExpandedHeight,
              width: double.infinity,
              color: Colors.white,
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 200,
                    height: 24,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: 140,
                    height: 16,
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                ],
              ),
            ),
            // عناصر منيو وهمية
            for (int i = 0; i < 5; i++)
              Container(
                margin: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                height: 110,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            const SizedBox(height: 100),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorWidget() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.error_outline,
                size: 64,
                color: AppColors.primary,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'خطأ في تحميل البيانات',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _error!,
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey[600],
                height: 1.4,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton.icon(
              onPressed: () => _loadBusinessData(force: true),
              icon: const Icon(Icons.refresh, color: AppColors.secondary),
              label: const Text(
                'إعادة المحاولة',
                style: TextStyle(
                  color: AppColors.secondary,
                  fontWeight: FontWeight.bold,
                ),
              ),
              style: ElevatedButton.styleFrom(
                foregroundColor: readableForeground(_primaryPink),
                backgroundColor: _primaryPink,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 12,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyWidget() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.grey.shade100,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.restaurant_menu,
                size: 64,
                color: Colors.grey.shade400,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'لا توجد منتجات متاحة',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'يبدو أن هذا المطعم لم يضع منتجاته بعد\nجرب مطعماً آخر أو تحقق لاحقاً',
              style: TextStyle(
                fontSize: 14,
                color: Colors.grey[600],
                height: 1.4,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                ElevatedButton.icon(
                  onPressed: _loadBusinessData,
                  icon: const Icon(Icons.refresh, color: AppColors.secondary),
                  label: const Text(
                    'إعادة المحاولة',
                    style: TextStyle(
                      color: AppColors.secondary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: ElevatedButton.styleFrom(
                    foregroundColor: readableForeground(_primaryPink),
                    backgroundColor: _primaryPink,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(25),
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                OutlinedButton.icon(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.arrow_back, color: _primaryPink),
                  label: Text(
                    'العودة للمطاعم',
                    style: TextStyle(
                      color: _primaryPink,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: _primaryPink),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 12,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(25),
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  // ============================================================
  // 🏗️ هيكل الصفحة الجديد (SliverAppBar منهار + أقسام لاصقة)
  // ============================================================

  /// 1) SliverAppBar المنهار: صورة الغلاف + اسم المطعم + أزرار الرجوع/المشاركة/المفضلة
  Widget _buildSliverAppBar() {
    return SliverAppBar(
      pinned: true,
      expandedHeight: _kExpandedHeight,
      backgroundColor: Colors.white,
      elevation: _collapsed ? 2 : 0,
      shadowColor: Colors.black.withValues(alpha: 0.1),
      automaticallyImplyLeading: false,
      leading: Padding(
        padding: const EdgeInsetsDirectional.only(start: 12, top: 6, bottom: 6),
        child: _buildActionButton(
          icon: Icons.arrow_back,
          onPressed: () => Navigator.pop(context),
        ),
      ),
      actions: [
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 8, top: 6, bottom: 6),
          child: _buildActionButton(
            icon: Icons.search,
            onPressed: _showSearchDialog,
          ),
        ),
        // زر مشاركة المطعم
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 8, top: 6, bottom: 6),
          child: _buildActionButton(
            icon: Icons.share_outlined,
            onPressed: _shareStore,
          ),
        ),
        // زر المفضلة
        Padding(
          padding: const EdgeInsetsDirectional.only(end: 12, top: 6, bottom: 6),
          child: Consumer<FavoritesModel>(
            builder: (context, favoritesModel, child) {
              final isFav = favoritesModel.isStoreFavorite(widget.store.id);
              return _buildActionButton(
                icon: isFav ? Icons.favorite : Icons.favorite_border,
                iconColor: AppColors.secondary,
                onPressed: () async {
                  HapticFeedback.lightImpact();
                  try {
                    await favoritesModel.toggleStoreFavorite(
                      widget.store.id,
                      widget.store.name,
                      storeImage: widget.store.image,
                      storeCategory: widget.store.category,
                    );
                  } catch (e) {
                    if (context.mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'تعذر حفظ التغيير في المحفوظة. أعد المحاولة',
                          ),
                          backgroundColor: AppColors.secondary,
                          duration: const Duration(seconds: 3),
                        ),
                      );
                    }
                  }
                },
              );
            },
          ),
        ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        collapseMode: CollapseMode.parallax,
        centerTitle: true,
        titlePadding: const EdgeInsetsDirectional.only(
          start: 64,
          end: 110,
          bottom: 14,
        ),
        title:
            _collapsed
                ? Text(
                  widget.store.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.black87,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                  ),
                )
                : null,
        background: Stack(
          fit: StackFit.expand,
          children: [
            Hero(
              tag: 'store_image_${widget.store.id}',
              child:
                  widget.store.image.isNotEmpty
                      ? Image.network(
                        widget.store.image,
                        fit: BoxFit.cover,
                        errorBuilder:
                            (_, __, ___) => _buildDefaultBackgroundForHeader(),
                      )
                      : _buildDefaultBackgroundForHeader(),
            ),
            const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0, .35, .7, 1],
                  colors: [
                    Color(0x26000000),
                    Color(0x00000000),
                    Color(0x100D1928),
                    Color(0x200D1928),
                  ],
                ),
              ),
            ),
            const Positioned(
              left: 0,
              right: 0,
              bottom: -1,
              height: 26,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// صورة الغلاف مع معلومات المطعم (الحالة الموسعة)
  void _shareStore() {
    HapticFeedback.lightImpact();
    SharePlus.instance.share(
      ShareParams(
        text: 'اطلب من ${widget.store.name} عبر تطبيق Wizz',
        subject: widget.store.name,
      ),
    );
  }

  /// 2) بانر "مغلق/مشغول" — تبقى الصفحة مفتوحة لكن الطلب معطل
  void _scrollToMenuCategory(String category) {
    final target = _keys[category]?.currentContext;
    if (target == null) return;
    _isTabTapScrolling = true;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeInOut,
    ).then((_) {
      Future.delayed(
        const Duration(milliseconds: 120),
        () => _isTabTapScrolling = false,
      );
    });
  }

  Widget _buildStickyHeader(int offerCount, bool offerFilter) {
    final headerHeight = _tabController != null ? 66.0 : 0.0;

    return SliverPersistentHeader(
      pinned: true,
      delegate: _StickyMenuHeaderDelegate(
        height: headerHeight,
        child: Container(
          color: Colors.white,
          child: Column(
            children: [
              // تبويبات الفئات
              if (_tabController != null)
                Expanded(
                  child: Material(
                    color: Colors.white,
                    child: Row(
                      children: [
                        if (offerCount > 0)
                          Flexible(
                            child: TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFF235C86),
                                backgroundColor:
                                    offerFilter
                                        ? const Color(0xFFFFF2BF)
                                        : Colors.transparent,
                              ),
                              onPressed:
                                  () => setState(
                                    () => _menuOffersOnly = !offerFilter,
                                  ),
                              child: Text(
                                offerText(
                                  context,
                                  'عروض الأصناف (${formatArabicNumber(offerCount)})',
                                  'Item offers ($offerCount)',
                                ),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        Expanded(
                          child: TabBar(
                            controller: _tabController,
                            isScrollable: true,
                            labelColor: AppColors.secondary,
                            unselectedLabelColor: Colors.black87,
                            dividerColor: Colors.transparent,
                            indicatorSize: TabBarIndicatorSize.tab,
                            indicator: const UnderlineTabIndicator(
                              borderSide: BorderSide(
                                color: AppColors.secondary,
                                width: 3,
                              ),
                              insets: EdgeInsets.symmetric(horizontal: 12),
                            ),
                            indicatorPadding: EdgeInsets.zero,
                            labelStyle: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                            unselectedLabelStyle: const TextStyle(
                              fontWeight: FontWeight.normal,
                              fontSize: 14,
                            ),
                            tabAlignment: TabAlignment.start,
                            labelPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                            ),
                            tabs:
                                _categoryProducts.keys
                                    .map(
                                      (category) => Tab(
                                        child: Text(
                                          _displayCategoryTitle(
                                            category,
                                            maxChars: 22,
                                          ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    )
                                    .toList(),
                            onTap: (index) {
                              final category = _categoryProducts.keys.elementAt(
                                index,
                              );
                              if (offerFilter &&
                                  _keys[category]?.currentContext == null) {
                                setState(() => _menuOffersOnly = false);
                                WidgetsBinding.instance.addPostFrameCallback((
                                  _,
                                ) {
                                  if (mounted) _scrollToMenuCategory(category);
                                });
                              } else {
                                _scrollToMenuCategory(category);
                              }
                              HapticFeedback.lightImpact();
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

              // خط فاصل عند اللصق
              const Divider(height: 1, color: Color(0xffe5e5e5)),
            ],
          ),
        ),
      ),
    );
  }

  /// شريط البحث في المنيو (يفتح لوحة البحث)
  Widget _buildDefaultBackgroundForHeader() {
    return Container(
      width: double.infinity,
      height: 480, // تطابق الارتفاع المحدث للصورة
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            AppColors.primary.withValues(alpha: 0.6),
            AppColors.secondary.withValues(alpha: 0.8),
            AppColors.primary.withValues(alpha: 0.4),
          ],
          stops: const [0.0, 0.5, 1.0],
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // تأثير دوائر خلفية
          Positioned(
            top: 50,
            right: 30,
            child: Container(
              width: 100,
              height: 100,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.1),
              ),
            ),
          ),
          Positioned(
            bottom: 80,
            left: 50,
            child: Container(
              width: 60,
              height: 60,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.white.withValues(alpha: 0.08),
              ),
            ),
          ),
          // أيقونة المطعم الرئيسية
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Colors.white.withValues(alpha: 0.2),
              border: Border.all(
                color: Colors.white.withValues(alpha: 0.3),
                width: 2,
              ),
            ),
            child: Icon(
              Icons.restaurant_menu,
              size: 80,
              color: Colors.white.withValues(alpha: 0.9),
            ),
          ),
        ],
      ),
    );
  }

  /// زر التفاعل الدائري بنمط طلبات
  Widget _buildActionButton({
    required IconData icon,
    Color? iconColor,
    required VoidCallback onPressed,
  }) {
    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: Colors.white,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: IconButton(
        icon: Icon(icon, color: iconColor ?? discoveryInk, size: 20),
        onPressed: onPressed,
        padding: EdgeInsets.zero,
      ),
    );
  }

  /// نص المراجعات
  void _showStoreInfoBottomSheet() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder:
          (context) => ListenableBuilder(
            listenable: _storeInfoRevision,
            builder:
                (context, _) => Container(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.of(context).size.height * 0.85,
                  ),
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(20),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Handle
                      Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.only(top: 12, bottom: 20),
                        decoration: BoxDecoration(
                          color: Colors.grey[300],
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),

                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'معلومات ${widget.store.name}',
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.black87,
                                ),
                              ),

                              const SizedBox(height: 20),

                              // معلومات تفصيلية
                              _buildInfoRow(
                                Icons.star,
                                'التقييم',
                                arabicNumericLabel(
                                  _freshRating ?? widget.store.ratingLabel,
                                ),
                              ),
                              _buildInfoRow(
                                Icons.timer_outlined,
                                'وقت التحضير',
                                '',
                                content: StorefrontValue(
                                  branchId: widget.store.id,
                                  field: StorefrontField.preparation,
                                  initialPreparationMinutes:
                                      widget.store.averagePreparationMinutes,
                                ),
                              ),
                              _buildInfoRow(
                                Icons.access_time,
                                'الوصول المتوقع',
                                '',
                                content: StorefrontValue(
                                  branchId: widget.store.id,
                                  field: StorefrontField.arrival,
                                ),
                              ),
                              _buildInfoRow(
                                Icons.delivery_dining,
                                'رسوم التوصيل',
                                '',
                                content: StorefrontValue(
                                  branchId: widget.store.id,
                                  field: StorefrontField.fee,
                                ),
                              ),
                              _buildInfoRow(
                                Icons.route_outlined,
                                'المسافة',
                                '',
                                content: StorefrontValue(
                                  branchId: widget.store.id,
                                  field: StorefrontField.distance,
                                ),
                              ),
                              ListenableBuilder(
                                listenable: StorefrontPricing.instance,
                                builder: (context, _) {
                                  final items =
                                      context
                                          .watch<AppStateProvider>()
                                          .cartItems
                                          .where(
                                            (item) =>
                                                item['store_id'] ==
                                                widget.store.id,
                                          )
                                          .toList();
                                  final minimum = StorefrontPricing.instance
                                      .minimumIqd(widget.store.id, items);
                                  return _buildInfoRow(
                                    Icons.shopping_basket_outlined,
                                    'الحد الأدنى للأصناف',
                                    minimum == null
                                        ? 'غير محدد'
                                        : formatIqd(minimum, arabic: true),
                                  );
                                },
                              ),
                              if ((_storeInfoAddress ?? widget.store.address)
                                  .isNotEmpty)
                                _buildInfoRow(
                                  Icons.location_on,
                                  'العنوان',
                                  _storeInfoAddress ?? widget.store.address,
                                ),
                              if (widget.store.categoryLabelAr != null)
                                _buildInfoRow(
                                  Icons.restaurant_menu,
                                  'الفئة',
                                  widget.store.categoryLabelAr!,
                                ),

                              const SizedBox(height: 24),

                              // قسم ساعات العمل المحسن
                              _buildEnhancedWorkingHoursSection(),

                              const SizedBox(height: 20),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
          ),
    );
  }

  /// صف معلومات في Bottom Sheet
  Widget _buildInfoRow(
    IconData icon,
    String label,
    String value, {
    Widget? content,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Icon(icon, color: AppColors.secondary, size: 20),
          const SizedBox(width: 12),
          Text(
            '$label: ',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w500,
              color: Colors.black87,
            ),
          ),
          Expanded(
            child:
                content ??
                Text(
                  value,
                  style: TextStyle(fontSize: 14, color: Colors.grey[700]),
                ),
          ),
        ],
      ),
    );
  }

  /// بناء قسم متكامل داخل الحاوية الموحدة بحواف مستديرة
  Widget _buildIntegratedSection(
    String title,
    List<ProductModel> products,
    Widget? Function(ProductModel) offerBadge,
  ) {
    final appState = context.watch<AppStateProvider>();
    final ordersOpen = _canRestaurantAcceptOrders();
    final arabic = Localizations.localeOf(context).languageCode == 'ar';
    final firstSection = _categoryProducts.keys.first == title;
    return LayoutBuilder(
      key: _keys[title],
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final gutter = switch (width) {
          < 360 => 13.0,
          < 600 => 18.0,
          < 1024 => 26.0,
          < 1280 => 34.0,
          _ => 40.0,
        };
        const columnGap = 24.0;
        final contentWidth = width - 2 * gutter;
        final columns = switch (contentWidth) {
          < 650 => 1,
          < 1250 => 2,
          _ => 3,
        };
        final itemWidth = (contentWidth - (columns - 1) * columnGap) / columns;
        final lastRowStart = ((products.length - 1) ~/ columns) * columns;
        final rowPadding = contentWidth < 460 ? 10.0 : 13.0;
        return Padding(
          padding: EdgeInsets.fromLTRB(gutter, firstSection ? 0 : 9, gutter, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!firstSection)
                const Divider(height: 1, color: Color(0xFFDCE3E8)),
              Padding(
                padding: const EdgeInsets.only(top: 17, bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: Text(
                        title.trim(),
                        style: TextStyle(
                          fontSize:
                              contentWidth >= 900
                                  ? 24
                                  : contentWidth >= 460
                                  ? 23
                                  : 21,
                          height: 1.45,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFF132C45),
                        ),
                      ),
                    ),
                    const SizedBox(width: 9),
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: const Color(0xFFEEF2F5),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        child: Text(
                          arabic
                              ? formatArabicNumber(products.length)
                              : '${products.length}',
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.4,
                            color: Color(0xFF687B8A),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Wrap(
                spacing: columnGap,
                children: [
                  for (final (index, product) in products.indexed)
                    Builder(
                      builder: (context) {
                        final availability = _getDishAvailability(product);
                        final lines =
                            appState.cart.items
                                .where(
                                  (line) =>
                                      line.storeId == widget.store.id &&
                                      line.dish.id == product.id,
                                )
                                .take(2)
                                .toList();
                        final line = lines.length == 1 ? lines.single : null;
                        return Container(
                          width: itemWidth,
                          padding: EdgeInsets.symmetric(vertical: rowPadding),
                          decoration:
                              index < lastRowStart
                                  ? const BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(
                                        color: Color(0xFFEDF0F2),
                                      ),
                                    ),
                                  )
                                  : null,
                          child: RestaurantMenuTile(
                            product: product,
                            offerBadge: offerBadge(product),
                            detailsFirst: true,
                            menuContentWidth: contentWidth,
                            showOfferCondition: true,
                            available: availability.isAvailable && ordersOpen,
                            unavailableReason: availability.reasonText,
                            quantity: line?.quantity ?? 0,
                            onRemove:
                                line == null
                                    ? null
                                    : () => appState.changeCartLineQuantity(
                                      line,
                                      -1,
                                    ),
                            onDetails: () => _openMenuProduct(product),
                            onAdd: () => _addToCart(product),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openMenuProduct(
    ProductModel product, {
    VoidCallback? onAdded,
    RecommendationCartReference? recommendation,
  }) async {
    if (!_canRestaurantAcceptOrders() ||
        !_getDishAvailability(product).isAvailable) {
      return;
    }
    await showDishDetailBottomSheet(
      context,
      dish: Dish(
        id: product.id,
        name: product.name,
        description: product.description,
        imageUrls: product.imageUrl.isEmpty ? [] : [product.imageUrl],
        likesPercent: 0,
        likesCount: 0,
        basePrice: product.price,
        optionGroups: [],
      ),
      storeId: widget.store.id,
      storeName: widget.store.name,
      storeAddress: widget.store.address,
      productData: product,
      onAdded: onAdded,
      recommendation: recommendation,
    );
  }

  int _menuOfferAttempt = 0, _discoveryAttempt = 0;
  void _onOfferScopeChanged() {
    if (!mounted || _merchantOfferScope == _currentMerchantOfferScope) return;
    _closeOfferSheet();
    _menuOffersOnly = false;
    _loadMenuOffers();
    _loadInterface(force: true);
  }

  Future<void> _loadMenuOffers() async {
    await Future.wait([_loadStoreOfferDiscovery(), _loadEligibleMenuOffers()]);
  }

  Future<void> _loadStoreOfferDiscovery() async {
    final attempt = ++_discoveryAttempt;
    final scope = _currentMerchantOfferScope;
    final branch = widget.store.id;
    if (_merchantOfferScope != scope || _merchantOffersFailed) {
      _offerExpiry?.cancel();
      MenuOfferPricing.instance.absorb(branch, []);
      setState(() {
        _merchantOfferScope = scope;
        _storeOffers = [];
        _eligibleMenuOffers = [];
        _loadingMerchantOffers = true;
        _merchantOffersFailed = false;
      });
    }
    try {
      final offers = await OrderService().getStoreDiscounts(
        branch,
        addressId: DeliveryAddressManager.instance.activeAddress?.addressId,
        discoverInStore: true,
      );
      if (!mounted ||
          attempt != _discoveryAttempt ||
          scope != _currentMerchantOfferScope)
        return;
      if (_offerSheetRoute != null &&
          (offers.length != _storeOffers.length ||
              offers.any(
                (offer) =>
                    !_storeOffers.any(
                      (previous) =>
                          previous.discountId == offer.discountId &&
                          previous.pricingRevision == offer.pricingRevision,
                    ),
              ))) {
        _closeOfferSheet();
      }
      _offerExpiry?.cancel();
      final ends =
          offers
              .map((offer) => offer.validTo)
              .nonNulls
              .where((date) => date.isAfter(DateTime.now()))
              .toList()
            ..sort();
      if (ends.isNotEmpty) {
        _offerExpiry = Timer(ends.first.difference(DateTime.now()), () {
          if (!mounted) return;
          setState(
            () => _storeOffers.removeWhere(
              (offer) => offer.validTo?.isAfter(DateTime.now()) == false,
            ),
          );
          _closeOfferSheet();
          _loadMenuOffers();
        });
      }
      setState(() {
        _storeOffers = offers;
        _loadingMerchantOffers = false;
        _merchantOffersFailed = false;
      });
    } catch (_) {
      if (!mounted ||
          attempt != _discoveryAttempt ||
          scope != _currentMerchantOfferScope)
        return;
      _offerExpiry?.cancel();
      _closeOfferSheet();
      setState(() {
        _storeOffers = [];
        _loadingMerchantOffers = false;
        _merchantOffersFailed = true;
      });
    }
  }

  Future<void> _loadEligibleMenuOffers() async {
    final attempt = ++_menuOfferAttempt;
    final scope = _currentMerchantOfferScope;
    final branch = widget.store.id;
    final address = DeliveryAddressManager.instance.activeAddress?.addressId;
    try {
      final ids =
          _categoryProducts.values
              .expand((items) => items)
              .map((p) => p.id)
              .toSet()
              .toList();
      final merged = <String, StoreDiscount>{};
      final groups =
          ids.isEmpty
              ? <List<String>>[[]]
              : [
                for (var i = 0; i < ids.length; i += 40)
                  ids.skip(i).take(40).toList(),
              ];
      for (var index = 0; index < groups.length; index++) {
        final offers = await OrderService().getStoreDiscounts(
          branch,
          addressId: address,
          itemIds: groups[index],
        );
        if (!mounted ||
            attempt != _menuOfferAttempt ||
            scope != _currentMerchantOfferScope) {
          return;
        }
        if (index == 0) {
          merged.addEntries(
            offers.map((offer) => MapEntry(offer.discountId, offer)),
          );
          continue;
        }
        final page = {for (final offer in offers) offer.discountId: offer};
        merged.removeWhere(
          (id, prior) => page[id]?.pricingRevision != prior.pricingRevision,
        );
        merged.updateAll((id, prior) {
          final latest = page[id]!;
          final priorExpiry = prior.itemPricesValidUntil;
          final latestExpiry = latest.itemPricesValidUntil;
          final expiry =
              latestExpiry == null ||
                      (priorExpiry != null &&
                          priorExpiry.isBefore(latestExpiry))
                  ? priorExpiry
                  : latestExpiry;
          return latest.withItemPrices([
            ...prior.itemPrices,
            ...latest.itemPrices,
          ], validUntil: expiry);
        });
      }
      if (!mounted ||
          attempt != _menuOfferAttempt ||
          scope != _currentMerchantOfferScope) {
        return;
      }
      final offers = merged.values.toList();
      MenuOfferPricing.instance.absorb(branch, offers);
      setState(() => _eligibleMenuOffers = offers);
    } catch (_) {
      if (!mounted ||
          attempt != _menuOfferAttempt ||
          scope != _currentMerchantOfferScope)
        return;
      MenuOfferPricing.instance.absorb(branch, []);
      setState(() => _eligibleMenuOffers = []);
    }
  }

  List<StoreOffer> get _presentationOffers {
    final offers = <String, StoreOffer>{
      for (final discount in _eligibleMenuOffers)
        if (discount.discountId.isNotEmpty)
          'merchant:${discount.discountId}': StoreOffer.fromMerchantDiscount(
            discount,
          ),
    };
    if (_offerCardScope == InterfaceLayoutService.instance.scope) {
      for (final offer in [..._layoutOfferCards, ..._benefitOfferCards]) {
        if (offer.source != 'merchant') {
          offers.putIfAbsent(offer.key, () => offer);
        }
      }
    }
    return offers.values.toList();
  }

  Widget _buildOfferSlot(
    InterfaceSection section, {
    required bool merchantSection,
  }) {
    final oldTitle = [
      'عروض الطلب',
      'عروض على طلبك',
      'عروض المطعم',
    ].contains(section.title);
    final title =
        oldTitle
            ? (widget.store.businessType == null ||
                    widget.store.businessType == 'restaurant'
                ? offerText(context, 'عروض المطعم', 'Restaurant offers')
                : offerText(context, 'عروض المتجر', 'Store offers'))
            : section.title;
    final offers =
        merchantSection
            ? _storeOffers.map(StoreOffer.fromMerchantDiscount).toList()
            : _presentationOffers;
    return StoreOffersSection(
      title: title,
      description: section.description,
      config: section.offerSlot,
      offers: offers,
      compact: merchantSection,
      onShowAll: merchantSection ? () => _showAllMerchantOffers(section) : null,
      onDetails: _showSlotOfferDetails,
      onBrowse: _browseSlotOffer,
    );
  }

  void _showAllMerchantOffers(InterfaceSection section) => _showOfferList(
    () => section.offerSlot.select(
      _storeOffers.map(StoreOffer.fromMerchantDiscount).toList(),
      DateTime.now(),
      preview: false,
    ),
  );

  Widget? _menuOfferBadge(
    ProductModel product,
    List<StoreOffer> offers, {
    bool inline = false,
  }) {
    if (offers.isEmpty) return null;
    final direct = MenuOfferPricing.instance.price(
      widget.store.id,
      product.id,
      product.price,
    );
    final preferred =
        offers
            .where((offer) => offer.id == direct?.offer.discountId)
            .firstOrNull ??
        offers.first;
    final confirmed =
        direct?.offer.discountId == preferred.id &&
        direct!.unit.netFils < direct.unit.originalFils;
    final restricted = offerRestriction(context, preferred) != null;
    final conditional = restricted || !confirmed;
    final headline = offerHeadline(context, preferred);
    final label =
        confirmed
            ? headline
            : inline
            ? offerText(context, '$headline بشروط', '$headline · Terms apply')
            : offerText(context, 'عرض بشروط', 'Offer terms');
    final color =
        inline
            ? (restricted ? const Color(0xFF516474) : const Color(0xFF6D5110))
            : (conditional ? const Color(0xFF624B13) : const Color(0xFF0B3054));
    final others = offers.length - 1;
    final suffix =
        others > 0
            ? ' +${offerText(context, formatArabicNumber(others), '$others')}'
            : '';
    return Semantics(
      button: true,
      label: offerText(
        context,
        'عروض ${product.name}',
        '${product.name} offers',
      ),
      child: Material(
        color:
            inline
                ? (conditional
                    ? const Color(0xFFF4F6F8)
                    : const Color(0xFFFFF3C1))
                : (conditional
                    ? const Color(0xFFFFF4C5)
                    : const Color(0xFFFFCB27)),
        borderRadius: BorderRadius.circular(5),
        child: InkWell(
          borderRadius: BorderRadius.circular(5),
          onTap: () {
            List<StoreOffer> current() {
              final now = DateTime.now();
              final price = MenuOfferPricing.instance.price(
                widget.store.id,
                product.id,
                product.price,
              );
              final seen = <String>{};
              return _storeOffers
                  .map(StoreOffer.fromMerchantDiscount)
                  .where(
                    (offer) =>
                        offer.live(now) &&
                        (offer.includes(product.id, product.categoryId) ||
                            price?.offer.discountId == offer.id) &&
                        seen.add(offer.key),
                  )
                  .toList();
            }

            final offers = current();
            if (offers.length == 1) {
              _showSlotOfferDetails(offers.single);
            } else if (offers.isNotEmpty) {
              _showOfferList(current, itemName: product.name);
            }
          },
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 7,
              vertical: inline ? 4 : 5,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (inline) ...[
                  Icon(Icons.sell_outlined, color: color, size: 14),
                  const SizedBox(width: 4),
                ],
                Flexible(
                  child: Text(
                    '$label$suffix',
                    maxLines: inline ? null : 2,
                    overflow: inline ? null : TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: inline ? 12.5 : 11,
                      height: inline ? 1.45 : 1.35,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showOfferList(
    List<StoreOffer> Function() currentOffers, {
    String? itemName,
  }) {
    final scope = _currentMerchantOfferScope;
    void openFromCatalog(
      StoreOffer offer,
      BuildContext sheetContext,
      ValueChanged<StoreOffer> open,
    ) {
      if (scope != _currentMerchantOfferScope || !offer.live(DateTime.now()))
        return;
      _popOfferSheet(sheetContext);
      open(offer);
    }

    _openOfferSheet(
      (sheetContext) => Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(sheetContext).bottom,
        ),
        child: SafeArea(
          top: false,
          minimum: const EdgeInsets.fromLTRB(10, 10, 10, 10),
          child: Material(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(sheetContext).height * .96,
              ),
              child: RestaurantOfferCatalog(
                itemName: itemName,
                offers: currentOffers(),
                onClose: () => _popOfferSheet(sheetContext),
                onDetails:
                    (offer) => openFromCatalog(
                      offer,
                      sheetContext,
                      _showSlotOfferDetails,
                    ),
                onBrowse:
                    (offer) =>
                        openFromCatalog(offer, sheetContext, _browseSlotOffer),
                canBrowse: (offer) => offer.kind != 'delivery',
              ),
            ),
          ),
        ),
      ),
      catalog: true,
    );
  }

  ModalBottomSheetRoute<void>? _offerSheetRoute;

  void _openOfferSheet(WidgetBuilder builder, {bool catalog = false}) {
    _closeOfferSheet();
    final route = ModalBottomSheetRoute<void>(
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: !catalog,
      backgroundColor: catalog ? Colors.transparent : Colors.white,
      constraints: BoxConstraints(maxWidth: catalog ? 940 : 640),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: builder,
    );
    _offerSheetRoute = route;
    Navigator.of(context).push(route).whenComplete(() {
      if (identical(_offerSheetRoute, route)) _offerSheetRoute = null;
    });
  }

  void _closeOfferSheet() {
    final route = _offerSheetRoute;
    _offerSheetRoute = null;
    if (route?.isActive == true) route!.navigator?.removeRoute(route);
  }

  void _popOfferSheet(BuildContext sheetContext) {
    _offerSheetRoute = null;
    Navigator.of(sheetContext).pop();
  }

  void _showSlotOfferDetails(StoreOffer offer) {
    if (!offer.live(DateTime.now())) return;
    final scope = _currentMerchantOfferScope;
    final revision =
        _storeOffers
            .where((candidate) => candidate.discountId == offer.id)
            .firstOrNull
            ?.pricingRevision;
    final products = _offerProducts(offer);
    _openOfferSheet((sheetContext) {
      final restriction = offerRestriction(sheetContext, offer);
      final headline = offerHeadline(sheetContext, offer);
      final nextSchedule = offerNextScheduleLabel(sheetContext, offer);
      return SafeArea(
        top: false,
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    offerText(sheetContext, 'تفاصيل العرض', 'Offer details'),
                    style: const TextStyle(
                      fontSize: 21,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF0B3054),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: offerText(sheetContext, 'إغلاق', 'Close'),
                  onPressed: () => _popOfferSheet(sheetContext),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (offer.imageUrl.isNotEmpty)
              RestaurantOfferPhoto(
                offer: offer,
                width: double.infinity,
                height: 158,
              ),
            const SizedBox(height: 12),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF2BF),
                  borderRadius: BorderRadius.circular(7),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  child: Text(
                    headline,
                    style: const TextStyle(
                      color: Color(0xFF0B3054),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            if (offer.title.isNotEmpty &&
                offer.title.trim() != headline.trim()) ...[
              const SizedBox(height: 8),
              Text(
                offer.title,
                style: const TextStyle(
                  color: Color(0xFF0B3054),
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
            if (offer.description.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(offer.description),
            ],
            RestaurantOfferTerms(offer: offer),
            if (products.isNotEmpty) ...[
              const SizedBox(height: 15),
              Text(
                offerText(sheetContext, 'الأصناف المشمولة', 'Included items'),
                style: const TextStyle(
                  color: Color(0xFF0B3054),
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                ),
              ),
              for (final product in products.take(6))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: ClipRRect(
                    borderRadius: BorderRadius.circular(7),
                    child: SizedBox.square(
                      dimension: 45,
                      child:
                          product.imageUrl.isEmpty
                              ? const Icon(Icons.restaurant_outlined)
                              : Image.network(
                                product.imageUrl,
                                fit: BoxFit.cover,
                                errorBuilder:
                                    (_, __, ___) =>
                                        const Icon(Icons.restaurant_outlined),
                              ),
                    ),
                  ),
                  title: Text(product.name),
                  subtitle: MenuItemPrice(
                    branch: product.businessId,
                    product: product.id,
                    original: product.price,
                  ),
                  trailing: IconButton(
                    tooltip: offerText(
                      sheetContext,
                      'إضافة ${product.name}',
                      'Add ${product.name}',
                    ),
                    onPressed:
                        _canRestaurantAcceptOrders() &&
                                _getDishAvailability(product).isAvailable
                            ? () {
                              if (!_canUseSlotOffer(offer, scope, revision))
                                return;
                              _popOfferSheet(sheetContext);
                              _addToCart(product);
                            }
                            : null,
                    icon: const Icon(Icons.add),
                  ),
                ),
              FilledButton.icon(
                icon: const Icon(Icons.restaurant_menu),
                onPressed: () {
                  if (!_canUseSlotOffer(offer, scope, revision)) return;
                  _popOfferSheet(sheetContext);
                  _browseSlotOffer(offer);
                },
                label: Text(
                  offerText(sheetContext, 'شاهد الأصناف', 'See items'),
                ),
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFFFCB27),
                  foregroundColor: const Color(0xFF0B3054),
                ),
              ),
            ],
            if (restriction != null) ...[
              const SizedBox(height: 10),
              RestaurantOfferNotice(
                text:
                    nextSchedule == null
                        ? restriction
                        : '$restriction\n$nextSchedule',
              ),
            ],
            TextButton(
              onPressed:
                  restriction != null
                      ? null
                      : () {
                        _popOfferSheet(sheetContext);
                        _selectSlotOffer(offer, scope, revision);
                      },
              child: Text(
                offer.source == 'benefit'
                    ? offerText(
                      sheetContext,
                      'استعرض الميزة واستخدمها',
                      'View and use benefit',
                    )
                    : offerText(
                      sheetContext,
                      'اختيار هذا العرض',
                      'Select this offer',
                    ),
              ),
            ),
          ],
        ),
      );
    });
  }

  bool _canUseSlotOffer(StoreOffer offer, String scope, String? revision) {
    if (!mounted ||
        scope != _currentMerchantOfferScope ||
        !offer.live(DateTime.now()))
      return false;
    if (revision != null && offer.source == 'merchant') {
      return _storeOffers.any(
        (candidate) =>
            candidate.discountId == offer.id &&
            candidate.pricingRevision == revision,
      );
    }
    return _presentationOffers.any(
      (candidate) =>
          candidate.key == offer.key &&
          candidate.type == offer.type &&
          candidate.value == offer.value &&
          candidate.startAt == offer.startAt &&
          candidate.endAt == offer.endAt,
    );
  }

  Future<void> _selectSlotOffer(
    StoreOffer offer,
    String scope,
    String? revision,
  ) async {
    if (!_canUseSlotOffer(offer, scope, revision)) return;
    if (offer.source == 'benefit') {
      await showPlatformBenefitsSheet(context, branchId: widget.store.id);
      return;
    }
    final current = PendingOffer.current;
    if (current != null &&
        (current.offer['id'] != offer.id ||
            current.offer['source'] != offer.source)) {
      final replace = await showDialog<bool>(
        context: context,
        builder:
            (c) => AlertDialog(
              title: const Text('استبدال العرض المختار؟'),
              content: const Text(
                'سيحل هذا العرض محل العرض السابق. يُطبق عرض بضاعة واحد لكل طلب.',
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(c, false),
                  child: const Text('رجوع'),
                ),
                TextButton(
                  onPressed: () => Navigator.pop(c, true),
                  child: const Text('استبدال'),
                ),
              ],
            ),
      );
      if (replace != true || !_canUseSlotOffer(offer, scope, revision)) return;
    }
    if (offer.source == 'platform' && offer.code?.isNotEmpty == true)
      PendingOffer.selectCode(offer.code!, offer.endAt);
    else if (offer.source == 'merchant')
      PendingOffer.select(
        PendingOffer(
          '',
          widget.store.id,
          {
            'source': 'merchant',
            'id': offer.id,
            'title': offer.title,
            'type': offer.type,
            'value': offer.value,
          },
          offer.endAt ?? DateTime.now().add(const Duration(hours: 1)),
        ),
      );
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('تم اختيار العرض؛ تُراجع شروطه في السلة.'),
        ),
      );
  }

  List<ProductModel> _offerProducts(StoreOffer offer) {
    if (offer.kind == 'delivery') return const [];
    final seen = <String>{};
    return _categoryProducts.values
        .expand((p) => p)
        .where(
          (p) =>
              (offer.applicability == 'allItems' ||
                  offer.applicability == 'minimumOrder' ||
                  offer.includes(p.id, p.categoryId)) &&
              seen.add(p.id),
        )
        .toList(growable: false);
  }

  void _browseSlotOffer(StoreOffer offer) {
    final all = _offerProducts(offer);
    _openOfferSheet(
      (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * .72,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            children: [
              Text(
                offerHeadline(sheetContext, offer),
                style: const TextStyle(
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                  color: AppColors.secondary,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                offerConditions(sheetContext, offer),
                style: const TextStyle(fontSize: 12, color: Color(0xFF647184)),
              ),
              const SizedBox(height: 20),
              if (all.isEmpty)
                Text(
                  offerText(
                    sheetContext,
                    'لا توجد أصناف مشمولة متاحة في القائمة الحالية.',
                    'No included items are available.',
                  ),
                ),
              for (final product in all)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: RestaurantMenuTile(
                    product: product,
                    available:
                        _canRestaurantAcceptOrders() &&
                        _getDishAvailability(product).isAvailable,
                    unavailableReason: _getDishAvailability(product).reasonText,
                    onDetails: () {
                      _popOfferSheet(sheetContext);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _openMenuProduct(product);
                      });
                    },
                    onAdd: () {
                      _popOfferSheet(sheetContext);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) _addToCart(product);
                      });
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEnhancedWorkingHoursSection() {
    // إذا كان يتم تحميل البيانات
    if (_loadingWorkingHours) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.grey[50],
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey[200]!, width: 1),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                color: AppColors.secondary,
                strokeWidth: 2,
              ),
            ),
            const SizedBox(width: 16),
            Text(
              'جاري تحميل ساعات العمل...',
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey[600],
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
      );
    }

    // إذا لم تتوفر بيانات ساعات العمل
    if (_workingHours == null || !_workingHours!.hasWorkingHours) {
      return Container(
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.grey[50],
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.grey[200]!, width: 1),
        ),
        child: Row(
          children: [
            Icon(Icons.info_outline, color: Colors.grey[400], size: 24),
            const SizedBox(width: 16),
            const Expanded(
              child: Text(
                'ساعات العمل غير متوفرة حالياً',
                style: TextStyle(
                  fontSize: 16,
                  color: Colors.black54,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final availability = _availabilityStatus;
    final isOpen =
        availability?.isAvailable == true &&
        availability?.statusCheckFailed != true;
    final currentStatusText = _workingHoursStatusText();
    final currentStatusIcon = isOpen ? Icons.check_circle : Icons.info_outline;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // عنوان القسم
        Row(
          children: [
            Icon(Icons.access_time, color: AppColors.secondary, size: 24),
            const SizedBox(width: 12),
            const Text(
              'ساعات العمل',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
          ],
        ),

        const SizedBox(height: 16),

        // الحالة الحالية
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.grey[100],
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey[300]!, width: 1),
          ),
          child: Row(
            children: [
              Icon(
                currentStatusIcon,
                color: isOpen ? AppColors.secondary : AppColors.primary,
                size: 20,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الحالة الحالية',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                        color: Colors.grey[700],
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      currentStatusText.isNotEmpty
                          ? currentStatusText
                          : 'غير محددة',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: isOpen ? AppColors.secondary : AppColors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        const SizedBox(height: 16),

        // جدول ساعات العمل
        Container(
          decoration: BoxDecoration(
            color: Colors.grey[50],
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: Colors.grey[200]!, width: 1),
          ),
          child: Column(
            children: [
              // Header
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  vertical: 12,
                  horizontal: 16,
                ),
                decoration: BoxDecoration(
                  color: Colors.grey[200],
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(12),
                  ),
                ),
                child: Text(
                  'ساعات العمل',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    color: Colors.grey[700],
                  ),
                  textAlign: TextAlign.center,
                ),
              ),

              // Days list
              ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                itemCount: _workingHours!.sortedWorkingHours.length,
                separatorBuilder:
                    (context, index) =>
                        Divider(height: 1, color: Colors.grey[200]),
                itemBuilder: (context, index) {
                  final dayHours = _workingHours!.sortedWorkingHours[index];
                  final isToday =
                      dayHours.weekday.toLowerCase() ==
                      _getDayNameFromWeekday(
                        baghdadStoreTime().weekday,
                      ).toLowerCase();

                  String displayText = 'غير متاح';
                  bool isDayClosed = false;

                  // تحديد نص العرض وحالة اليوم
                  if (_workingHours != null && _workingHours!.hasWorkingHours) {
                    final dayName = dayHours.weekday.toLowerCase();
                    final matchingApiData =
                        _workingHours!.sortedWorkingHours
                            .where(
                              (apiDay) =>
                                  apiDay.weekday.toLowerCase() == dayName,
                            )
                            .firstOrNull;

                    if (matchingApiData != null) {
                      if (matchingApiData.isWorkingDay &&
                          matchingApiData.opening.isNotEmpty &&
                          matchingApiData.closing.isNotEmpty &&
                          matchingApiData.opening != 'none' &&
                          matchingApiData.closing != 'none' &&
                          matchingApiData.opening != 'closed' &&
                          matchingApiData.closing != 'closed') {
                        displayText =
                            '${_formatTimeTo12Hour(matchingApiData.opening)} - ${_formatTimeTo12Hour(matchingApiData.closing)}';
                        isDayClosed = false;
                      } else {
                        displayText = 'مغلق';
                        isDayClosed = true;
                      }
                    } else {
                      displayText = 'مغلق';
                      isDayClosed = true;
                    }
                  }

                  return Container(
                    padding: const EdgeInsets.symmetric(
                      vertical: 12,
                      horizontal: 16,
                    ),
                    color: isToday ? Colors.grey[100] : Colors.transparent,
                    child: Row(
                      children: [
                        // Day indicator
                        if (isToday)
                          Container(
                            width: 4,
                            height: 24,
                            decoration: BoxDecoration(
                              color: AppColors.primary,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        if (isToday) const SizedBox(width: 12),

                        // Day name
                        Expanded(
                          flex: 2,
                          child: Text(
                            dayHours.arabicWeekday,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight:
                                  isToday ? FontWeight.bold : FontWeight.w500,
                              color:
                                  isToday ? AppColors.primary : Colors.black87,
                            ),
                          ),
                        ),

                        // Status icon and time
                        Expanded(
                          flex: 3,
                          child: Row(
                            children: [
                              Icon(
                                isDayClosed ? Icons.block : Icons.access_time,
                                size: 16,
                                color:
                                    isDayClosed
                                        ? AppColors.primary
                                        : AppColors.secondary,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  displayText,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight:
                                        isToday
                                            ? FontWeight.bold
                                            : FontWeight.normal,
                                    color:
                                        isDayClosed
                                            ? AppColors.primary
                                            : (isToday
                                                ? AppColors.primary
                                                : Colors.grey[700]),
                                  ),
                                  textAlign: TextAlign.left,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _workingHoursStatusText() {
    final status = _availabilityStatus;
    if (status == null || status.statusCheckFailed) {
      return 'تعذر التحقق من حالة استقبال الطلبات';
    }
    final displayStatus = RestaurantDisplayStatus.resolve(widget.store, status);
    if (displayStatus != RestaurantDisplayStatus.open) {
      return '${displayStatus.label} حالياً';
    }
    final day = _getDayNameFromWeekday(baghdadStoreTime().weekday);
    final closing =
        status.workingHours[day]?.closing ??
        _workingHours?.todayWorkingHours?.closing;
    if (closing == null || !RegExp(r'^\d{2}:\d{2}$').hasMatch(closing)) {
      return 'مفتوح ويستقبل الطلبات';
    }
    return 'مفتوح حتى ${_formatTimeTo12Hour(closing)}';
  }

  String _getDayNameFromWeekday(int weekday) {
    switch (weekday) {
      case DateTime.monday:
        return 'Monday';
      case DateTime.tuesday:
        return 'Tuesday';
      case DateTime.wednesday:
        return 'Wednesday';
      case DateTime.thursday:
        return 'Thursday';
      case DateTime.friday:
        return 'Friday';
      case DateTime.saturday:
        return 'Saturday';
      case DateTime.sunday:
        return 'Sunday';
      default:
        return 'Monday';
    }
  }

  /// تحويل الوقت من 24 ساعة إلى 12 ساعة
  String _formatTimeTo12Hour(String time24) {
    try {
      final parts = time24.split(':');
      if (parts.length != 2) return time24;

      final hour = int.parse(parts[0]);
      final minute = int.parse(parts[1]);

      if (hour == 0) {
        return '12:${minute.toString().padLeft(2, '0')} ص';
      } else if (hour < 12) {
        return '$hour:${minute.toString().padLeft(2, '0')} ص';
      } else if (hour == 12) {
        return '12:${minute.toString().padLeft(2, '0')} م';
      } else {
        return '${hour - 12}:${minute.toString().padLeft(2, '0')} م';
      }
    } catch (e) {
      return time24;
    }
  }

  /// تحميل حالة المطعم من RestaurantAvailabilityService الجديد
  Future<void> _loadBusinessStatus({bool skipCache = false}) async {
    if (!mounted) return;

    try {
      developer.log('🔍 جاري تحميل حالة المطعم: ${widget.store.id}');

      // استخدام الخدمة الجديدة
      final availabilityStatus = await _availabilityService
          .checkRestaurantAvailability(widget.store.id, skipCache: skipCache);

      if (mounted) {
        setState(() {
          _availabilityStatus = availabilityStatus;
          _storeInfoRevision.value++;
        });

        developer.log(
          '✅ تم تحميل حالة المطعم: ${availabilityStatus.isAvailable ? "متاح" : availabilityStatus.reasonUnavailable}',
        );
      }
    } catch (e) {
      developer.log('❌ خطأ في تحميل حالة المطعم: $e');
      if (mounted) {
        setState(() {
          _availabilityStatus = null;
          _storeInfoRevision.value++;
        });

        developer.log('⚠️ حالة التوفر غير معروفة بعد فشل التحقق');
      }
    }
  }

  /// معالجة التحديث الفوري لحالة المطعم مع دعم كامل لتحديثات ساعات العمل و isClosed
  Future<void> _handleBusinessStatusUpdate(
    Map<String, dynamic> updateData,
  ) async {
    try {
      developer.log(
        '🚀 StoreDetailScreen: دخل _handleBusinessStatusUpdate مع بيانات: $updateData',
      );

      final businessId = updateData['businessId'] as String?;
      // توحيد المفاتيح بين polling و WebSocket
      final canAcceptOrders =
          (updateData['canAcceptOrders'] as bool?) ??
          (updateData['acceptingOrders'] as bool?);
      final isBusy = updateData['isBusy'] as bool?;
      final statusMessage = updateData['statusMessage'] as String?;
      final isAvailableDirect =
          updateData['isAvailable'] as bool?; // من polling
      final isWithinWorkingHoursDirect =
          updateData['isWithinWorkingHours'] as bool?; // من polling
      final source = updateData['source'] as String?; // 'polling' أو نوع الحدث

      // 🔥 معالجة تحديثات ساعات العمل و isClosed
      final workingHours = updateData['workingHours'] as Map<String, dynamic>?;
      final workingHoursUpdated = updateData['workingHoursUpdated'] as bool?;
      final forceStatusRecheck = updateData['forceStatusRecheck'] as bool?;
      final dayUpdated = updateData['dayUpdated'] as String?;
      final isClosedToday = updateData['isClosed'] as bool?;
      final isDayClosed = updateData['isDayClosed'] as bool?;
      final eventType = updateData['eventType'] as String?;

      if (businessId == widget.store.id && mounted) {
        developer.log(
          '🔄 StoreDetailScreen: تحديث فوري لحالة المطعم ${widget.store.id}',
        );
        developer.log('   - canAcceptOrders: $canAcceptOrders');
        developer.log('   - isBusy: $isBusy');
        developer.log('   - statusMessage: $statusMessage');
        developer.log('   - workingHoursUpdated: $workingHoursUpdated');
        developer.log('   - workingHours: $workingHours');
        developer.log('   - forceStatusRecheck: $forceStatusRecheck');
        developer.log('   - dayUpdated: $dayUpdated');
        developer.log('   - isClosedToday: $isClosedToday');
        developer.log('   - isDayClosed: $isDayClosed');
        developer.log('   - eventType: $eventType');

        // 🔥 معالجة خاصة لتحديثات isClosed (تحديث فوري بدون استدعاء الخادم)
        if ((eventType == 'day_closed' ||
                eventType == 'day_opened' ||
                eventType == 'working_hours_update') &&
            workingHoursUpdated == true &&
            workingHours != null) {
          developer.log(
            '⚡ StoreDetailScreen: معالجة فورية لتحديث isClosed/ساعات العمل',
          );

          // تحديث فوري لحالة ساعات العمل
          final Map<String, WorkingHours?> convertedWorkingHours = {};
          workingHours.forEach((day, hoursData) {
            if (hoursData is Map<String, dynamic>) {
              // فحص حالة isClosed
              final isClosed = hoursData['isClosed'] as bool? ?? false;
              final opening =
                  hoursData['open'] as String? ??
                  hoursData['opening'] as String? ??
                  '';
              final closing =
                  hoursData['close'] as String? ??
                  hoursData['closing'] as String? ??
                  '';

              if (isClosed) {
                // إذا كان مغلق، ضع قيم خاصة
                convertedWorkingHours[day] = WorkingHours(
                  opening: '',
                  closing: '',
                );
              } else {
                // إذا كان مفتوح، استخدم الساعات الفعلية
                convertedWorkingHours[day] = WorkingHours(
                  opening: opening,
                  closing: closing,
                );
              }

              developer.log(
                '   - $day: isClosed=$isClosed, opening=$opening, closing=$closing',
              );
            }
          });

          // تحديد حالة isWithinWorkingHours الجديدة
          final now = baghdadStoreTime();
          final currentDayName = _getDayNameFromWeekday(now.weekday);
          bool newIsWithinWorkingHours = true;

          // البحث عن اليوم الحالي في البيانات المحدثة
          for (final dayName in [
            'saturday',
            'Saturday',
            'SATURDAY',
            currentDayName,
          ]) {
            final todayData = workingHours[dayName];
            if (todayData is Map<String, dynamic>) {
              final isClosed = todayData['isClosed'] as bool? ?? false;
              if (isClosed) {
                newIsWithinWorkingHours = false;
                developer.log('🚫 المطعم مغلق اليوم: $dayName (isClosed=true)');
                break;
              } else {
                // فحص ساعات العمل العادية
                final opening =
                    todayData['open'] as String? ??
                    todayData['opening'] as String? ??
                    '';
                final closing =
                    todayData['close'] as String? ??
                    todayData['closing'] as String? ??
                    '';
                if (opening.isNotEmpty &&
                    closing.isNotEmpty &&
                    opening != 'none' &&
                    closing != 'none') {
                  // فحص إذا كان الوقت الحالي ضمن ساعات العمل
                  newIsWithinWorkingHours = _isCurrentTimeWithinWorkingHours(
                    opening,
                    closing,
                  );
                  developer.log(
                    '⏰ فحص ساعات العمل: $opening-$closing -> $newIsWithinWorkingHours',
                  );
                }
                break;
              }
            }
          }

          // إنشاء حالة جديدة مع البيانات المحدثة فورياً
          final newAvailabilityStatus = RestaurantAvailabilityStatus(
            businessId: widget.store.id,
            isAvailable:
                (canAcceptOrders ??
                    (_availabilityStatus?.acceptingOrders ?? true)) &&
                newIsWithinWorkingHours,
            acceptingOrders:
                canAcceptOrders ??
                (_availabilityStatus?.acceptingOrders ?? true),
            isWithinWorkingHours: newIsWithinWorkingHours,
            workingHours: convertedWorkingHours,
            checkedAt: DateTime.now(),
            reasonUnavailable: _getReasonFromStatus(
              isBusy,
              canAcceptOrders,
              statusMessage,
              newIsWithinWorkingHours,
            ),
          );

          // تطبيق التحديث فورياً
          setState(() {
            _availabilityStatus = newAvailabilityStatus;
            _storeInfoRevision.value++;
          });

          developer.log('✅ تم تحديث فوري لحالة isClosed في StoreDetailScreen:');
          developer.log('   - isWithinWorkingHours: $newIsWithinWorkingHours');
          developer.log(
            '   - isAvailable: ${newAvailabilityStatus.isAvailable}',
          );
          developer.log(
            '   - reasonUnavailable: ${newAvailabilityStatus.reasonUnavailable}',
          );

          // إعادة تحميل ساعات العمل من قاعدة البيانات للحصول على التفاصيل الكاملة
          if (workingHoursUpdated == true || forceStatusRecheck == true) {
            developer.log(
              '🕒 إعادة تحميل ساعات العمل الكاملة من قاعدة البيانات',
            );
            await _loadWorkingHours();
          }

          // عرض إشعار التحديث
          _showBusinessStatusUpdateNotification(updateData);

          // 🔥 قراءة فورية من Cache لضمان الدقة
          await _refreshBusinessStatus();

          return; // انتهاء المعالجة الفورية
        }

        // 🚀 للتحديثات العادية
        if (source == 'polling' && mounted) {
          // 🔥 إعطاء الأولوية لـ isAvailableNow من API (الأدق)
          final isAvailableNow = updateData['isAvailableNow'] as bool?;
          final currentStatus = updateData['currentStatus'] as String?;
          final isClosed = updateData['isClosed'] as bool?;
          final currentWeekday =
              updateData['currentWeekday'] as String?; // 🔥 اليوم الحالي

          developer.log('🔍 StoreDetailScreen: بيانات polling:');
          developer.log('   - isAvailableNow: $isAvailableNow');
          developer.log('   - currentStatus: $currentStatus');
          developer.log('   - isClosed: $isClosed');
          developer.log('   - acceptingOrders: $canAcceptOrders');
          developer.log(
            '   - isWithinWorkingHours: $isWithinWorkingHoursDirect',
          );
          developer.log('   - currentWeekday: $currentWeekday'); // 🔥 debug

          // تحديث مباشر بدون طلب شبكة اعتماداً على البيانات المرسلة من خدمة polling
          // 🔥 استخدام isAvailableNow كمصدر رئيسي للحقيقة
          final effectiveIsAvailable =
              isAvailableNow ??
              ((isAvailableDirect != null)
                  ? isAvailableDirect
                  : ((canAcceptOrders ?? false) &&
                      (isWithinWorkingHoursDirect ?? false)));

          // 🔥 استخدام isWithinWorkingHoursDirect من Backend (محسوب بـ timezone صحيح)
          final effectiveIsWithinWorkingHours =
              isWithinWorkingHoursDirect ??
              _availabilityStatus?.isWithinWorkingHours ??
              true;

          final updatedStatus = RestaurantAvailabilityStatus(
            businessId: widget.store.id,
            isAvailable: effectiveIsAvailable,
            acceptingOrders:
                canAcceptOrders ??
                _availabilityStatus?.acceptingOrders ??
                false,
            isWithinWorkingHours: effectiveIsWithinWorkingHours,
            workingHours: _availabilityStatus?.workingHours ?? {},
            checkedAt: DateTime.now(),
            reasonUnavailable: _getReasonFromStatus(
              isBusy,
              canAcceptOrders,
              statusMessage,
              effectiveIsWithinWorkingHours,
            ),
          );

          developer.log('✅ StoreDetailScreen: تحديث حالة المطعم:');
          developer.log('   - isAvailable: ${updatedStatus.isAvailable}');
          developer.log(
            '   - acceptingOrders: ${updatedStatus.acceptingOrders}',
          );
          developer.log(
            '   - isWithinWorkingHours: ${updatedStatus.isWithinWorkingHours}',
          );

          setState(() {
            _availabilityStatus = updatedStatus;
            _storeInfoRevision.value++;
          });
          // تعطيل SnackBar المزعجة - فقط تحديث UI
          // _showBusinessStatusUpdateNotification(updateData);
        } else {
          await _refreshBusinessStatus();
        }

        // 🔥 إجبار rebuild إضافي للتأكد من التحديث المرئي
        Future.delayed(const Duration(milliseconds: 100), () {
          if (mounted) {
            setState(() {});
            developer.log(
              '🔄 إعادة build إضافية للتأكد من التحديث المرئي في StoreDetailScreen',
            );
          }
        });
      }
    } catch (e) {
      developer.log(
        '❌ خطأ في معالجة تحديث حالة المطعم في StoreDetailScreen: $e',
      );
    }
  }

  /// بدء تحديث دوري لحالة المطعم
  void _startBusinessStatusUpdates() {
    // تحديث كل 30 ثانية
    _statusRefreshTimer = Timer.periodic(const Duration(seconds: 30), (timer) {
      if (mounted) {
        _refreshBusinessStatus();
      } else {
        timer.cancel();
      }
    });
  }

  /// إجبار إعادة تحميل حالة المطعم من الخادم
  Future<void> _refreshBusinessStatus() async {
    if (!mounted) return;

    try {
      developer.log('🔄 تحديث دوري لحالة المطعم: ${widget.store.id}');

      // استخدام الخدمة الجديدة
      final newAvailabilityStatus = await _availabilityService
          .checkRestaurantAvailability(widget.store.id);

      if (mounted && _availabilityStatus != null) {
        // التحقق من تغيير الحالة
        if (_availabilityStatus!.isAvailable !=
                newAvailabilityStatus.isAvailable ||
            _availabilityStatus!.acceptingOrders !=
                newAvailabilityStatus.acceptingOrders) {
          developer.log(
            '📊 تغييرت حالة المطعم من ${_availabilityStatus!.isAvailable ? "متاح" : "غير متاح"} إلى ${newAvailabilityStatus.isAvailable ? "متاح" : "غير متاح"}',
          );

          setState(() {
            _availabilityStatus = newAvailabilityStatus;
            _storeInfoRevision.value++;
          });
        }
      }
    } catch (e) {
      developer.log('❌ خطأ في تحديث حالة المطعم: $e');
    }
  }

  /// إعداد WebSocket listener لتحديثات فورية - يدعم كلا النوعين من التحديثات
  void _setupSubscriptionListener() {
    try {
      developer.log(
        '🔌 StoreDetailScreen: إعداد SubscriptionManager للمطعم: ${widget.store.id}',
      );

      // إلغاء أي اشتراك سابق
      _businessStatusSubscription?.cancel();

      // الاشتراك في تحديثات polling من SubscriptionManager
      _businessStatusSubscription = _subscriptionManager
          .subscribeToBusinessStatus(widget.store.id, _subscriberId)
          .listen(
            (updateData) async {
              developer.log(
                '📥 StoreDetail: استقبال تحديث من ${updateData['source'] ?? 'unknown'} للمطعم: ${widget.store.id}',
              );

              // Debouncing: منع التحديثات المتعددة خلال ثانية واحدة
              final now = DateTime.now();
              if (_lastUpdateTime != null &&
                  now.difference(_lastUpdateTime!).inMilliseconds < 1000) {
                developer.log('⏭️ تجاهل تحديث متكرر (debouncing)');
                return;
              }
              _lastUpdateTime = now;

              // معالجة التحديث
              await _handleBusinessStatusUpdate(updateData);
            },
            onError: (error) {
              developer.log('❌ خطأ في استقبال تحديثات المطعم: $error');
            },
            onDone: () {
              developer.log(
                '⚠️ تم إغلاق stream للمطعم ${widget.store.id} - إعادة إعداد',
              );
              if (mounted) {
                Future.delayed(const Duration(seconds: 2), () {
                  if (mounted) _setupSubscriptionListener();
                });
              }
            },
          );

      developer.log(
        '✅ تم إعداد SubscriptionManager بنجاح للمطعم: ${widget.store.id}',
      );
    } catch (e) {
      developer.log('❌ خطأ في إعداد SubscriptionManager: $e');
      Future.delayed(const Duration(seconds: 5), () {
        if (mounted) _setupSubscriptionListener();
      });
    }
  }

  /// عرض إشعار تحديث حالة المطعم
  void _showBusinessStatusUpdateNotification(Map<String, dynamic> updateData) {
    if (!mounted) return;

    final canAcceptOrders = updateData['canAcceptOrders'] as bool? ?? true;
    final statusMessage = updateData['statusMessage'] as String? ?? '';

    String message;
    Color backgroundColor;
    IconData icon;

    if (canAcceptOrders) {
      message =
          statusMessage.isNotEmpty
              ? statusMessage
              : 'المطعم متاح الآن لاستقبال الطلبات';
      backgroundColor = AppColors.primary;
      icon = Icons.check_circle;
    } else {
      message =
          statusMessage.isNotEmpty
              ? statusMessage
              : 'المطعم غير متاح حالياً لاستقبال الطلبات';
      backgroundColor = AppColors.secondary;
      icon = Icons.info;
    }

    // التحقق مرة أخرى قبل عرض الـ SnackBar
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            Icon(icon, color: Colors.white),
            const SizedBox(width: 8),
            Expanded(
              child: Text(message, style: const TextStyle(color: Colors.white)),
            ),
          ],
        ),
        backgroundColor: backgroundColor,
        duration: const Duration(seconds: 4),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
    );
  }

  /// فحص إذا كان الوقت الحالي ضمن ساعات العمل
  bool _isCurrentTimeWithinWorkingHours(String opening, String closing) {
    try {
      final now = DateTime.now();
      final currentTime =
          "${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}";

      // تحويل الأوقات إلى دقائق لسهولة المقارنة
      int timeToMinutes(String time) {
        final parts = time.split(':');
        return int.parse(parts[0]) * 60 + int.parse(parts[1]);
      }

      final currentMinutes = timeToMinutes(currentTime);
      final openingMinutes = timeToMinutes(opening);
      final closingMinutes = timeToMinutes(closing);

      // التعامل مع الحالات العادية والحالات التي تتجاوز منتصف الليل
      if (closingMinutes > openingMinutes) {
        // حالة عادية (مثل 08:00 - 22:00)
        return currentMinutes >= openingMinutes &&
            currentMinutes <= closingMinutes;
      } else {
        // حالة تتجاوز منتصف الليل (مثل 22:00 - 06:00)
        return currentMinutes >= openingMinutes ||
            currentMinutes <= closingMinutes;
      }
    } catch (e) {
      developer.log('خطأ في فحص ساعات العمل: $e');
      return true; // افتراض أنه مفتوح في حالة الخطأ
    }
  }

  /// الحصول على سبب عدم الإتاحة
  String _getReasonFromStatus(
    bool? isBusy,
    bool? canAcceptOrders,
    String? statusMessage,
    bool isWithinWorkingHours,
  ) {
    if (!isWithinWorkingHours) {
      return 'مغلق';
    }

    if (isBusy == true || canAcceptOrders == false) {
      return statusMessage?.isNotEmpty == true ? statusMessage! : 'مشغول';
    }

    return 'متاح';
  }

  /// التحقق من قدرة المطعم على قبول الطلبات
  bool _canRestaurantAcceptOrders() {
    // Priority 1: Check working hours
    bool isRestaurantOpen = true;

    if (_availabilityStatus != null) {
      isRestaurantOpen = _availabilityStatus!.isWithinWorkingHours;
    } else if (_workingHours != null) {
      isRestaurantOpen = _workingHours!.isOpenNow;
    }

    if (!isRestaurantOpen) {
      return false;
    }

    // Priority 2: Check if accepting orders (busy)
    if (_availabilityStatus != null && !_availabilityStatus!.acceptingOrders) {
      return false;
    }

    // Priority 3: Check general availability
    if (_availabilityStatus != null && !_availabilityStatus!.isAvailable) {
      return false;
    }

    return true;
  }

  /// الحصول على رسالة حالة المطعم
  String? _getRestaurantStatusMessage() {
    final status = _availabilityStatus;
    if (status != null) return status.orderUnavailableMessage;
    if (_workingHours?.isOpenNow == false) {
      return 'المطعم مغلق حاليًا وفقًا لساعات العمل.';
    }
    return null;
  }

  /// الحصول على أيقونة حالة المطعم
  IconData _getRestaurantStatusIcon() {
    bool isRestaurantOpen = true;

    if (_availabilityStatus != null) {
      isRestaurantOpen = _availabilityStatus!.isWithinWorkingHours;
    } else if (_workingHours != null) {
      isRestaurantOpen = _workingHours!.isOpenNow;
    }

    if (!isRestaurantOpen) {
      return Icons.access_time;
    }

    if (_availabilityStatus != null && !_availabilityStatus!.acceptingOrders) {
      return Icons.schedule;
    }

    if (_availabilityStatus != null && !_availabilityStatus!.isAvailable) {
      return Icons.info;
    }

    return Icons.check_circle;
  }

  /// الحصول على لون حالة المطعم
  Color _getRestaurantStatusColor() {
    // Priority 1: Check working hours
    bool isRestaurantOpen = true;

    if (_availabilityStatus != null) {
      isRestaurantOpen = _availabilityStatus!.isWithinWorkingHours;
    } else if (_workingHours != null) {
      isRestaurantOpen = _workingHours!.isOpenNow;
    }

    if (!isRestaurantOpen) {
      return AppColors.primary; // مغلق بسبب ساعات العمل - استخدام اللون الأساسي
    }

    // Priority 2: Check if accepting orders (busy)
    if (_availabilityStatus != null && !_availabilityStatus!.acceptingOrders) {
      return AppColors
          .secondary; // مشغول أو لا يستقبل طلبات - استخدام اللون الثانوي
    }

    // Priority 3: Check general availability
    if (_availabilityStatus != null && !_availabilityStatus!.isAvailable) {
      return AppColors.secondary; // غير متاح بشكل عام - استخدام اللون الثانوي
    }

    return Colors.green; // متاح ومفتوح
  }

  /// دالة لتحديد حالة إتاحة الطبق
  DishAvailability _getDishAvailability(ProductModel product) {
    // 🔥 التحقق من علم التوفر القادم من الـ API (نفدت الكمية / موقوف)
    if (!product.isAvailable) {
      return const DishAvailability(
        isAvailable: false,
        reasonText: 'نفدت الكمية',
        message: 'هذا المنتج غير متوفر حالياً',
        icon: Icons.remove_shopping_cart,
        statusColor: Colors.red,
      );
    }

    // التحقق من السعر - إذا كان السعر 0 أو أقل، المنتج غير متاح
    if (product.price <= 0) {
      return const DishAvailability(
        isAvailable: false,
        reasonText: 'غير متاح',
        message: 'هذا المنتج غير متاح حالياً',
        icon: Icons.remove_circle,
        statusColor: Colors.red,
      );
    }

    // التحقق من الاسم - إذا كان فارغاً، المنتج غير صالح
    if (product.name.trim().isEmpty) {
      return const DishAvailability(
        isAvailable: false,
        reasonText: 'غير صالح',
        message: 'بيانات المنتج غير صالحة',
        icon: Icons.error,
        statusColor: Colors.red,
      );
    }

    // المنتج متاح
    return const DishAvailability(
      isAvailable: true,
      reasonText: 'متاح',
      message: 'المنتج متاح للطلب',
      icon: Icons.check_circle,
      statusColor: Colors.green,
    );
  }

  /// إضافة منتج إلى السلة (مع نافذة تعارض المطاعم عند الحاجة)
  Future<void> _addToCart(
    ProductModel product, {
    VoidCallback? onAdded,
    RecommendationCartReference? recommendation,
  }) async {
    if (!product.isAvailable) return;
    if (product.effectiveOptionGroups.isNotEmpty) {
      await _openMenuProduct(
        product,
        onAdded: onAdded,
        recommendation: recommendation,
      );
      return;
    }
    try {
      final appState = Provider.of<AppStateProvider>(context, listen: false);

      // طباعة عنوان المطعم للتشخيص
      developer.log('🏪 _addToCart: إضافة منتج للسلة من المطعم:');
      developer.log('  اسم المطعم: ${widget.store.name}');
      developer.log('  معرف المطعم: ${widget.store.id}');

      // تحديد العنوان النهائي للمطعم
      final finalStoreAddress =
          widget.store.address.isEmpty || widget.store.address.contains('متوفر')
              ? 'عنوان المطعم غير محدد - ${widget.store.name}'
              : widget.store.address;

      final cartItem = {
        'id': product.id,
        'name': product.name,
        'price': product.price,
        'description': product.description,
        'image': product.imageUrl,
        'quantity': 1,
        'store_id': widget.store.id,
        'store_name': widget.store.name,
        'store_address': finalStoreAddress, // عنوان المطعم للسائقين
        'store_image': widget.store.image, // ✅ صورة المطعم للسائقين
        'customizations': <Map<String, dynamic>>[], // قائمة فارغة من التخصيصات
        'special_instructions': '', // تعليمات خاصة فارغة
        'total_price': product.price, // السعر الإجمالي
      };

      // 🔥 فحص تعارض المطاعم: السلة لكلها عناصر من مطعم واحد فقط
      final existingStoreId = appState.cart.currentStoreId;
      final bool added;
      if (existingStoreId != null && existingStoreId != widget.store.id) {
        if (!mounted) return;
        final otherStoreName = appState.cartStoreName ?? 'مطعم آخر';
        final clearAndAdd = await showClearCartConflictSheet(
          context,
          otherStoreName: otherStoreName,
        );
        if (clearAndAdd == true) {
          developer.log(
            '🗑️ مسح السلة وإضافة ${product.name} من ${widget.store.name}',
          );
          await appState.clearCart(trackRemovals: true);
          added = await appState.addToCart(
            cartItem,
            recommendation: recommendation,
          );
        } else {
          developer.log('⏸️ الاحتفاظ بالسلة الحالية - تم إلغاء الإضافة');
          return;
        }
      } else {
        // إضافة العنصر للسلة
        added = await appState.addToCart(
          cartItem,
          recommendation: recommendation,
        );
      }

      if (appState.errorMessage == null)
        MenuOfferPricing.instance.select(
          widget.store.id,
          product.id,
          product.price,
        );

      // التحقق من نجاح الإضافة قبل عرض رسالة التأكيد
      if (appState.errorMessage != null) {
        if (appState.errorMessage == 'DIFFERENT_STORE') {
          appState.clearError();
        }
        developer.log('⚠️ لم تتم إضافة المنتج: ${appState.errorMessage}');
        return;
      }

      if (added) onAdded?.call();
      developer.log('✅ تم إضافة ${product.name} إلى السلة');

      // The cart pulse confirms a successful addition without a snackbar.
    } catch (e) {
      developer.log('❌ خطأ في إضافة المنتج للسلة: $e');

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('خطأ في إضافة المنتج للسلة: ${e.toString()}'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// عرض قائمة البحث المنبثقة من الأسفل
  void _showSearchDialog() {
    final TextEditingController searchController = TextEditingController();
    List<ProductModel> searchResults = [];
    bool isSearching = false;
    Timer? searchTimer; // إضافة timer للـ debouncing

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder:
          (context) => StatefulBuilder(
            builder:
                (context, setModalState) => Container(
                  height: MediaQuery.of(context).size.height * 0.85,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.vertical(
                      top: Radius.circular(25),
                    ),
                  ),
                  child: Column(
                    children: [
                      // Handle bar
                      Container(
                        width: 40,
                        height: 4,
                        margin: const EdgeInsets.symmetric(vertical: 12),
                        decoration: BoxDecoration(
                          color: Colors.grey[300],
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),

                      // Header
                      Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
                          vertical: 10,
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                Icons.search,
                                color: AppColors.primary,
                                size: 24,
                              ),
                            ),
                            const SizedBox(width: 12),
                            const Text(
                              'البحث في القائمة',
                              style: TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.bold,
                                color: Colors.black87,
                              ),
                            ),
                            const Spacer(),
                            IconButton(
                              onPressed: () {
                                searchTimer
                                    ?.cancel(); // تنظيف الـ timer عند الإغلاق
                                Navigator.pop(context);
                              },
                              icon: const Icon(Icons.close, color: Colors.grey),
                              style: IconButton.styleFrom(
                                foregroundColor: readableForeground(
                                  Colors.grey[100],
                                ),
                                backgroundColor: Colors.grey[100],
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const Divider(height: 1),

                      // Search Field
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Container(
                          decoration: BoxDecoration(
                            color: Colors.grey[50],
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(
                              color: Colors.grey[200]!,
                              width: 1.5,
                            ),
                          ),
                          child: TextField(
                            controller: searchController,
                            autofocus: true,
                            onChanged: (value) {
                              // إلغاء البحث السابق
                              searchTimer?.cancel();

                              setModalState(() {
                                isSearching = value.isNotEmpty;
                              });

                              if (value.isNotEmpty) {
                                // إضافة delay قصير لتحسين الأداء
                                searchTimer = Timer(
                                  const Duration(milliseconds: 300),
                                  () {
                                    if (mounted) {
                                      _performSearch(value, setModalState, (
                                        results,
                                      ) {
                                        searchResults = results;
                                      });
                                    }
                                  },
                                );
                              } else {
                                setModalState(() {
                                  searchResults.clear();
                                });
                              }
                            },
                            onSubmitted: (value) {
                              if (value.isNotEmpty) {
                                _performSearch(value, setModalState, (results) {
                                  searchResults = results;
                                });
                              }
                            },
                            decoration: InputDecoration(
                              hintText: 'ابحث عن طبق أو مشروب...',
                              hintStyle: TextStyle(
                                color: Colors.grey[500],
                                fontSize: 16,
                              ),
                              prefixIcon: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Icon(
                                  Icons.search,
                                  color: AppColors.primary,
                                  size: 22,
                                ),
                              ),
                              suffixIcon:
                                  searchController.text.isNotEmpty
                                      ? IconButton(
                                        onPressed: () {
                                          searchTimer
                                              ?.cancel(); // إلغاء البحث المُعلَّق
                                          searchController.clear();
                                          setModalState(() {
                                            searchResults.clear();
                                            isSearching = false;
                                          });
                                        },
                                        icon: Icon(
                                          Icons.clear,
                                          color: Colors.grey[400],
                                          size: 20,
                                        ),
                                      )
                                      : null,
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 16,
                              ),
                            ),
                            style: const TextStyle(
                              fontSize: 16,
                              color: Colors.black87,
                            ),
                          ),
                        ),
                      ),

                      // Content Area
                      Expanded(
                        child:
                            isSearching
                                ? _buildSearchResults(
                                  searchResults,
                                  setModalState,
                                )
                                : _buildSearchSuggestions(),
                      ),
                    ],
                  ),
                ),
          ),
    );
  }

  // تنفيذ البحث المحسن
  void _performSearch(
    String query,
    StateSetter setModalState,
    Function(List<ProductModel>) onResults,
  ) {
    if (query.trim().isEmpty) {
      setModalState(() {
        onResults([]);
      });
      return;
    }

    List<ProductModel> results = [];
    final searchTerm = query.toLowerCase().trim();

    // البحث في جميع المنتجات مع ترتيب النتائج حسب الصلة
    for (final categoryProducts in _categoryProducts.values) {
      for (final product in categoryProducts) {
        final productName = product.name.toLowerCase();
        final productDescription = product.description.toLowerCase();

        // البحث الدقيق أولاً (يبدأ بالكلمة)
        if (productName.startsWith(searchTerm)) {
          results.insert(0, product); // إضافة في المقدمة
        }
        // البحث في اسم المنتج
        else if (productName.contains(searchTerm)) {
          results.add(product);
        }
        // البحث في الوصف
        else if (productDescription.contains(searchTerm)) {
          results.add(product);
        }
      }
    }

    // إزالة المكررات (في حالة وجود منتج يحتوي على الكلمة في الاسم والوصف)
    final uniqueResults = <ProductModel>[];
    final addedIds = <String>{};

    for (final product in results) {
      if (!addedIds.contains(product.id)) {
        uniqueResults.add(product);
        addedIds.add(product.id);
      }
    }

    setModalState(() {
      onResults(uniqueResults);
    });
  }

  // عرض نتائج البحث
  Widget _buildSearchResults(
    List<ProductModel> results,
    StateSetter setModalState,
  ) {
    if (results.isEmpty) {
      return _buildEmptySearchResults();
    }

    return ListView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      itemCount: results.length,
      itemBuilder: (context, index) {
        final product = results[index];
        return _buildSearchResultItem(product, setModalState);
      },
    );
  }

  // عنصر نتيجة البحث
  Widget _buildSearchResultItem(
    ProductModel product,
    StateSetter setModalState,
  ) {
    final dishAvailability = _getDishAvailability(product);
    final canOrder = dishAvailability.isAvailable;
    final canRestaurantAcceptOrders = _canRestaurantAcceptOrders();
    final isCompletelyUnavailable = !canRestaurantAcceptOrders || !canOrder;

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey[200]!, width: 1),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: InkWell(
        onTap:
            isCompletelyUnavailable
                ? null
                : () async {
                  Navigator.pop(context); // إغلاق البحث

                  // التحقق من حالة المطعم مرة أخرى قبل الانتقال
                  bool canRestaurantAcceptOrders = _canRestaurantAcceptOrders();
                  String? restaurantStatusMessage =
                      _getRestaurantStatusMessage();

                  if (!canRestaurantAcceptOrders) {
                    // عرض رسالة حالة المطعم
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Container(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  _getRestaurantStatusIcon(),
                                  color: AppColors.secondary,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  restaurantStatusMessage ??
                                      'المطعم غير متاح حالياً',
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.secondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        backgroundColor: _getRestaurantStatusColor().withValues(
                          alpha: 0.9,
                        ),
                        behavior: SnackBarBehavior.floating,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        margin: EdgeInsets.fromLTRB(
                          16,
                          16,
                          16,
                          MediaQuery.of(context).padding.bottom + 100,
                        ),
                        duration: const Duration(seconds: 3),
                        elevation: 6,
                      ),
                    );
                    return;
                  }

                  // التحقق من حالة الطبق الفردي
                  if (!canOrder) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Container(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.2),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Icon(
                                  dishAvailability.icon,
                                  color: AppColors.secondary,
                                  size: 18,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  dishAvailability.message,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w500,
                                    color: AppColors.secondary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        backgroundColor: dishAvailability.statusColor
                            .withValues(alpha: 0.9),
                        behavior: SnackBarBehavior.floating,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        margin: EdgeInsets.fromLTRB(
                          16,
                          16,
                          16,
                          MediaQuery.of(context).padding.bottom + 100,
                        ),
                        duration: const Duration(seconds: 3),
                        elevation: 6,
                      ),
                    );
                    return;
                  }

                  // فتح تفاصيل الطبق في لوحة سفلية مع تمرير productData
                  final dish = Dish(
                    id: product.id,
                    name: product.name,
                    description: product.description,
                    imageUrls:
                        product.imageUrl.isNotEmpty ? [product.imageUrl] : [],
                    likesPercent: 85,
                    likesCount: 120,
                    basePrice: product.price,
                    optionGroups: [],
                  );

                  try {
                    developer.log(
                      '🔄 فتح اللوحة السفلية لتفاصيل الطبق من البحث',
                    );
                    developer.log('  منتج: ${product.name}');
                    developer.log('  تمرير productData: نعم');

                    final result = await showDishDetailBottomSheet(
                      context,
                      dish: dish,
                      storeId: widget.store.id,
                      storeName: widget.store.name, // تمرير اسم المتجر
                      storeAddress:
                          widget.store.address, // تمرير عنوان المتجر للسائقين
                      productData: product, // تمرير بيانات المنتج الكاملة
                    );

                    developer.log(
                      '🔙 إغلاق اللوحة السفلية لتفاصيل الطبق (من البحث)',
                    );
                    developer.log('  النتيجة: $result');
                  } catch (e) {
                    developer.log('❌ خطأ في فتح اللوحة السفلية من البحث: $e');
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            'خطأ في فتح تفاصيل الطبق: ${e.toString()}',
                          ),
                          backgroundColor: Colors.red,
                        ),
                      );
                    }
                  }
                },
        borderRadius: BorderRadius.circular(16),
        splashColor: AppColors.primary.withValues(
          alpha: 0.1,
        ), // إضافة تأثير splash
        highlightColor: AppColors.primary.withValues(
          alpha: 0.05,
        ), // إضافة تأثير highlight
        child: Opacity(
          opacity: isCompletelyUnavailable ? 0.6 : 1.0,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                // صورة المنتج
                Hero(
                  // إضافة Hero animation للصورة
                  tag: 'search_product_${product.id}',
                  child: Container(
                    width: 70,
                    height: 70,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      color: Colors.grey[100],
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 4,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child:
                          product.imageUrl.isNotEmpty
                              ? Image.network(
                                product.imageUrl,
                                fit: BoxFit.cover,
                                loadingBuilder: (
                                  context,
                                  child,
                                  loadingProgress,
                                ) {
                                  if (loadingProgress == null) return child;
                                  return Center(
                                    child: CircularProgressIndicator(
                                      value:
                                          loadingProgress.expectedTotalBytes !=
                                                  null
                                              ? loadingProgress
                                                      .cumulativeBytesLoaded /
                                                  loadingProgress
                                                      .expectedTotalBytes!
                                              : null,
                                      strokeWidth: 2,
                                      color: AppColors.primary,
                                    ),
                                  );
                                },
                                errorBuilder: (context, error, stackTrace) {
                                  return Icon(
                                    Icons.restaurant,
                                    color: Colors.grey[400],
                                    size: 30,
                                  );
                                },
                              )
                              : Icon(
                                Icons.restaurant,
                                color: Colors.grey[400],
                                size: 30,
                              ),
                    ),
                  ),
                ),

                const SizedBox(width: 16),

                // معلومات المنتج
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                          color:
                              isCompletelyUnavailable
                                  ? Colors.grey
                                  : Colors.black87,
                        ),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      if (product.description.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          product.description,
                          style: TextStyle(
                            fontSize: 13,
                            color:
                                isCompletelyUnavailable
                                    ? Colors.grey
                                    : Colors.grey[600],
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Text(
                            formatIqd(product.price, arabic: true),
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color:
                                  isCompletelyUnavailable
                                      ? Colors.grey
                                      : AppColors.primary,
                            ),
                          ),
                          const Spacer(),
                          if (!isCompletelyUnavailable)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(
                                Icons.add,
                                color: AppColors.primary,
                                size: 16,
                              ),
                            )
                          else
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.grey.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                'غير متاح',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Colors.grey[600],
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // عرض اقتراحات البحث
  Widget _buildSearchSuggestions() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.all(40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Icons.search, size: 48, color: Colors.grey),
            SizedBox(height: 16),
            Text(
              'ابحث عن طبق أو مشروب',
              style: TextStyle(
                fontSize: 16,
                color: Colors.grey,
                fontWeight: FontWeight.w500,
              ),
            ),
            SizedBox(height: 8),
            Text(
              'اكتب اسم الطبق أو المكون للعثور على ما تريد',
              style: TextStyle(fontSize: 14, color: Colors.grey),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  // عرض عدم وجود نتائج
  Widget _buildEmptySearchResults() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(40),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: Colors.grey[100],
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.search_off, size: 48, color: Colors.grey[400]),
            ),
            const SizedBox(height: 20),
            const Text(
              'لم نجد أي نتائج',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: Colors.black87,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'جرب البحث بكلمات مختلفة أو تصفح القائمة',
              style: TextStyle(fontSize: 14, color: Colors.grey[600]),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}

/// Delegate للشريط اللاصق (بحث + تبويبات الفئات) في صفحة المطعم
class _StickyMenuHeaderDelegate extends SliverPersistentHeaderDelegate {
  final double height;
  final Widget child;

  _StickyMenuHeaderDelegate({required this.height, required this.child});

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return child;
  }

  @override
  bool shouldRebuild(_StickyMenuHeaderDelegate oldDelegate) {
    return oldDelegate.height != height || oldDelegate.child != child;
  }
}
