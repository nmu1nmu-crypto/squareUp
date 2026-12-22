# squared_core

The maths behind squareUp365, kept free of Flutter so it can be unit tested in
milliseconds and reused by the app (and later by server code).

* `Money`: an amount in **integer minor units** (pence, cents) plus an ISO 4217
  currency code. There are no doubles anywhere in the money path.
* `allocate` and the `split*` helpers: turn a total into per-person shares
  that always add back up to the exact total (see "Rounding rule" below).
* `computeBalances`: net balance per member, **per currency**.
* `ExchangeRates`: exact (integer) conversion; `convertBalances` and
  `consolidate` fold several currencies into one while keeping the group's
  total at exactly zero.
* `currencyForCountry`: default settle currency for a country.
* `simplifyDebts`: the fewest "A pays B £x" transfers that settle a group.

## Rounding rule

Splitting £10.00 three ways cannot give everyone exactly a third. We use the
*largest remainder* method:

1. Give each person the rounded-down share of the total.
2. Hand out the leftover pennies, one each, to the people whose exact share had
   the largest fractional part.
3. Ties are broken by the order in which people were listed (the payer's
   chosen order in the app, falling back to member order).

So £10.00 ÷ 3 = 334p, 333p, 333p. The result is deterministic, sums exactly
to the total, and nobody is ever off by more than 1p from their exact share.

## Run the tests

```sh
dart pub get
dart test
```
