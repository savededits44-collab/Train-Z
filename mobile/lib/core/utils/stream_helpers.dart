import 'dart:async';

/// Creates a multi-listener stream backed by [sourceFactory] that:
/// - Never throws `Bad state: Stream has already been listened to` across
///   unmount/remount cycles (step changes, tabs, route transitions) or
///   multiple concurrent `StreamBuilder` widgets.
/// - Replays the latest emitted value immediately to any returning or new
///   subscriber while sharing one upstream subscription.
/// - Cancels the upstream subscription automatically once zero listeners remain.
Stream<T> createReplayBroadcastStream<T>(
  Stream<T> Function() sourceFactory, {
  bool replayLastValue = true,
}) {
  final listeners = <MultiStreamController<T>>{};
  StreamSubscription<T>? upstreamSub;
  bool hasValue = false;
  T? latestValue;

  Future<void> stopUpstreamIfIdle() async {
    if (listeners.isNotEmpty) return;
    final sub = upstreamSub;
    upstreamSub = null;
    await sub?.cancel();
  }

  void ensureUpstream() {
    if (upstreamSub != null) return;
    late final Stream<T> source;
    try {
      source = sourceFactory();
    } catch (err, st) {
      for (final controller in listeners.toList()) {
        if (!controller.isClosed) {
          controller.addError(err, st);
        }
      }
      return;
    }

    upstreamSub = source.listen(
      (value) {
        latestValue = value;
        hasValue = true;
        for (final controller in listeners.toList()) {
          if (!controller.isClosed) {
            controller.add(value);
          }
        }
      },
      onError: (Object err, StackTrace st) {
        for (final controller in listeners.toList()) {
          if (!controller.isClosed) {
            controller.addError(err, st);
          }
        }
      },
      onDone: () {
        upstreamSub = null;
        for (final controller in listeners.toList()) {
          if (!controller.isClosed) {
            controller.close();
          }
        }
        listeners.clear();
      },
    );
  }

  return Stream<T>.multi((controller) {
    listeners.add(controller);
    if (replayLastValue && hasValue) {
      controller.add(latestValue as T);
    }
    ensureUpstream();

    controller.onCancel = () async {
      listeners.remove(controller);
      await stopUpstreamIfIdle();
    };
  });
}

/// Multi-listener static value stream (safe for repeated `StreamBuilder` listens,
/// unlike single-subscription `Stream.value`).
Stream<T> replayValueStream<T>(T value) => Stream<T>.multi((controller) {
      controller.add(value);
      controller.close();
    });

/// Multi-listener error stream (safe for repeated `StreamBuilder` listens,
/// unlike single-subscription `Stream.error`).
Stream<T> replayErrorStream<T>(Object error, [StackTrace? stackTrace]) =>
    Stream<T>.multi((controller) {
      controller.addError(error, stackTrace);
      controller.close();
    });
