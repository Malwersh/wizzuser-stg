import '../utils/readable_colors.dart';
import '../services/device_location_hint.dart';
import '../widgets/location_picker_screen.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import '../models/browsing_location.dart';
import '../services/browsing_location_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'dart:async';

import '../constants/app_colors.dart';
import '../models/delivery_address.dart';
import '../services/delivery_address_manager.dart';
import '../services/guest_cache_service.dart';
import '../services/address_service.dart';
import '../services/region_resolver_service.dart';
import '../services/google_places_service.dart';
import 'home_screen.dart';
import '../widgets/active_region_tree.dart';
import '../services/active_region_catalog.dart';

/// شاشة بوابة العنوان - Address Gate Screen
///
/// الغرض: منع الوصول إلى HomeScreen بدون عنوان توصيل نشط
/// مشابهة لشاشة DoorDash لاختيار العنوان
class AddressGateScreen extends StatefulWidget {
  final bool isGuest;
  final bool showBackButton;
  final ActiveRegionCatalog? regionCatalog;
  final RegionResolverService? regionResolver;
  final BrowsingLocationService? browsingService;
  final Future<Map<String, dynamic>?> Function(
    BuildContext,
    LatLng?,
    String?,
    String?,
  )?
  pickPoint;

  const AddressGateScreen({
    Key? key,
    required this.isGuest,
    this.showBackButton = false,
    this.regionCatalog,
    this.regionResolver,
    this.browsingService,
    this.pickPoint,
  }) : super(key: key);

  @override
  State<AddressGateScreen> createState() => _AddressGateScreenState();
}

class _AddressGateScreenState extends State<AddressGateScreen> {
  bool _isLoading = false;
  bool _savingSelection = false;
  bool _choosingPoint = false;
  final TextEditingController _searchController = TextEditingController();
  final _places = GooglePlacesService();
  List<PlacePrediction> _searchResults = [];
  List<ActiveRegion> _areaMatches = [];
  int _searchGeneration = 0;
  Timer? _debounce;
  List<DeliveryAddress> _savedAddresses = [];
  String? _searchError; // حالة خطأ البحث
  String? _currentLocationName; // اسم المنطقة الحالية

  @override
  void initState() {
    super.initState();
    _loadSavedAddresses();
    unawaited(DeviceLocationHint.instance.acquire());
  }

  @override
  void didUpdateWidget(covariant AddressGateScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    // إعادة تحميل العناوين عند تحديث الـ widget
    _loadSavedAddresses();
  }

