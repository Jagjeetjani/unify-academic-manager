import 'dart:collection';
import 'dart:math';

/// Rate-limiter with small random jitter to avoid hammering university portals.
class Pacer {
  Pacer({
    this.minDelayMs = 350,
    this.jitterMs = 100,
    Random? random,
  }) : _random = random ?? Random();

  final int minDelayMs;
  final int jitterMs;
  final Random _random;
  DateTime? _lastRequestAt;

  Future<void> pace() async {
    if (minDelayMs <= 0 && jitterMs <= 0) {
      _lastRequestAt = DateTime.now();
      return;
    }
    final now = DateTime.now();
    final jitter = jitterMs > 0 ? _random.nextInt(jitterMs + 1) : 0;
    final targetDelay = Duration(milliseconds: minDelayMs + jitter);
    if (_lastRequestAt != null) {
      final elapsed = now.difference(_lastRequestAt!);
      if (elapsed < targetDelay) {
        await Future<void>.delayed(targetDelay - elapsed);
      }
    }
    _lastRequestAt = DateTime.now();
  }
}

/// Sliding-window rate guard dedicated to full `.aspx` HTML page navigations.
///
/// CUIMS (`UIMS.Master`) strips `Session["Menu"]` (`menuLinkCount: 110 -> 0`)
/// and poisons the `ASP.NET_SessionId` whenever 3 full `.aspx` pages hit the
/// server inside ~4–5 seconds. Enforcing BOTH:
///  - minimum inter-page gap (`minGapMs` + jitter, default `4,200–4,600 ms`), AND
///  - rolling window cap (`maxPerWindow` = 2 inside `windowMs` = `9,500 ms`)
/// keeps every 3-page sequence (including UpdatePanel postbacks) safely outside
/// the server-side burst tripwire.
class AspxPageRateLimiter {
  AspxPageRateLimiter({
    this.minGapMs = 4200,
    this.jitterMs = 400,
    this.windowMs = 9500,
    this.maxPerWindow = 2,
    Random? random,
    DateTime Function()? clock,
    Future<void> Function(Duration)? sleeper,
  })  : _random = random ?? Random(),
        _clock = clock ?? DateTime.now,
        _sleeper = sleeper ?? Future<void>.delayed;

  final int minGapMs;
  final int jitterMs;
  final int windowMs;
  final int maxPerWindow;
  final Random _random;
  final DateTime Function() _clock;
  final Future<void> Function(Duration) _sleeper;

  final Queue<DateTime> _timestamps = Queue<DateTime>();
  int? _lastGapMs;

  /// Exact elapsed milliseconds between the two most recent `.aspx` page loads
  /// (recorded for zero-PII `httpTrace.elapsedMsSincePrevAspx` diagnostics).
  int? get lastGapMs => _lastGapMs;

  /// Records an already-completed `.aspx` page navigation (such as `StudentHome.aspx`
  /// landed during login Step 4) so the next navigation respects the guard.
  void recordPageLoad([DateTime? at]) {
    final ts = at ?? _clock();
    if (_timestamps.isNotEmpty) {
      _lastGapMs = ts.difference(_timestamps.last).inMilliseconds;
    } else {
      _lastGapMs = null;
    }
    _timestamps.addLast(ts);
    _prune(ts);
  }

  /// Waits until both the minimum gap and rolling window invariants allow the
  /// next `.aspx` page navigation, records the timestamp, and returns the exact
  /// elapsed milliseconds since the previous `.aspx` navigation (or `null` if first).
  Future<int?> pace() async {
    if (minGapMs <= 0 && jitterMs <= 0 && windowMs <= 0) {
      final now = _clock();
      final gap = _timestamps.isEmpty
          ? null
          : now.difference(_timestamps.last).inMilliseconds;
      _lastGapMs = gap;
      _timestamps.addLast(now);
      return gap;
    }

    var now = _clock();
    _prune(now);

    final jitter = jitterMs > 0 ? _random.nextInt(jitterMs + 1) : 0;
    var waitUntil = now;

    if (_timestamps.isNotEmpty && (minGapMs > 0 || jitterMs > 0)) {
      final minAllowed = _timestamps.last.add(
        Duration(milliseconds: minGapMs + jitter),
      );
      if (minAllowed.isAfter(waitUntil)) waitUntil = minAllowed;
    }

    if (windowMs > 0 && maxPerWindow > 0 && _timestamps.length >= maxPerWindow) {
      // Oldest entry inside the blocking tail determines when a slot frees up.
      final idx = _timestamps.length - maxPerWindow;
      final anchor = _timestamps.elementAt(idx);
      final windowAllowed = anchor.add(Duration(milliseconds: windowMs));
      if (windowAllowed.isAfter(waitUntil)) waitUntil = windowAllowed;
    }

    final waitDuration = waitUntil.difference(now);
    if (waitDuration > Duration.zero) {
      await _sleeper(waitDuration);
      now = _clock();
    }

    final gap = _timestamps.isEmpty
        ? null
        : now.difference(_timestamps.last).inMilliseconds;
    _lastGapMs = gap;
    _timestamps.addLast(now);
    _prune(now);
    return gap;
  }

  void _prune(DateTime now) {
    if (windowMs <= 0) {
      while (_timestamps.length > 1) {
        _timestamps.removeFirst();
      }
      return;
    }
    final cutoff = now.subtract(Duration(milliseconds: windowMs));
    while (_timestamps.isNotEmpty && !_timestamps.first.isAfter(cutoff)) {
      // Always keep at least the latest timestamp for min-gap calculation.
      if (_timestamps.length == 1) break;
      _timestamps.removeFirst();
    }
  }

  void reset() {
    _timestamps.clear();
    _lastGapMs = null;
  }
}
