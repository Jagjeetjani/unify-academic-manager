import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Shared Apple-style critically damped deceleration curve for balanced,
/// zero-bounce 60Hz glides across onboarding, cold boot, and the dock settle.
const Curve kUnifyGlideCurve = Cubic(0.22, 1.0, 0.36, 1.0);

/// Unified Home plane reveal duration (`280ms`, single calm glide).
const double kHomeEntranceMs = 280.0;

/// Subtle delay before the floating Liquid Glass dock settles after Home begins.
const double kDockLagMs = 45.0;

/// Floating Liquid Glass dock settle duration (`260ms`).
const double kDockSettleMs = 260.0;

/// Total duration of the dock entrance controller (`kDockLagMs + kDockSettleMs`).
const double kDockTotalMs = kDockLagMs + kDockSettleMs;

/// Soft trailing offset for the detached Mess QR button behind the dock capsule.
const double kQrLagMs = 60.0;

/// Cold-boot logo "Depth Pull" exit duration (`220ms`).
const double kBootDissolveMs = 220.0;

/// Normalized boot exit progress at which Home begins revealing (`~38%`).
const double kBootOverlapProgress = 0.38;

/// Monotonic one-shot trigger incremented when Unify transitions from the cold
/// boot splash (at ~38% dissolve) or first-login setup into **Home**.
///
/// Switching tabs inside `MainShell` never increments this counter, so the
/// unified entrance plays strictly once per launch or sign-in handoff.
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
