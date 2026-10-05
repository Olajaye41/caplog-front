import 'dart:async';

typedef PollFn<T> = Future<T> Function();

class Poller<T> {
  Poller({
    required this.fn,
    this.interval = const Duration(seconds: 5),
    this.onData,
    this.onError,
  });

  final Duration interval;
  final PollFn<T> fn;
  final void Function(T data)? onData;
  final void Function(Object error, StackTrace stack)? onError;

  Timer? _timer;
  bool _requestInFlight = false;

  bool get isRunning => _timer != null;

  void start({bool runImmediately = false}) {
    stop();
    if (runImmediately) {
      unawaited(_tick());
    }
    _timer = Timer.periodic(interval, (_) => _tick());
  }

  Future<void> _tick() async {
    if (_requestInFlight) return;
    _requestInFlight = true;
    try {
      final data = await fn();
      onData?.call(data);
    } catch (error, stack) {
      onError?.call(error, stack);
    } finally {
      _requestInFlight = false;
    }
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }
}
