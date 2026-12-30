/// Represents an official Indian GST state or union territory code (`01`–`38`).
final class IndianState {
  /// Creates an [IndianState] descriptor.
  const IndianState({
    required this.code,
    required this.name,
    this.isActive = true,
  });

  /// Two-digit zero-padded GST state code (e.g., `'19'`, `'10'`).
  final String code;

  /// Official state or union territory name.
  final String name;

  /// Whether this code is active in current GST filings.
  ///
  /// Legacy codes `25` (Daman and Diu) and `28` (Andhra Pradesh — Old) are
  /// retained with `isActive: false` for historical lookup compatibility.
  final bool isActive;
}

/// Official catalog of Indian GST state codes `01` through `38`.
abstract final class IndianStates {
  /// All 38 GST state codes (`01`–`38`), ordered ascending by code.
  static const List<IndianState> all = <IndianState>[
    IndianState(code: '01', name: 'Jammu and Kashmir'),
    IndianState(code: '02', name: 'Himachal Pradesh'),
    IndianState(code: '03', name: 'Punjab'),
    IndianState(code: '04', name: 'Chandigarh'),
    IndianState(code: '05', name: 'Uttarakhand'),
    IndianState(code: '06', name: 'Haryana'),
    IndianState(code: '07', name: 'Delhi'),
    IndianState(code: '08', name: 'Rajasthan'),
    IndianState(code: '09', name: 'Uttar Pradesh'),
    IndianState(code: '10', name: 'Bihar'),
    IndianState(code: '11', name: 'Sikkim'),
    IndianState(code: '12', name: 'Arunachal Pradesh'),
    IndianState(code: '13', name: 'Nagaland'),
    IndianState(code: '14', name: 'Manipur'),
    IndianState(code: '15', name: 'Mizoram'),
    IndianState(code: '16', name: 'Tripura'),
    IndianState(code: '17', name: 'Meghalaya'),
    IndianState(code: '18', name: 'Assam'),
    IndianState(code: '19', name: 'West Bengal'),
    IndianState(code: '20', name: 'Jharkhand'),
    IndianState(code: '21', name: 'Odisha'),
    IndianState(code: '22', name: 'Chhattisgarh'),
    IndianState(code: '23', name: 'Madhya Pradesh'),
    IndianState(code: '24', name: 'Gujarat'),
    IndianState(code: '25', name: 'Daman and Diu', isActive: false),
    IndianState(
      code: '26',
      name: 'Dadra and Nagar Haveli and Daman and Diu',
    ),
    IndianState(code: '27', name: 'Maharashtra'),
    IndianState(
      code: '28',
      name: 'Andhra Pradesh (Old)',
      isActive: false,
    ),
    IndianState(code: '29', name: 'Karnataka'),
    IndianState(code: '30', name: 'Goa'),
    IndianState(code: '31', name: 'Lakshadweep'),
    IndianState(code: '32', name: 'Kerala'),
    IndianState(code: '33', name: 'Tamil Nadu'),
    IndianState(code: '34', name: 'Puducherry'),
    IndianState(code: '35', name: 'Andaman and Nicobar Islands'),
    IndianState(code: '36', name: 'Telangana'),
    IndianState(code: '37', name: 'Andhra Pradesh'),
    IndianState(code: '38', name: 'Ladakh'),
  ];

  static final Map<String, IndianState> _byCode = <String, IndianState>{
    for (final IndianState state in all) state.code: state,
  };

  /// Active GST state codes suitable for new-record pickers.
  static List<IndianState> get active =>
      List<IndianState>.unmodifiable(all.where((IndianState s) => s.isActive));

  /// Looks up a state by two-digit [code], or returns `null` if unknown.
  static IndianState? byCode(String code) => _byCode[code.trim()];

  /// Looks up a state by case-insensitive [name], or returns `null`.
  static IndianState? byName(String name) {
    final String normalized = name.trim().toLowerCase();
    for (final IndianState state in all) {
      if (state.name.toLowerCase() == normalized) {
        return state;
      }
    }
    return null;
  }

  /// Union Territory GST state codes without a legislature (use `UTGST`
  /// instead of `SGST` on intra-UT supplies).
  static const Set<String> utWithoutLegislatureCodes = <String>{
    '04', // Chandigarh
    '25', // Daman and Diu (legacy)
    '26', // Dadra and Nagar Haveli and Daman and Diu
    '31', // Lakshadweep
    '35', // Andaman and Nicobar Islands
    '38', // Ladakh
  };

  /// Returns `true` if [code] is a Union Territory without legislature
  /// (where `UTGST` applies instead of `SGST`).
  static bool isUtWithoutLegislature(String code) =>
      utWithoutLegislatureCodes.contains(code.trim());

  /// Returns `true` if [code] is one of the 38 GST state codes (`01`–`38`).
  static bool isValidCode(String code) => _byCode.containsKey(code.trim());
}
