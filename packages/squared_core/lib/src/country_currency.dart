/// Official currency for each ISO 3166-1 alpha-2 country code. Used to pick a
/// sensible default settle currency from the country the app was installed in.
const Map<String, String> countryCurrency = {
  // Europe
  'GB': 'GBP', 'IM': 'GBP', 'JE': 'GBP', 'GG': 'GBP', 'GI': 'GIP',
  'IE': 'EUR', 'FR': 'EUR', 'DE': 'EUR', 'ES': 'EUR', 'IT': 'EUR',
  'PT': 'EUR', 'NL': 'EUR', 'BE': 'EUR', 'LU': 'EUR', 'AT': 'EUR',
  'FI': 'EUR', 'GR': 'EUR', 'CY': 'EUR', 'MT': 'EUR', 'SK': 'EUR',
  'SI': 'EUR', 'EE': 'EUR', 'LV': 'EUR', 'LT': 'EUR', 'HR': 'EUR',
  'MC': 'EUR', 'SM': 'EUR', 'VA': 'EUR', 'AD': 'EUR', 'ME': 'EUR',
  'XK': 'EUR', 'BG': 'EUR',
  'CH': 'CHF', 'LI': 'CHF', 'NO': 'NOK', 'SE': 'SEK', 'DK': 'DKK',
  'FO': 'DKK', 'GL': 'DKK', 'IS': 'ISK', 'PL': 'PLN', 'CZ': 'CZK',
  'HU': 'HUF', 'RO': 'RON', 'RS': 'RSD', 'BA': 'BAM', 'MK': 'MKD',
  'AL': 'ALL', 'MD': 'MDL', 'UA': 'UAH', 'BY': 'BYN', 'RU': 'RUB',
  'TR': 'TRY', 'GE': 'GEL', 'AM': 'AMD', 'AZ': 'AZN',
  // Americas
  'US': 'USD', 'PR': 'USD', 'EC': 'USD', 'SV': 'USD', 'PA': 'USD',
  'CA': 'CAD', 'MX': 'MXN', 'BR': 'BRL', 'AR': 'ARS', 'CL': 'CLP',
  'CO': 'COP', 'PE': 'PEN', 'UY': 'UYU', 'PY': 'PYG', 'BO': 'BOB',
  'VE': 'VES', 'CR': 'CRC', 'GT': 'GTQ', 'HN': 'HNL', 'NI': 'NIO',
  'DO': 'DOP', 'JM': 'JMD', 'TT': 'TTD', 'BS': 'BSD', 'BB': 'BBD',
  'BZ': 'BZD', 'HT': 'HTG', 'CU': 'CUP', 'GY': 'GYD', 'SR': 'SRD',
  'BM': 'BMD', 'KY': 'KYD', 'AW': 'AWG',
  'AG': 'XCD', 'DM': 'XCD', 'GD': 'XCD', 'KN': 'XCD', 'LC': 'XCD',
  'VC': 'XCD', 'AI': 'XCD',
  // Middle East
  'AE': 'AED', 'SA': 'SAR', 'QA': 'QAR', 'KW': 'KWD', 'BH': 'BHD',
  'OM': 'OMR', 'JO': 'JOD', 'IL': 'ILS', 'PS': 'ILS', 'LB': 'LBP',
  'IQ': 'IQD', 'IR': 'IRR', 'SY': 'SYP', 'YE': 'YER',
  // Asia
  'PK': 'PKR', 'IN': 'INR', 'BD': 'BDT', 'LK': 'LKR', 'NP': 'NPR',
  'BT': 'BTN', 'MV': 'MVR', 'AF': 'AFN', 'CN': 'CNY', 'HK': 'HKD',
  'MO': 'MOP', 'TW': 'TWD', 'JP': 'JPY', 'KR': 'KRW', 'KP': 'KPW',
  'MN': 'MNT', 'SG': 'SGD', 'MY': 'MYR', 'TH': 'THB', 'VN': 'VND',
  'ID': 'IDR', 'PH': 'PHP', 'KH': 'KHR', 'LA': 'LAK', 'MM': 'MMK',
  'BN': 'BND', 'TL': 'USD', 'KZ': 'KZT', 'UZ': 'UZS', 'KG': 'KGS',
  'TJ': 'TJS', 'TM': 'TMT',
  // Oceania
  'AU': 'AUD', 'NZ': 'NZD', 'FJ': 'FJD', 'PG': 'PGK', 'WS': 'WST',
  'TO': 'TOP', 'VU': 'VUV', 'SB': 'SBD', 'KI': 'AUD', 'NR': 'AUD',
  'TV': 'AUD', 'PF': 'XPF', 'NC': 'XPF',
  // Africa
  'ZA': 'ZAR', 'NA': 'NAD', 'BW': 'BWP', 'LS': 'LSL', 'SZ': 'SZL',
  'NG': 'NGN', 'GH': 'GHS', 'KE': 'KES', 'UG': 'UGX', 'TZ': 'TZS',
  'RW': 'RWF', 'BI': 'BIF', 'ET': 'ETB', 'SO': 'SOS', 'DJ': 'DJF',
  'ER': 'ERN', 'SD': 'SDG', 'SS': 'SSP', 'EG': 'EGP', 'LY': 'LYD',
  'TN': 'TND', 'DZ': 'DZD', 'MA': 'MAD', 'MR': 'MRU', 'GM': 'GMD',
  'GN': 'GNF', 'SL': 'SLE', 'LR': 'LRD', 'CV': 'CVE', 'ST': 'STN',
  'CD': 'CDF', 'AO': 'AOA', 'ZM': 'ZMW', 'ZW': 'ZWG', 'MW': 'MWK',
  'MZ': 'MZN', 'MG': 'MGA', 'MU': 'MUR', 'SC': 'SCR', 'KM': 'KMF',
  // CFA franc zones
  'BJ': 'XOF', 'BF': 'XOF', 'CI': 'XOF', 'GW': 'XOF', 'ML': 'XOF',
  'NE': 'XOF', 'SN': 'XOF', 'TG': 'XOF',
  'CM': 'XAF', 'CF': 'XAF', 'TD': 'XAF', 'CG': 'XAF', 'GQ': 'XAF',
  'GA': 'XAF',
};

/// Settle currency to suggest for a device in [countryCode] (e.g. "GB").
/// Falls back to USD for unknown or missing countries.
String currencyForCountry(String? countryCode) =>
    countryCurrency[(countryCode ?? '').toUpperCase()] ?? 'USD';
