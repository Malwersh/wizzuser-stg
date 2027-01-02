import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Presentation only. Existing bootstrap owns authentication, startup, retry
/// and navigation. No startup action or artificial delay is created here.
class WizzSplashMotion extends StatefulWidget {
  const WizzSplashMotion({
    super.key,
    required this.loadingLabel,
    this.progress,
    this.showLoading = true,
    this.assetDirectory = 'assets/wizz_splash_v12',
  });
  static const background = Color(0xFFFDC500);
  static const foreground = Color(0xFF00296B);

  final String loadingLabel;

  /// Null indicates indeterminate loading. Supply only verified real progress.
  final double? progress;
  final bool showLoading;
  final String assetDirectory;

  @override
  State<WizzSplashMotion> createState() => _WizzSplashMotionState();
}

class _WizzSplashMotionState extends State<WizzSplashMotion>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5767),
  );
  final _images = <String, ui.Image>{};
  final _lastUse = <String, int>{};
  final _loopOpeningImages = <String>{};
  static const _firstElementFrame = 13;
  static const _frameCount = 173;
  List<dynamic>? _frames;
  bool _static = false;
  bool _tickerEnabled = true;
  bool _foreground = true;
  bool _loadingAssets = false;
  bool _failed = false;
  static const _decodeAhead = 24;
  int _readyThrough = -1;
  Completer<void>? _decodeWindow;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    _clock.addListener(_advance);
    _clock.addStatusListener((status) {
      if (status == AnimationStatus.completed) _wakeDecoder();
    });
  }

  int get _frameIndex =>
      math.min(_frameCount - 1, (_clock.value * _frameCount).floor());

  void _wakeDecoder() {
    final waiting = _decodeWindow;
    _decodeWindow = null;
    waiting?.complete();
  }

  void _advance() {
    if (_readyThrough < _frameIndex + _decodeAhead) _wakeDecoder();
    if (_frameIndex > _readyThrough && _readyThrough >= 0) {
      _clock.stop();
      _clock.value = (_readyThrough + .5) / _frameCount;
    }
    _images.removeWhere((key, image) {
      if (_lastUse[key]! >= _frameIndex || _loopOpeningImages.contains(key)) {
        return false;
      }
      image.dispose();
      return true;
    });
  }

  Future<void> _prepare(double density) async {
    try {
      final raw = await rootBundle.loadString(
        '${widget.assetDirectory}/motion.json',
      );
      if (!mounted) return;
      final json = jsonDecode(raw) as Map<String, dynamic>;
      final sourceFrames = json['frames'] as List<dynamic>;
      if (json['fps'] != 30 ||
          json['durationMs'] != 7600 ||
          sourceFrames.length != 228) {
        throw const FormatException('Invalid Wizz V12 animation');
      }
      // Drop the static portion of the intro and retain the original logo fade.
      final frames = [...sourceFrames.take(5), ...sourceFrames.skip(60)];
      for (final frame in frames.skip(_firstElementFrame).take(10)) {
        for (final item in frame as List<dynamic>) {
          _loopOpeningImages.add(item[0] as String);
        }
      }
      final sizes = <String, double>{};
      for (var i = 0; i < frames.length; i++) {
        for (final item in frames[i] as List<dynamic>) {
          final key = item[0] as String;
          final size = math.max(item[3] as num, item[4] as num).toDouble();
          sizes[key] = math.max(sizes[key] ?? 0, size);
          _lastUse[key] = i;
        }
      }
      var firstFrame = 0;
      while (mounted) {
        for (var i = firstFrame; i < frames.length && mounted; i++) {
          // Keep only the current scene and a short buffer ahead of playback.
          while (mounted &&
              (_static ||
                  !_foreground ||
                  !_tickerEnabled ||
                  i > _frameIndex + _decodeAhead)) {
            _decodeWindow = Completer<void>();
            await _decodeWindow!.future;
          }
          if (!mounted) return;
          for (final item in frames[i] as List<dynamic>) {
            final key = item[0] as String;
            if (_images.containsKey(key)) continue;
            final data = await rootBundle.load(
              '${widget.assetDirectory}/assets/$key.png',
            );
            if (!mounted) return;
            final buffer = await ui.ImmutableBuffer.fromUint8List(
              data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
            );
            try {
              final descriptor = await ui.ImageDescriptor.encoded(buffer);
              try {
                if (!mounted) return;
                final pixels = math.max(1, (sizes[key]! * density).ceil());
                final ratio = math.min(
                  1.0,
                  pixels / math.max(descriptor.width, descriptor.height),
                );
                final codec = await descriptor.instantiateCodec(
                  targetWidth: math.max(1, (descriptor.width * ratio).round()),
                  targetHeight: math.max(
                    1,
                    (descriptor.height * ratio).round(),
                  ),
                );
                try {
                  final image = (await codec.getNextFrame()).image;
                  if (!mounted) {
                    image.dispose();
                    return;
                  }
                  _images[key] = image;
                } finally {
                  codec.dispose();
                }
              } finally {
                descriptor.dispose();
              }
            } finally {
              buffer.dispose();
            }
          }
          _readyThrough = i;
          if (_frames == null && mounted) setState(() => _frames = frames);
          _syncPlayback();
        }
        while (mounted && (!_clock.isCompleted || !_canPlay)) {
          _decodeWindow = Completer<void>();
          await _decodeWindow!.future;
        }
        if (!mounted) return;

        // Each repeat starts at the first product, without replaying the logo.
        firstFrame = _firstElementFrame;
        _readyThrough = firstFrame + 9;
        _clock.value = (firstFrame + .01) / _frameCount;
      }
    } catch (error) {
      if (!mounted) return;
      debugPrint('Wizz splash V12 assets unavailable: ${error.runtimeType}');
      _clock.stop();
      setState(() => _failed = true);
    }
  }

  bool get _canPlay => !_static && _foreground && _tickerEnabled && !_failed;

  void _syncPlayback() {
    if (_canPlay) {
      _wakeDecoder();
    }
    if (!_canPlay) {
      _clock.stop();
    } else if (_frames != null &&
        !_clock.isAnimating &&
        !_clock.isCompleted &&
        (_frameIndex < _readyThrough || _readyThrough == _frameCount - 1)) {
      _clock.forward();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final media = MediaQuery.of(context);
    _static = media.disableAnimations || media.accessibleNavigation;
    _tickerEnabled = TickerMode.of(context);
    if (!_static && !_loadingAssets) {
      _loadingAssets = true;
      _prepare(math.min(media.devicePixelRatio, 2.5));
    }
    _syncPlayback();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _syncPlayback();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _wakeDecoder();
    _clock.dispose();
    for (final image in _images.values) {
      image.dispose();
    }
    super.dispose();
  }

  Widget _fallback(double stage) => Semantics(
    label: 'Wizz',
    image: true,
    child: SizedBox(
      width: stage * 160 / 300,
      child: Image.asset(
        '${widget.assetDirectory}/assets/logo.png',
        fit: BoxFit.contain,
        color: WizzSplashMotion.foreground,
        colorBlendMode: BlendMode.srcIn,
        errorBuilder:
            (_, __, ___) => const Text(
              'Wizz',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: WizzSplashMotion.foreground,
                fontSize: 30,
                fontWeight: FontWeight.bold,
              ),
            ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: WizzSplashMotion.background,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final h = constraints.maxHeight;
          final stage = math.min(math.min(w, h) * .68, 300.0);
          final images = _images;
          final frames = _frames;
          final animate = !_static && !_failed && frames != null;
          final value = widget.progress;
          final realProgress =
              value == null || !value.isFinite
                  ? null
                  : value.clamp(0.0, 1.0).toDouble();
          return Stack(
            fit: StackFit.expand,
            children: [
              Positioned.fill(
                child:
                    animate
                        ? RepaintBoundary(
                          child: CustomPaint(
                            painter: _WizzPainter(_clock, frames, images),
                          ),
                        )
                        : Align(
                          alignment: const Alignment(0, -.04),
                          child: _fallback(stage),
                        ),
              ),
              if (widget.showLoading)
                Align(
                  alignment: Alignment.bottomCenter,
                  child: SafeArea(
                    top: false,
                    left: true,
                    right: true,
                    minimum: EdgeInsets.fromLTRB(16, 0, 16, h < 420 ? 10 : 24),
                    child: Padding(
                      padding: EdgeInsets.only(bottom: h < 420 ? 4 : 16),
                      child: SizedBox(
                        width: math.min(w * .72, 320.0),
                        child: Semantics(
                          label: widget.loadingLabel,
                          liveRegion: false,
                          container: true,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                widget.loadingLabel,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 14,
                                  height: 1.4,
                                  color: WizzSplashMotion.foreground,
                                ),
                              ),
                              const SizedBox(height: 12),
                              if (!_static || realProgress != null)
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: realProgress,
                                    minHeight: 4,
                                    backgroundColor: const Color(0x3300296B),
                                    valueColor:
                                        const AlwaysStoppedAnimation<Color>(
                                          WizzSplashMotion.foreground,
                                        ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _WizzPainter extends CustomPainter {
  _WizzPainter(this.clock, this.frames, this.images) : super(repaint: clock);
  final Animation<double> clock;
  final List<dynamic> frames;
  final Map<String, ui.Image> images;
  // Map the white faces to brand navy and preserve visible differences
  // between the shaded panels and the details on the products.
  static final ui.Paint _paint =
      ui.Paint()
        ..filterQuality = FilterQuality.medium
        ..colorFilter = const ColorFilter.matrix([
          -.32,
          0,
          0,
          0,
          81.6,
          0,
          -.29,
          0,
          0,
          114.95,
          0,
          0,
          -.18,
          0,
          152.9,
          0,
          0,
          0,
          1,
          0,
        ]);

  @override
  void paint(Canvas canvas, Size size) {
    final idx = math.min(
      frames.length - 1,
      (clock.value * frames.length).floor(),
    );
    final scale =
        math.min(math.min(size.width, size.height) * .68, 300.0) / 300;
    for (final raw in frames[idx] as List<dynamic>) {
      final item = raw as List<dynamic>;
      final image = images[item[0] as String];
      if (image == null) continue;
      final x = (item[1] as num).toDouble() * scale;
      final y = (item[2] as num).toDouble() * scale;
      final w = (item[3] as num).toDouble() * scale;
      final h = (item[4] as num).toDouble() * scale;
      final angle = (item[5] as num).toDouble() * math.pi / 180;
      final alpha = (item[6] as num).toDouble();
      canvas.save();
      canvas.translate(size.width / 2 + x, size.height * .48 + y);
      canvas.rotate(angle);
      _paint.color = Color.fromARGB(
        (alpha * 255).round().clamp(0, 255).toInt(),
        255,
        255,
        255,
      );
      canvas.drawImageRect(
        image,
        Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
        Rect.fromCenter(center: Offset.zero, width: w, height: h),
        _paint,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _WizzPainter oldDelegate) =>
      oldDelegate.clock != clock ||
      oldDelegate.frames != frames ||
      oldDelegate.images != images;
}