  /// تحميل العناوين المحفوظة (من Cache للضيف أو من Database للمستخدم)
  Future<void> _loadSavedAddresses() async {
    print('🔄 بدء تحميل العناوين المحفوظة...');
    print('   نوع المستخدم: ${widget.isGuest ? "ضيف" : "مسجل"}');

    try {
      if (widget.isGuest) {
        // جلب كل العناوين السابقة للضيف من Cache
        final guestAddresses = await GuestCacheService.getAllGuestAddresses();
        print('📍 تم جلب ${guestAddresses.length} عنوان للضيف من Cache');

        // طباعة تفاصيل كل عنوان
        for (var i = 0; i < guestAddresses.length; i++) {
          print('   ${i + 1}. ${guestAddresses[i].formattedAddress}');
        }

        if (!mounted) return;
        setState(() {
          _savedAddresses = guestAddresses;
        });
      } else {
        // جلب عناوين المستخدم المسجل من Database
        final addressService = context.read<EnhancedAddressService>();
        await addressService.loadAddressesFromAPI();

        // تحويل DetailedAddress إلى DeliveryAddress
        final userAddresses =
            addressService.detailedAddresses.map((detailedAddr) {
              return DeliveryAddress.fromSavedAddress(detailedAddr);
            }).toList();

        print('📍 تم جلب ${userAddresses.length} عنوان للمستخدم من Database');
        if (!mounted) return;
        setState(() {
          _savedAddresses = userAddresses;
        });
      }
    } catch (e) {
      print('❌ خطأ في تحميل العناوين المحفوظة: $e');
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    _places.dispose();
    _debounce?.cancel();
    super.dispose();
  }

  void _scheduleSearch(String value) {
    _debounce?.cancel();
    final generation = ++_searchGeneration;
    final query = value.trim();
    setState(() {
      _searchError = null;
      _searchResults = [];
      _areaMatches = [];
    });
    if (query.length < 3) return;
    _debounce = Timer(
      const Duration(milliseconds: 500),
      () => _searchAddress(query, generation),
    );
  }

  Future<void> _searchAddress(String query, int generation) async {
    List<PlacePrediction> places = [];
    List<ActiveRegion> areas = [];
    var providerFailed = false;
    try {
      places = await _places.searchPlaces(query: query);
    } catch (_) {
      providerFailed = true;
    }
    if (!mounted || generation != _searchGeneration) return;
    if (places.isEmpty) {
      try {
        final catalog = widget.regionCatalog ?? ActiveRegionCatalog();
        final published = await catalog.load();
        final words = _searchWords(query);
        if (words.isNotEmpty) {
          areas =
              published.where((region) {
                if (region.level != 3) return false;
                final labels = _searchWords(
                  [
                    region.name,
                    region.district,
                    region.city,
                  ].whereType<String>().join(' '),
                );
                return words.every(
                  (word) => labels.any((label) => label.contains(word)),
                );
              }).toList();
        }
      } catch (_) {
        // The place result remains usable if the area list cannot be loaded.
      }
    }
    if (!mounted || generation != _searchGeneration) return;
    setState(() {
      _searchResults = places;
      _areaMatches = areas;
      _searchError =
          providerFailed && areas.isEmpty
              ? 'تعذر البحث عن العنوان. يمكنك اختيار المنطقة أو تحديد موقعك على الخريطة.'
              : null;
    });
  }

  List<String> _searchWords(String value) {
    return value
        .toLowerCase()
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll(RegExp(r'[ً-ْـ]'), '')
        .split(RegExp(r'[\s،,]+'))
        .where(
          (word) =>
              word.isNotEmpty &&
              !const ['حي', 'قضاء', 'ناحية', 'محافظة', 'مركز'].contains(word),
        )
        .toList();
  }

  Future<void> _handleSearchResultTap(PlacePrediction result) async {
    if (_isLoading) return;
    setState(() => _isLoading = true);
    try {
      final details = await _places.getPlaceDetails(placeId: result.placeId);
      if (!mounted) return;
      await _createAddressFromDetails({
        'formattedAddress': details.formattedAddress,
        'latitude': details.latitude,
        'longitude': details.longitude,
        'name': details.name,
      }, null);
    } catch (_) {
      if (mounted)
        _showErrorSnackBar(
          'تعذر العثور على الموقع. اختر المنطقة أو حدد الموقع على الخريطة.',
        );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// إنشاء عنوان من التفاصيل
  Future<void> _createAddressFromDetails(
    Map<String, dynamic> addressData,
    String? regionId,
  ) async {
    const city = '';
    final formattedAddress = addressData['formattedAddress'] as String;

    final deliveryAddress = DeliveryAddress(
      label: addressData['name'] ?? 'العنوان المحدد',
      formattedAddress: formattedAddress,
      latitude: addressData['latitude'],
      longitude: addressData['longitude'],
      regionId: regionId,
      city: city,
      source: AddressSource.manual,
      isDefault: true,
      timestamp: DateTime.now(),
    );

    await _choosePoint(deliveryAddress, source: 'search');
  }

  /// استخدام الموقع الحالي (GPS)
  Future<void> _useCurrentLocation() async {
    setState(() => _isLoading = true);

    try {
      final hint = await DeviceLocationHint.instance.acquire(
        requestPermission: true,
      );
      if (!mounted) return;
      if (hint == null) {
        _showErrorSnackBar(
          'تعذر تحديد موقع دقيق. ابحث عن العنوان أو اختر منطقتك وحدد النقطة على الخريطة.',
        );
        return;
      }
      print('📍 الموقع: ${hint.latitude}, ${hint.longitude}');

      final deliveryAddress = DeliveryAddress(
        label: 'موقعي الحالي',
        formattedAddress: 'الموقع الحالي',
        latitude: hint.latitude,
        longitude: hint.longitude,
        city: '',
        source: AddressSource.gps,
      );

      // 6. حفظ العنوان
      await _saveAndProceed(deliveryAddress);
    } catch (e) {
      print('خطأ في الحصول على الموقع: $e');
      _showErrorSnackBar(
        e is RegionResolutionException
            ? e.toString()
            : 'فشل تحديد موقعك الحالي',
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// حفظ العنوان والانتقال إلى HomeScreen
  Future<void> _saveAndProceed(DeliveryAddress address) async {
    if (_savingSelection) return;
    _savingSelection = true;
    var chooseBoundary = false;
    try {
      final result = await RegionResolverService().resolvePoint(
        lat: address.latitude,
        lng: address.longitude,
        preferredRegionId: address.regionId,
        throwOnFailure: true,
      );
      if (result == null || !result.effective.isDeliveryAvailable) {
        _showRegionNotSupportedDialog();
        return;
      }
      _currentLocationName = result.region.nameAr;
      await (widget.browsingService ?? BrowsingLocationService.instance).select(
        BrowsingLocation(
          regionId: result.region.id,
          regionName: result.region.nameAr,
          source:
              address.source == AddressSource.saved
                  ? 'saved'
                  : address.source == AddressSource.gps
                  ? 'gps'
                  : 'search',
          latitude: address.latitude,
          longitude: address.longitude,
          addressText: address.formattedAddress,
          savedAddressId:
              address.source == AddressSource.saved ? address.addressId : null,
        ),
      );
      if (address.source == AddressSource.saved) {
        await DeliveryAddressManager.instance.setActiveAddress(address);
      } else {
        DeliveryAddressManager.instance.clearActiveSelection();
      }
      _finishSelection();
    } on BoundaryRegionSelectionRequired {
      chooseBoundary = true;
    } catch (_) {
      _showErrorSnackBar('تعذر التحقق من المنطقة. أعد المحاولة.');
    } finally {
      _savingSelection = false;
    }
    if (chooseBoundary && mounted) {
      await _choosePoint(
        address,
        source: address.source == AddressSource.gps ? 'gps' : 'search',
      );
    }
  }

  /// عرض رسالة أن المنطقة غير مخدومة
  void _showRegionNotSupportedDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder:
          (context) => AlertDialog(
            title: Row(
              children: [
                Icon(Icons.error_outline, color: Colors.orange, size: 32),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'منطقة غير مخدومة',
                    style: TextStyle(fontSize: 20),
                  ),
                ),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // عرض اسم المنطقة الحالية
                if (_currentLocationName != null) ...[
                  Container(
                    padding: EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.orange[50],
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: Colors.orange[300]!,
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.location_on,
                          color: Colors.orange[700],
                          size: 22,
                        ),
                        SizedBox(width: 10),
                        Expanded(
                          child: RichText(
                            text: TextSpan(
                              style: TextStyle(
                                fontSize: 15,
                                color: Colors.black87,
                              ),
                              children: [
                                TextSpan(
                                  text: 'أنت في: ',
                                  style: TextStyle(
                                    fontWeight: FontWeight.normal,
                                  ),
                                ),
                                TextSpan(
                                  text: _currentLocationName!,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: Colors.orange[900],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: 16),
                ],
                Text(
                  'عذراً، هذه المنطقة غير مخدومة حالياً.',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                SizedBox(height: 12),
                Container(
                  padding: EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.grey[100],
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    'قد تكون المنطقة ضمن نطاق خدمتنا، لكن لا يوجد مطاعم تخدمها في الوقت الحالي.',
                    style: TextStyle(
                      fontSize: 14,
                      color: Colors.grey[700],
                      height: 1.5,
                    ),
                  ),
                ),
                SizedBox(height: 16),
                Container(
                  padding: EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.blue[50],
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.blue[200]!),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '📍 المناطق المخدومة بشكل مؤكد:',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: Colors.blue[900],
                        ),
                      ),
                      SizedBox(height: 8),
                      Text(
                        'يمكنك تصفح المناطق المفتوحة من قائمة اختيار العنوان.',
                      ),
                    ],
                  ),
                ),
                SizedBox(height: 16),
                Text(
                  'يرجى اختيار عنوان من المناطق المخدومة باستخدام شريط البحث أو تجربة عنوان آخر.',
                  style: TextStyle(fontSize: 14, color: Colors.grey[700]),
                ),
              ],
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                style: ElevatedButton.styleFrom(
                  foregroundColor: readableForeground(AppColors.primary),
                  backgroundColor: AppColors.primary,
                  padding: EdgeInsets.symmetric(horizontal: 32, vertical: 12),
                ),
                child: Text(
                  'حسناً، سأختار عنواناً آخر',
                  style: TextStyle(fontSize: 16),
                ),
              ),
            ],
          ),
    );
  }

