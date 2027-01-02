import '../widgets/startup/wizz_splash_motion.dart';
import '../services/saved_address_selection_319.dart';
import '../services/device_location_hint.dart';
import '../services/browsing_location_service.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/app_state_provider.dart';
import 'home_screen.dart';
import 'intro_screen.dart';
import 'address_gate_screen.dart';
import '../services/delivery_address_manager.dart';
import '../services/guest_cache_service.dart';
import '../services/address_service.dart';
import '../services/push_notifications_service.dart';
import '../services/session_service.dart';
import '../services/websocket_service.dart';
import 'dart:developer' as developer;

/// شاشة البداية - تقوم بتهيئة التطبيق والتحقق من الجلسة
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  AppStateProvider? _observedState;
  bool _hasNavigated = false; // تجنب التنقل المتعدد

  @override
  void initState() {
    super.initState();
    DeviceLocationHint.instance.acquire();

    // تأجيل التهيئة لتجنب setState أثناء البناء
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _initializeAndNavigate();

      // إضافة مراقب لحالة الجلسة للتفاعل مع تغييرات login/logout
      _setupSessionStateListener();
    });
  }

  void _setupSessionStateListener() {
    // مراقبة تغييرات حالة الجلسة
    final appStateProvider = Provider.of<AppStateProvider>(
      context,
      listen: false,
    );
    _observedState = appStateProvider;
    appStateProvider.addListener(_onAppStateChanged);
  }

  void _onAppStateChanged() {
    if (_hasNavigated) return; // تجنب التنقل المتعدد

    final appStateProvider = Provider.of<AppStateProvider>(
      context,
      listen: false,
    );
    developer.log(
      '🔄 SplashScreen: App state changed - isLoggedIn: ${appStateProvider.isLoggedIn}, isGuest: ${appStateProvider.isGuest}',
    );

    // إذا تم تسجيل الدخول بنجاح، انتقل عبر فحص العنوان (مع التحميل التلقائي للعنوان الافتراضي)
    if (appStateProvider.isLoggedIn && mounted) {
      _hasNavigated = true;
      developer.log(
        '✅ User logged in - navigating with address check from splash',
      );
      _navigateWithAddressCheck(isGuest: false);
    }
  }

  @override
  void dispose() {
    _observedState?.removeListener(_onAppStateChanged);
    super.dispose();
  }

  Future<void> _initializeAndNavigate() async {
    try {
      // تهيئة مزود حالة التطبيق
      final appStateProvider = Provider.of<AppStateProvider>(
        context,
        listen: false,
      );

      developer.log('🚀 بدء تهيئة شاشة البداية');

      // ✅ تهيئة الخدمات بالتوازي لتسريع التحميل
      await Future.wait([
        SessionService.instance.initialize(),
        PushNotificationsService.initialize(
          onNotificationTap: (message) async {
            await PushNotificationsService.stashPendingTabFromTap(message);
            await PushNotificationsService.stashOrderFromTap(message);
          },
        ).timeout(
          const Duration(seconds: 8),
          onTimeout: () {
            developer.log(
              'Notification setup is still pending; continuing app startup.',
            );
          },
        ),
        appStateProvider.initializeApp(),
      ]);

      // 🌐 تهيئة WebSocket (بدون حجب)
      WebSocketService.instance.enableReconnection();

      if (!mounted) return;

      // التحقق من حالة التطبيق والتنقل المناسب
      await _navigateToNextScreen(appStateProvider);
    } catch (e) {
      developer.log('❌ خطأ في تهيئة شاشة البداية: $e');

      if (mounted) {
        // في حالة الخطأ، انتقل لشاشة المقدمة
        _navigateToIntro();
      }
    }
  }

  Future<void> _navigateToNextScreen(AppStateProvider appStateProvider) async {
    // تجنب التنقل المزدوج إذا سبق أن تنقّل مستمع حالة الجلسة
    if (_hasNavigated) {
      developer.log('ℹ️ تم التنقل بالفعل عبر مستمع حالة الجلسة - تخطي');
      return;
    }
    try {
      // تحديد الشاشة التالية بناءً على حالة المستخدم
      if (appStateProvider.isLoggedIn) {
        developer.log('✅ المستخدم مسجل الدخول - التحقق من العنوان...');
        _hasNavigated = true;
        await _navigateWithAddressCheck(isGuest: false);
      } else if (appStateProvider.isGuest) {
        developer.log('✅ المستخدم ضيف - التحقق من العنوان المحفوظ...');
        _hasNavigated = true;
        await _navigateWithAddressCheck(isGuest: true);
      } else {
        developer.log('ℹ️ مستخدم جديد - التنقل لشاشة المقدمة');
        _hasNavigated = true;
        _navigateToIntro();
      }
    } catch (e) {
      developer.log('❌ خطأ في تحديد الشاشة التالية: $e');
      _hasNavigated = true;
      _navigateToIntro();
    }
  }

  /// ✅ التحقق من العنوان قبل التنقل للشاشة الرئيسية
  Future<void> _navigateWithAddressCheck({required bool isGuest}) async {
    try {
      await BrowsingLocationService.instance.restore();
      if (!mounted) return;
      final restored = BrowsingLocationService.instance.selection;
      if (restored != null) {
        if (!isGuest && restored.source == 'saved') {
          await context.read<EnhancedAddressService>().fetchAddresses();
        }
        if (BrowsingLocationService.instance.selection != null) {
          _navigateToHome();
          return;
        }
      }
      final addressManager = DeliveryAddressManager.instance;

      if (isGuest) {
        // للضيوف: التحقق من الـ cache المحلي
        final hasGuestAddress = await GuestCacheService.hasGuestAddress();

        if (hasGuestAddress) {
          final address = await GuestCacheService.getGuestAddress();
          if (address != null) {
            developer.log('📍 تم تحميل عنوان الضيف من الـ cache');
            await addressManager.setActiveAddress(address);
            _navigateToHome();
            return;
          }
        }

        developer.log('⚠️ لا يوجد عنوان محفوظ للضيف - التوجيه لاختيار العنوان');
        _navigateToAddressGate(isGuest: true);
      } else {
        // للمستخدمين المسجلين: التحقق من العنوان النشط
        final hasAddress = await addressManager.hasActiveAddress();

        if (hasAddress) {
          developer.log('📍 يوجد عنوان نشط - التنقل للشاشة الرئيسية');
          _navigateToHome();
        } else {
          // 🆕 محاولة تحميل العنوان الافتراضي المحفوظ تلقائياً قبل التوجيه لاختيار العنوان
          final autoLoaded = await _tryAutoLoadDefaultAddress(addressManager);
          if (autoLoaded) {
            developer.log(
              '✅ تم تحميل العنوان الافتراضي تلقائياً - التنقل للشاشة الرئيسية',
            );
            _navigateToHome();
          } else {
            developer.log(
              '⚠️ لا يوجد عنوان افتراضي محفوظ - التوجيه لاختيار العنوان',
            );
            _navigateToAddressGate(isGuest: false);
          }
        }
      }
    } catch (e) {
      developer.log('❌ خطأ في التحقق من العنوان: $e');
      // في حالة الخطأ، اطلب من المستخدم اختيار العنوان
      _navigateToAddressGate(isGuest: isGuest);
    }
  }

  /// 🆕 محاولة تحميل العنوان الافتراضي المحفوظ للمستخدم المسجل وتعيينه نشطاً تلقائياً
  /// يُستخدم عند كل إقلاع حتى لا يضطر المستخدم لاختيار العنوان يدوياً في كل مرة.
  /// يُرجع true إذا نجح تعيين عنوان افتراضي صالح (له regionId وإحداثيات).
  Future<bool> _tryAutoLoadDefaultAddress(
    DeliveryAddressManager addressManager,
  ) async {
    try {
      final service = context.read<EnhancedAddressService>();
      await service.fetchAddresses();
      final address = service.defaultAddress;
      if (address == null) return false;
      await SavedAddressSelection319.activate(address);
      return true;
    } catch (_) {
      return false;
    }
  }

  void _navigateToHome() {
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            const HomeScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
        transitionDuration: const Duration(milliseconds: 500),
      ),
    );
  }

  void _navigateToIntro() {
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            const IntroScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
        transitionDuration: const Duration(milliseconds: 500),
      ),
    );
  }

  void _navigateToAddressGate({required bool isGuest}) {
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            AddressGateScreen(isGuest: isGuest, showBackButton: false),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
        transitionDuration: const Duration(milliseconds: 500),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: WizzSplashMotion.background,
    body: WizzSplashMotion(
      loadingLabel: Localizations.localeOf(context).languageCode == 'ar'
          ? 'جارٍ التحميل…'
          : 'Loading…',
    ),
  );
}
