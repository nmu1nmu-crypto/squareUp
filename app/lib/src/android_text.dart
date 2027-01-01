import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Draws text about 7% smaller in the Android app, where it looked too big.
/// The iPhone and browser apps are left alone.
///
/// The phone's own text-size setting still applies on top.
class AndroidText extends StatelessWidget {
  const AndroidText({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return child;
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: SmallerTextScaler(MediaQuery.textScalerOf(context)),
      ),
      child: child,
    );
  }
}

/// Shrinks font sizes by [factor], then applies the phone's own [phone]
/// scaling. Text is never shrunk below [smallest], so labels stay readable.
@immutable
class SmallerTextScaler extends TextScaler {
  const SmallerTextScaler(this.phone);
  final TextScaler phone;

  static const factor = 0.93;
  static const smallest = 11.0;

  @override
  double scale(double fontSize) =>
      phone.scale(math.max(fontSize * factor, math.min(fontSize, smallest)));

  @override
  // Still abstract in TextScaler, so it has to be provided.
  // ignore: deprecated_member_use
  double get textScaleFactor => scale(14) / 14;

  @override
  bool operator ==(Object other) =>
      other is SmallerTextScaler && other.phone == phone;

  @override
  int get hashCode => Object.hash(SmallerTextScaler, phone);
}