  /// عرض رسالة خطأ
  void _showErrorSnackBar(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), backgroundColor: Colors.red),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xfff5f7fb),
      appBar: AppBar(
        title: const Text(
          'اختيار عنوان التوصيل',
          style: TextStyle(fontSize: 19, fontWeight: FontWeight.w600),
        ),
        centerTitle: true,
        elevation: 0,
        scrolledUnderElevation: 0,
        backgroundColor: Colors.white,
        foregroundColor: AppColors.secondaryDark,
        automaticallyImplyLeading: false,
        leading:
            widget.showBackButton
                ? IconButton(
                  tooltip: 'رجوع',
                  onPressed: () => Navigator.maybePop(context),
                  icon: const Icon(
                    Icons.chevron_right,
                    textDirection: TextDirection.ltr,
                  ),
                )
                : null,
      ),
      body: Stack(
        children: [
          Column(
            children: [
              // شريط البحث
              Container(
                padding: EdgeInsets.all(16),
                color: Colors.white,
                child: TextField(
                  controller: _searchController,
                  decoration: InputDecoration(
                    hintText: 'ابحث عن شارع أو معلم قريب',
                    filled: true,
                    fillColor: const Color(0xfff1f4f9),
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 15,
                    ),
                    hintStyle: const TextStyle(
                      fontSize: 14,
                      color: Color(0xff748198),
                    ),
                    prefixIcon: Icon(
                      Icons.search,
                      color: AppColors.secondaryDark,
                    ),
                    suffixIcon:
                        _searchController.text.isNotEmpty
                            ? IconButton(
                              icon: Icon(Icons.clear),
                              onPressed: () {
                                _searchController.clear();
                                _scheduleSearch('');
                              },
                            )
                            : null,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(color: AppColors.secondaryDark),
                    ),
                  ),
                  onChanged: _scheduleSearch,
                ),
              ),

              const SizedBox(height: 4),

              // المحتوى الرئيسي
              Expanded(
                child:
                    _searchError != null
                        ? Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.error_outline,
                                  size: 64,
                                  color: Colors.orange,
                                ),
                                SizedBox(height: 16),
                                Text(
                                  _searchError!,
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w600,
                                    color: Colors.orange[700],
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                                SizedBox(height: 24),
                                Container(
                                  padding: EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: Colors.blue[50],
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    children: [
                                      Icon(
                                        Icons.info_outline,
                                        color: Colors.blue,
                                      ),
                                      SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          'امسح البحث لاختيار موقعك على الخريطة.',
                                          style: TextStyle(
                                            color: Colors.blue[900],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                        : _searchController.text.length > 2 &&
                            _searchResults.isEmpty
                        ? Center(
                          child: Padding(
                            padding: EdgeInsets.all(24),
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Icon(
                                  Icons.search_off,
                                  size: 64,
                                  color: Colors.grey,
                                ),
                                SizedBox(height: 16),
                                Text(
                                  'لا توجد نتائج',
                                  style: TextStyle(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                SizedBox(height: 8),
                                Text(
                                  'جرب البحث باستخدام اسم مكان آخر',
                                  style: TextStyle(color: Colors.grey),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ),
                          ),
                        )
                        : (_searchResults.isNotEmpty || _areaMatches.isNotEmpty)
                        ? _buildSearchResults()
                        : _buildDefaultContent(),
              ),
            ],
          ),

          // مؤشر التحميل
          if (_isLoading)
            Container(
              color: Colors.black45,
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(
                      valueColor: AlwaysStoppedAnimation<Color>(Colors.white),
                    ),
                    SizedBox(height: 16),
                    Text(
                      'جارٍ التحميل...',
                      style: TextStyle(color: Colors.white, fontSize: 16),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// بناء نتائج البحث
  Widget _buildSearchResults() {
    return ListView.separated(
      itemCount: _searchResults.length + _areaMatches.length,
      separatorBuilder: (context, index) => Divider(height: 1),
      itemBuilder: (context, index) {
        if (index >= _searchResults.length) {
          final region = _areaMatches[index - _searchResults.length];
          return ListTile(
            leading: const Icon(Icons.map_outlined),
            title: Text(region.name),
            subtitle: Text(
              [
                region.district,
                region.city,
              ].whereType<String>().toSet().join('، '),
            ),
            onTap: () => _selectRegion(region),
          );
        }
        final result = _searchResults[index];
        return ListTile(
          leading: const Icon(Icons.location_on_outlined),
          title: Text(
            result.mainText,
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          subtitle:
              result.secondaryText.isEmpty ? null : Text(result.secondaryText),
          onTap: () => _handleSearchResultTap(result),
        );
      },
    );
  }

  /// بناء المحتوى الافتراضي
  Widget _buildDefaultContent() {
    return SingleChildScrollView(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // قسم "Explore Nearby"
            SizedBox(height: 4),
            Text(
              'اختر طريقة تحديد العنوان',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w600,
                color: AppColors.secondaryDark,
              ),
            ),
            SizedBox(height: 16),

            _addressMethod(
              icon: Icons.my_location,
              title: 'استخدام موقعي الحالي',
              description: 'نحدد المنطقة حسب موقع جهازك',
              onTap: _isLoading ? null : _useCurrentLocation,
            ),
            const SizedBox(height: 12),
            _addressMethod(
              icon: Icons.map_outlined,
              title: 'اختيار موقعي على الخريطة',
              description: 'ضع الدبوس عند نقطة التوصيل لتحديد منطقتك',
              onTap: _isLoading ? null : _selectPointOnMap,
            ),

            const SizedBox(height: 20),
            const Text(
              'اختيار منطقة',
              style: TextStyle(
                fontSize: 17,
                fontWeight: FontWeight.w600,
                color: Color(0xFF0D2D60),
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'اختر المنطقة، ثم حدّد نقطة التوصيل على الخريطة.',
              style: TextStyle(fontSize: 13, color: Colors.black54),
            ),
            const SizedBox(height: 8),
            Container(
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: const Color(0xFFE1E6EE)),
                borderRadius: BorderRadius.circular(16),
              ),
              clipBehavior: Clip.antiAlias,
              child: Theme(
                data: Theme.of(
                  context,
                ).copyWith(dividerColor: Colors.transparent),
                child: ActiveRegionTree(
                  onSelected: _selectRegion,
                  catalog: widget.regionCatalog,
                ),
              ),
            ),
            // قسم "العناوين المحفوظة"
            if (_savedAddresses.isNotEmpty) ...[
              SizedBox(height: 24),
              Text(
                'العناوين المحفوظة',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  color: AppColors.secondaryDark,
                ),
              ),
              SizedBox(height: 16),

              // قائمة العناوين المحفوظة
              ..._savedAddresses
                  .map((address) => _buildSavedAddressItem(address))
                  .toList(),
            ],

            SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  /// بناء عنصر عنوان محفوظ
  Widget _addressMethod({
    required IconData icon,
    required String title,
    required String description,
    required VoidCallback? onTap,
  }) => InkWell(
    onTap: onTap,
    child: Container(
      padding: EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: const Color(0xffdfe6f0)),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Container(
            padding: EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: const Color(0xffeaf0f8),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: AppColors.secondaryDark, size: 24),
          ),
          SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: AppColors.secondaryDark,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  description,
                  style: TextStyle(
                    fontSize: 13,
                    color: const Color(0xff748198),
                  ),
                ),
              ],
            ),
          ),
          Icon(
            Icons.chevron_left,
            textDirection: TextDirection.ltr,
            color: const Color(0xff8290a7),
          ),
        ],
      ),
    ),
  );

  Future<void> _selectPointOnMap() async {
    try {
      await _choosePoint(null, source: 'region');
    } catch (_) {
      if (mounted) _showErrorSnackBar('تعذر حفظ موقع التوصيل. حاول مرة أخرى.');
    }
  }

  Widget _buildSavedAddressItem(DeliveryAddress address) {
    return Padding(
      padding: EdgeInsets.only(bottom: 12),
      child: InkWell(
        onTap: () => _selectSavedAddress(address),
        child: Container(
          padding: EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            border: Border.all(color: const Color(0xffe1e7f0)),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xffeaf0f8),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.location_on,
                  color: AppColors.secondaryDark,
                  size: 22,
                ),
              ),
              SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      address.label ?? 'عنوان محفوظ',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: AppColors.secondaryDark,
                      ),
                    ),
                    SizedBox(height: 4),
                    Text(
                      address.formattedAddress,
                      style: TextStyle(
                        fontSize: 13,
                        color: const Color(0xff748198),
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_left,
                textDirection: TextDirection.ltr,
                color: const Color(0xff8290a7),
              ),
            ],
          ),
        ),
      ),
    );
  }

  bool _locatingRegionStart = false;

  Future<void> _selectRegion(ActiveRegion region) async {
    if (_savingSelection || _choosingPoint || _locatingRegionStart) return;
    _locatingRegionStart = true;
    final resolver = widget.regionResolver ?? RegionResolverService();
    final selection =
        (widget.browsingService ?? BrowsingLocationService.instance).selection;
    final device = DeviceLocationHint.instance.recent;
    final preferredPoints = <LatLng>[
      if (device != null) device,
      if (selection?.regionId == region.id && selection?.hasPoint == true)
        LatLng(selection!.latitude!, selection.longitude!),
      for (final address in _savedAddresses)
        if (address.regionId == region.id)
          LatLng(address.latitude, address.longitude),
    ];

    Future<LatLng?> verified(LatLng point) async {
      try {
        final match = await resolver.resolvePoint(
          lat: point.latitude,
          lng: point.longitude,
          preferredRegionId: region.id,
          throwOnFailure: true,
        );
        if (match?.region.id == region.id &&
            match?.effective.isDeliveryAvailable == true) {
          return point;
        }
      } catch (_) {
        // A failed lookup cannot establish a valid starting point.
      }
      return null;
    }

    LatLng? initial;
    try {
      for (final point in preferredPoints.toSet()) {
        if (!mounted) return;
        initial = await verified(point);
        if (initial != null) break;
      }
      final bounds = region.bounds;
      final south = bounds?['south'], north = bounds?['north'];
      final west = bounds?['west'], east = bounds?['east'];
      if (mounted && initial == null &&
          south is num && north is num && west is num && east is num) {
        LatLng candidate(double y, double x) => LatLng(
              south + (north - south) * y,
              west + (east - west) * x,
            );
        initial = await verified(candidate(.5, .5));
        if (mounted && initial == null) {
          final alternatives = await Future.wait([
            for (final y in [.25, .5, .75])
              for (final x in [.25, .5, .75])
                if (x != .5 || y != .5) verified(candidate(y, x)),
          ]);
          for (final point in alternatives) {
            if (point != null) {
              initial = point;
              break;
            }
          }
        }
      }
    } finally {
      _locatingRegionStart = false;
    }
    if (!mounted) return;
    if (initial == null) {
      _showErrorSnackBar(
        'تعذّر إيجاد نقطة بداية داخل المنطقة. أعد المحاولة أو اختر موقعك على الخريطة.',
      );
      return;
    }
    await _choosePoint(null, source: 'region', region: region, initial: initial);
  }

  Future<void> _choosePoint(
    DeliveryAddress? address, {
    required String source,
    ActiveRegion? region,
    LatLng? initial,
  }) async {
    if (_savingSelection || _choosingPoint || !mounted) return;
    _choosingPoint = true;
    try {
      final position =
          initial ??
          (address == null
              ? null
              : LatLng(address.latitude, address.longitude));
      LatLngBounds? viewport;
      final bounds = region?.bounds;
      if (position == null && bounds != null) {
        final south = bounds['south'],
            north = bounds['north'],
            west = bounds['west'],
            east = bounds['east'];
        if (south is num && north is num && west is num && east is num)
          viewport = LatLngBounds(
            southwest: LatLng(south.toDouble(), west.toDouble()),
            northeast: LatLng(north.toDouble(), east.toDouble()),
          );
      }
      final result =
          widget.pickPoint != null
              ? await widget.pickPoint!(
                context,
                position,
                region?.name,
                region?.id,
              )
              : await Navigator.push<Map<String, dynamic>>(
                context,
                MaterialPageRoute(
                  builder:
                      (_) => LocationPickerScreen(
                        initialPosition: position,
                        initialViewport: viewport,
                        initialAddress: region?.name ?? 'حدد نقطة التوصيل',
                        requiredRegionId: region?.id,
                        requirePinSelection: true,
                      ),
                ),
              );
      if (!mounted || result == null) return;
      final point = result['position'] as LatLng;
      final resolved = result['region'] as RegionResolveResult;
      if (!resolved.effective.isDeliveryAvailable ||
          (region != null && resolved.region.id != region.id))
        return;
      await (widget.browsingService ?? BrowsingLocationService.instance).select(
        BrowsingLocation(
          regionId: resolved.region.id,
          regionName: resolved.region.nameAr,
          source: source,
          latitude: point.latitude,
          longitude: point.longitude,
          addressText:
              source == 'search'
                  ? address?.formattedAddress
                  : resolved.region.nameAr,
        ),
      );
      DeliveryAddressManager.instance.clearActiveSelection();
      _finishSelection();
    } finally {
      _choosingPoint = false;
    }
  }

  void _finishSelection() {
    if (!mounted) return;
    if (widget.showBackButton) {
      Navigator.pop(context, true);
    } else {
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => const HomeScreen()),
      );
    }
  }

  /// اختيار عنوان محفوظ
  Future<void> _selectSavedAddress(DeliveryAddress address) async {
    setState(() => _isLoading = true);

    try {
      await _saveAndProceed(address);
    } catch (e) {
      print('خطأ في اختيار العنوان المحفوظ: $e');
      _showErrorSnackBar(
        e is RegionResolutionException ? e.toString() : 'فشل تحديد العنوان',
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }
}
