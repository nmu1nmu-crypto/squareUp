/// Number of minor-unit digits for each ISO 4217 currency.
///
/// Most currencies use 2 (pence, cents). A few use 0 or 3. Anything not listed
/// here is assumed to use 2.
const Map<String, int> _exponents = {
  // Zero-decimal currencies.
  'BIF': 0, 'CLP': 0, 'DJF': 0, 'GNF': 0, 'ISK': 0, 'JPY': 0, 'KMF': 0,
  'KRW': 0, 'PYG': 0, 'RWF': 0, 'UGX': 0, 'UYI': 0, 'VND': 0, 'VUV': 0,
  'XAF': 0, 'XOF': 0, 'XPF': 0,
  // Three-decimal currencies.
  'BHD': 3, 'IQD': 3, 'JOD': 3, 'KWD': 3, 'LYD': 3, 'OMR': 3, 'TND': 3,
};

/// Symbols for the currencies we expect most often. Others fall back to the
/// currency code.
const Map<String, String> _symbols = {
  'GBP': '£',
  'EUR': '€',
  'USD': r'$',
  'JPY': '¥',
  'INR': '₹',
  'AUD': r'A$',
  'CAD': r'C$',
  'NZD': r'NZ$',
  'CHF': 'CHF ',
  'PKR': 'Rs ',
  'AED': 'AED ',
  'SEK': 'kr ',
  'NOK': 'kr ',
  'DKK': 'kr ',
  'PLN': 'zł ',
  'TRY': '₺',
  'THB': '฿',
  'KRW': '₩',
  'BRL': r'R$',
  'MXN': r'MX$',
};

final RegExp _codePattern = RegExp(r'^[A-Z]{3}$');

/// Validates and normalises an ISO 4217 currency code.
String normaliseCurrency(String code) {
  final upper = code.trim().toUpperCase();
  if (!_codePattern.hasMatch(upper)) {
    throw ArgumentError.value(code, 'code', 'Not a 3-letter currency code');
  }
  return upper;
}

/// Minor-unit digits for [currency] (2 for GBP, 0 for JPY, 3 for KWD).
int currencyExponent(String currency) =>
    _exponents[normaliseCurrency(currency)] ?? 2;

/// Display symbol for [currency], or the code followed by a space.
String currencySymbol(String currency) {
  final c = normaliseCurrency(currency);
  return _symbols[c] ?? '$c ';
}
