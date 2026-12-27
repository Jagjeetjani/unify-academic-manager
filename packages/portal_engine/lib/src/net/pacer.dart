import 'dart:math';

/// Rate-limiter with small random jitter to avoid hammering university portals.
class Pacer {
  Pacer({
    this.minDelayMs = 450,
    this.jitterMs = 250,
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
