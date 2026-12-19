/// How an expense is divided between the people taking part.
enum SplitMethod {
  /// Everyone pays the same.
  equal,

  /// Each person pays a percentage (stored as basis points: 1% = 100).
  percentage,

  /// Each person pays an exact amount the user typed in.
  exact,

  /// Each person pays in proportion to a number of shares (e.g. 2 nights
  /// vs 3 nights).
  shares,
}

/// Thrown when a split cannot be made to add up.
class SplitException implements Exception {
  SplitException(this.message);
  final String message;
  @override
  String toString() => 'SplitException: $message';
}

/// Splits [total] minor units in proportion to [weights] using the largest
/// remainder method. The result always sums to exactly [total].
///
/// Keys keep the iteration order of [weights]; that order breaks ties when two
/// people have the same fractional remainder, so the result is deterministic.
///
/// Works for negative totals too (refunds): the magnitude is split and the sign
/// reapplied.
Map<K, int> allocate<K>(int total, Map<K, int> weights) {
  if (weights.isEmpty) {
    throw SplitException('Nobody to split between');
  }
  if (weights.values.any((w) => w < 0)) {
    throw SplitException('Weights cannot be negative');
  }
  final weightSum = weights.values.fold<int>(0, (a, b) => a + b);
  if (weightSum == 0) {
    throw SplitException('At least one person must have a share');
  }
  final sign = total < 0 ? -1 : 1;
  final magnitude = total.abs();

  final keys = weights.keys.toList();
  final base = <K, int>{};
  final remainders = <K, int>{};
  var assigned = 0;
  for (final k in keys) {
    // Integer arithmetic: exact share = magnitude * w / weightSum.
    final product = BigInt.from(magnitude) * BigInt.from(weights[k]!);
    final q = product ~/ BigInt.from(weightSum);
    final r = product.remainder(BigInt.from(weightSum));
    base[k] = q.toInt();
    remainders[k] = r.toInt();
    assigned += q.toInt();
  }

  var leftover = magnitude - assigned;
  // Stable sort: larger remainder first, then original order.
  final order = List<int>.generate(keys.length, (i) => i)
    ..sort((a, b) {
      final byRem = remainders[keys[b]]!.compareTo(remainders[keys[a]]!);
      return byRem != 0 ? byRem : a.compareTo(b);
    });
  for (final i in order) {
    if (leftover == 0) break;
    if (weights[keys[i]] == 0) continue;
    base[keys[i]] = base[keys[i]]! + 1;
    leftover--;
  }
  assert(leftover == 0);

  return {for (final k in keys) k: base[k]! * sign};
}

/// Equal split of [total] between [participants] (in the given order).
Map<K, int> splitEqual<K>(int total, List<K> participants) {
  if (participants.toSet().length != participants.length) {
    throw SplitException('Someone is listed twice');
  }
  return allocate(total, {for (final p in participants) p: 1});
}

/// Split by percentages given in basis points (100 = 1%). Must add to 10000.
Map<K, int> splitByPercent<K>(int total, Map<K, int> basisPoints) {
  final sum = basisPoints.values.fold<int>(0, (a, b) => a + b);
  if (sum != 10000) {
    throw SplitException(
      'Percentages add up to ${sum / 100}%, they need to add up to 100%',
    );
  }
  return allocate(total, basisPoints);
}

/// Split by whole-number shares, e.g. nights stayed.
Map<K, int> splitByShares<K>(int total, Map<K, int> shares) =>
    allocate(total, shares);

/// Exact amounts typed in by the user. Validated, not adjusted.
Map<K, int> splitExact<K>(int total, Map<K, int> amounts) {
  if (amounts.isEmpty) throw SplitException('Nobody to split between');
  final sum = amounts.values.fold<int>(0, (a, b) => a + b);
  if (sum != total) {
    throw SplitException(
      'Amounts add up to $sum but the total is $total '
      '(${total - sum} left to assign)',
    );
  }
  return Map<K, int>.of(amounts);
}
