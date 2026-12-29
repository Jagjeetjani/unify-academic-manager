import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Apple-style critically damped deceleration curve for zero-bounce,
/// 60Hz-smooth glides across First-Login setup and Cold-Boot → Home entrance.
const Curve kUnifyGlideCurve = Cubic(0.22, 1.0, 0.36, 1.0);

/// Total duration of the one-shot Cold-Boot / First-Login → Home entrance.
const double kHomeEntranceMs = 420.0;

/// Monotonic one-shot trigger incremented when Unify transitions from the cold
/// boot splash (at ~60% fade-out) or first-login setup into **Home**.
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
  double totalMs = kHomeEntranceMs,
  Curve curve = kUnifyGlideCurve,
}) {
  final span = (endMs - startMs).clamp(1.0, totalMs);
  final raw = ((t * totalMs - startMs) / span).clamp(0.0, 1.0);
  return curve.transform(raw);
}
