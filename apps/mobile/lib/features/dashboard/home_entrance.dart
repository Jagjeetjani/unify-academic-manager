import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Monotonic one-shot trigger incremented when Unify transitions from the cold
/// boot splash or first-login setup into **Home**.
///
/// Switching tabs inside `MainShell` never increments this counter, so the
/// Style A diagonal-ripple entrance plays strictly once per entry.
final homeEntranceSeqProvider = StateProvider<int>((ref) => 0);

/// Maps normalized master progress [t] (`0..1` over [totalMs]) into a clamped
/// sub-interval (`[startMs, endMs]`) transformed with [curve].
double entranceBeat(
  double t,
  double startMs,
  double endMs, {
  double totalMs = 560.0,
  Curve curve = Curves.easeOutCubic,
}) {
  final span = (endMs - startMs).clamp(1.0, totalMs);
  final raw = ((t * totalMs - startMs) / span).clamp(0.0, 1.0);
  return curve.transform(raw);
}
