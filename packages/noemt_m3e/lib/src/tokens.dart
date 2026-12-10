// M3E tokens shared by every noTV Flutter app: shape scale, spacing, motion springs and window size classes.
// Values follow the Material 3 Expressive spec and plugins/design/m3e (motion.mjs, shapes.mjs, breakpoints.mjs).
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

/// M3E corner radius scale (dp).
abstract final class M3eShape {
  static const double none = 0;
  static const double extraSmall = 4;
  static const double small = 8;
  static const double medium = 12;
  static const double large = 16;
  static const double largeIncreased = 20;
  static const double extraLarge = 28;
  static const double extraLargeIncreased = 32;
  static const double extraExtraLarge = 48;
  static const double full = 999;

  /// Inner corners of a segmented list / connected group (4 dp gap between items).
  static const double segmentInner = 4;

  static BorderRadius all(double r) => BorderRadius.all(Radius.circular(r));

  /// Corners for item [index] of [count] in a segmented list: outer corners [outer], inner corners [inner].
  static BorderRadius segment(int index, int count, {double outer = large, double inner = segmentInner}) {
    final first = index == 0;
    final last = index == count - 1;
    return BorderRadius.vertical(
      top: Radius.circular(first ? outer : inner),
      bottom: Radius.circular(last ? outer : inner),
    );
  }
}

/// 4 dp grid spacing; [page] is the 16 dp page margin used across the apps (as in the iOS app).
abstract final class M3eSpace {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 24;
  static const double xxl = 32;
  static const double xxxl = 48;
  static const double page = 16;
  static const double segmentGap = 2;
  static const double minTap = 48;
}

/// M3E motion: physical springs (mass 1) plus matching curves/durations for implicit animations.
abstract final class M3eMotion {
  // (damping ratio, stiffness) from the M3E expressive motion scheme.
  static final SpringDescription fastSpatial = _spring(0.6, 800);
  static final SpringDescription defaultSpatial = _spring(0.8, 380);
  static final SpringDescription slowSpatial = _spring(0.8, 200);
  static final SpringDescription fastEffects = _spring(1, 3800);
  static final SpringDescription defaultEffects = _spring(1, 1600);
  static final SpringDescription slowEffects = _spring(1, 800);

  static SpringDescription _spring(double damping, double stiffness) =>
      SpringDescription.withDampingRatio(mass: 1, stiffness: stiffness, ratio: damping);

  /// Curves sampled from the springs (overshoot for spatial, critically damped for effects).
  static final Curve fastSpatialCurve = SpringCurve(fastSpatial);
  static final Curve defaultSpatialCurve = SpringCurve(defaultSpatial);
  static final Curve slowSpatialCurve = SpringCurve(slowSpatial);
  static final Curve effectsCurve = SpringCurve(defaultEffects);

  static const Duration fast = Duration(milliseconds: 200);
  static const Duration medium = Duration(milliseconds: 350);
  static const Duration slow = Duration(milliseconds: 500);

  /// Emphasized easing for enter/exit where a spring would look odd (M3 emphasized decelerate).
  static const Curve emphasized = Cubic(0.05, 0.7, 0.1, 1.0);
  static const Curve emphasizedAccelerate = Cubic(0.3, 0.0, 0.8, 0.15);

  /// True when the platform asks for reduced motion; callers then use [Duration.zero].
  static bool reduced(BuildContext context) => MediaQuery.maybeDisableAnimationsOf(context) ?? false;

  static Duration of(BuildContext context, Duration d) => reduced(context) ? Duration.zero : d;
}

/// A [Curve] that follows a unit spring from 0 to 1 (time normalised to the spring's settle time).
class SpringCurve extends Curve {
  SpringCurve(this.spring, {this.tolerance = 0.001}) : _settle = _settleTime(spring, tolerance);

  final SpringDescription spring;
  final double tolerance;
  final double _settle;

  static double _settleTime(SpringDescription s, double tol) {
    final sim = SpringSimulation(s, 0, 1, 0, tolerance: Tolerance(distance: tol, velocity: tol));
    var t = 0.0;
    while (t < 5 && !sim.isDone(t)) {
      t += 1 / 240;
    }
    return t <= 0 ? 1 : t;
  }

  /// Seconds the spring needs to settle (use as the animation duration).
  Duration get duration => Duration(microseconds: (_settle * 1e6).round());

  @override
  double transformInternal(double t) {
    final sim = SpringSimulation(spring, 0, 1, 0);
    return sim.x(t * _settle);
  }
}

/// M3 window size classes (dp widths 600/840/1200/1600).
enum WindowSize {
  compact,
  medium,
  expanded,
  large,
  extraLarge;

  static WindowSize ofWidth(double w) {
    if (w < 600) return WindowSize.compact;
    if (w < 840) return WindowSize.medium;
    if (w < 1200) return WindowSize.expanded;
    if (w < 1600) return WindowSize.large;
    return WindowSize.extraLarge;
  }

  static WindowSize of(BuildContext context) => ofWidth(MediaQuery.sizeOf(context).width);

  bool get isCompact => this == WindowSize.compact;
  bool get atLeastMedium => index >= WindowSize.medium.index;
  bool get atLeastExpanded => index >= WindowSize.expanded.index;

  /// Max width for reading content (text columns, forms) so lines do not run across a tablet.
  double get contentMaxWidth => switch (this) {
    WindowSize.compact => double.infinity,
    WindowSize.medium => 720,
    _ => 840,
  };
}
