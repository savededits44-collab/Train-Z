import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

/// Shared Apple-inspired spring-deceleration curve (fast launch, silky settle).
const Curve kAppleCurve = Cubic(0.22, 1.0, 0.36, 1.0);

/// Returns an iOS-style route with horizontal slide and interactive swipe-back.
PageRoute<T> appleRoute<T>(Widget page) {
  return CupertinoPageRoute<T>(builder: (_) => page);
}

/// Presents a modal bottom sheet with smooth iOS spring-deceleration timing.
Future<T?> showAppleBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isScrollControlled = true,
  bool isDismissible = true,
  bool enableDrag = true,
  bool useSafeArea = false,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: isScrollControlled,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    useSafeArea: useSafeArea,
    backgroundColor: Colors.transparent,
    sheetAnimationStyle: const AnimationStyle(
      duration: Duration(milliseconds: 360),
      reverseDuration: Duration(milliseconds: 280),
      curve: kAppleCurve,
      reverseCurve: Curves.easeInCubic,
    ),
    builder: builder,
  );
}

/// Directional horizontal slide + fade transition mirroring iOS step flows.
class AppleStepSwitcher extends StatelessWidget {
  final int stepKey;
  final bool forward;
  final Widget child;
  final Duration duration;

  const AppleStepSwitcher({
    super.key,
    required this.stepKey,
    required this.child,
    this.forward = true,
    this.duration = const Duration(milliseconds: 320),
  });

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion) return child;

    return AnimatedSwitcher(
      duration: duration,
      reverseDuration: const Duration(milliseconds: 220),
      switchInCurve: kAppleCurve,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.topLeft,
          children: [
            ...previousChildren,
            ?currentChild,
          ],
        );
      },
      transitionBuilder: (child, animation) {
        final isIncoming = child.key == ValueKey<int>(stepKey);
        final sign = isIncoming ? (forward ? 1.0 : -1.0) : (forward ? -0.35 : 0.35);
        final slide = Tween<Offset>(
          begin: Offset(sign * 0.08, 0),
          end: Offset.zero,
        ).animate(animation);
        return FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: slide,
            child: child,
          ),
        );
      },
      child: KeyedSubtree(
        key: ValueKey<int>(stepKey),
        child: child,
      ),
    );
  }
}

/// GPU-composited tactile press-down scale + subtle opacity feedback, similar
/// to iOS cards and buttons. Uses [Listener] so it never steals gestures from
/// inner [InkWell], [ElevatedButton], or scrollable containers.
class ApplePressScale extends StatefulWidget {
  final Widget child;
  final double scaleDown;
  final double pressedOpacity;
  final bool enabled;

  const ApplePressScale({
    super.key,
    required this.child,
    this.scaleDown = 0.972,
    this.pressedOpacity = 0.93,
    this.enabled = true,
  });

  @override
  State<ApplePressScale> createState() => _ApplePressScaleState();
}

class _ApplePressScaleState extends State<ApplePressScale> {
  bool _pressed = false;

  void _setPressed(bool value) {
    if (!widget.enabled || _pressed == value) return;
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (reduceMotion || !widget.enabled) return widget.child;

    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (_) => _setPressed(true),
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: AnimatedScale(
        scale: _pressed ? widget.scaleDown : 1.0,
        duration: Duration(milliseconds: _pressed ? 105 : 230),
        curve: _pressed ? Curves.easeOutCubic : kAppleCurve,
        child: AnimatedOpacity(
          opacity: _pressed ? widget.pressedOpacity : 1.0,
          duration: Duration(milliseconds: _pressed ? 105 : 200),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      ),
    );
  }
}

/// One-shot staggered entrance animation (fade + subtle upward glide).
/// Uses an [Interval] on a single [AnimationController] with zero timers and
/// only GPU-composited transforms/opacity.
class AppleEntrance extends StatefulWidget {
  final Widget child;
  final int index;
  final Duration duration;
  final Duration stepDelay;
  final double offsetY;

  const AppleEntrance({
    super.key,
    required this.child,
    this.index = 0,
    this.duration = const Duration(milliseconds: 380),
    this.stepDelay = const Duration(milliseconds: 55),
    this.offsetY = 0.06,
  });

  @override
  State<AppleEntrance> createState() => _AppleEntranceState();
}

class _AppleEntranceState extends State<AppleEntrance>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    final delayMs = widget.stepDelay.inMilliseconds * widget.index.clamp(0, 6);
    final totalMs = widget.duration.inMilliseconds + delayMs;
    final start = delayMs / totalMs;

    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: totalMs),
    );
    final curved = CurvedAnimation(
      parent: _controller,
      curve: Interval(start, 1.0, curve: kAppleCurve),
    );
    _opacity = curved;
    _slide = Tween<Offset>(
      begin: Offset(0, widget.offsetY),
      end: Offset.zero,
    ).animate(curved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1.0;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(
        position: _slide,
        child: widget.child,
      ),
    );
  }
}
