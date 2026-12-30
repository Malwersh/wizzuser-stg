import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

enum RecommendationAction { impression, click, cartAdd, cartRemove }

class RecommendationPlacement {
  const RecommendationPlacement({
    required this.requestId,
    required this.branchId,
    required this.sectionId,
    required this.productId,
    required this.rank,
    required this.policyVersion,
    required this.rankingVersion,
  });

  final String requestId, branchId, sectionId, productId;
  final int rank, policyVersion, rankingVersion;

  (String, String, String, String) get identity => (
    requestId,
    branchId,
    sectionId,
    productId,
  );
}

class RecommendationEvent {
  const RecommendationEvent(this.action, this.placement, this.occurredAt);
  final RecommendationAction action;
  final RecommendationPlacement placement;
  final DateTime occurredAt;
}

/// A single sampler for the store and the optional all-items sheet.
class RecommendationExposureTracker with WidgetsBindingObserver {
  RecommendationExposureTracker(this.emit);
  final ValueChanged<RecommendationEvent> emit;
  final _entries = <BuildContext, _Exposure>{};
  final _impressions = <(String, String, String, String)>{};
  Timer? _sampler;
  int _lastTick = 0;
  bool _disposed = false;

  void register(BuildContext context, RecommendationPlacement placement) {
    if (_disposed) return;
    final old = _entries[context];
    if (old?.placement.identity == placement.identity) return;
    _entries[context] = _Exposure(placement);
    if (_sampler == null) {
      WidgetsBinding.instance.addObserver(this);
      _lastTick = 0;
      _sampler = Timer.periodic(const Duration(milliseconds: 200), _sample);
    }
  }

  void unregister(BuildContext context) {
    _entries.remove(context);
    if (_entries.isEmpty) _stop();
  }

  void click(RecommendationPlacement placement) {
    if (_disposed) return;
    emit(
      RecommendationEvent(
        RecommendationAction.click,
        placement,
        DateTime.now().toUtc(),
      ),
    );
  }

  void _sample(Timer timer) {
    if (timer.tick - _lastTick != 1) {
      for (final entry in _entries.values) {
        entry.visibleSamples = 0;
      }
    }
    _lastTick = timer.tick;
    final pending = <RecommendationPlacement>[];
    for (final element in _entries.entries) {
      final entry = element.value;
      if (_impressions.contains(entry.placement.identity)) continue;
      entry.visibleSamples =
          _visible(element.key) ? entry.visibleSamples + 1 : 0;
      // Six boundary samples at 200 ms establish one elapsed second.
      if (entry.visibleSamples < 6) continue;
      _impressions.add(entry.placement.identity);
      pending.add(entry.placement);
    }
    final now = DateTime.now().toUtc();
    for (final placement in pending) {
      emit(
        RecommendationEvent(RecommendationAction.impression, placement, now),
      );
    }
  }

  bool _visible(BuildContext context) {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed)
      return false;
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false)
      return false;
    final object = context.findRenderObject();
    if (object is! RenderBox || !object.attached || !object.hasSize)
      return false;
    final view = View.of(context);
    final viewport = Offset.zero & (view.physicalSize / view.devicePixelRatio);
    final bounds = MatrixUtils.transformRect(
      object.getTransformTo(null),
      Offset.zero & object.size,
    );
    if (bounds.isEmpty || !bounds.isFinite) return false;
    var visible = bounds.intersect(viewport);
    RenderObject child = object;
    var parent = child.parent;
    while (parent != null && !visible.isEmpty) {
      if (parent is RenderOffstage && parent.offstage) return false;
      if (parent is RenderOpacity && parent.opacity == 0) return false;
      final clip = parent.describeApproximatePaintClip(child);
      if (clip != null) {
        visible = visible.intersect(
          MatrixUtils.transformRect(parent.getTransformTo(null), clip),
        );
      }
      child = parent;
      parent = child.parent;
    }
    return !visible.isEmpty &&
        visible.width * visible.height >= bounds.width * bounds.height * .5;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    for (final entry in _entries.values) {
      entry.visibleSamples = 0;
    }
  }

  void _stop() {
    if (_sampler == null) return;
    _sampler?.cancel();
    _sampler = null;
    WidgetsBinding.instance.removeObserver(this);
  }

  void dispose() {
    _disposed = true;
    _stop();
    _entries.clear();
    _impressions.clear();
  }
}

class _Exposure {
  _Exposure(this.placement);
  final RecommendationPlacement placement;
  int visibleSamples = 0;
}

class RecommendationExposure extends StatefulWidget {
  const RecommendationExposure({
    super.key,
    required this.tracker,
    required this.placement,
    required this.child,
  });

  final RecommendationExposureTracker tracker;
  final RecommendationPlacement placement;
  final Widget child;

  @override
  State<RecommendationExposure> createState() => _RecommendationExposureState();
}

class _RecommendationExposureState extends State<RecommendationExposure> {
  @override
  void initState() {
    super.initState();
    widget.tracker.register(context, widget.placement);
  }

  @override
  void didUpdateWidget(RecommendationExposure oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tracker != widget.tracker)
      oldWidget.tracker.unregister(context);
    widget.tracker.register(context, widget.placement);
  }

  @override
  void dispose() {
    widget.tracker.unregister(context);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
