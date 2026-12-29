/// Represents an Indian Railways zone/division code used in party tagging
/// and invoice numbering (`PREFIX/DIVISION/FY/SEQ`).
final class RailwayDivision {
  /// Creates a [RailwayDivision].
  const RailwayDivision({required this.code, required this.name});

  final String code;
  final String name;
}

/// Catalog of Indian Railways divisions/zones.
abstract final class RailwayDivisions {
  static const List<RailwayDivision> all = <RailwayDivision>[
    RailwayDivision(code: 'ER', name: 'Eastern Railway'),
    RailwayDivision(code: 'SER', name: 'South Eastern Railway'),
    RailwayDivision(code: 'ECR', name: 'East Central Railway'),
    RailwayDivision(code: 'ECoR', name: 'East Coast Railway'),
    RailwayDivision(code: 'CR', name: 'Central Railway'),
    RailwayDivision(code: 'NR', name: 'Northern Railway'),
    RailwayDivision(code: 'NCR', name: 'North Central Railway'),
    RailwayDivision(code: 'NER', name: 'North Eastern Railway'),
    RailwayDivision(code: 'NFR', name: 'Northeast Frontier Railway'),
    RailwayDivision(code: 'NWR', name: 'North Western Railway'),
    RailwayDivision(code: 'SR', name: 'Southern Railway'),
    RailwayDivision(code: 'SCR', name: 'South Central Railway'),
    RailwayDivision(code: 'SECR', name: 'South East Central Railway'),
    RailwayDivision(code: 'SWR', name: 'South Western Railway'),
    RailwayDivision(code: 'WR', name: 'Western Railway'),
    RailwayDivision(code: 'WCR', name: 'West Central Railway'),
    RailwayDivision(code: 'MR', name: 'Metro Railway (Kolkata)'),
  ];

  static final Map<String, RailwayDivision> _byCode = <String, RailwayDivision>{
    for (final RailwayDivision d in all) d.code.toUpperCase(): d,
  };

  /// Looks up a [RailwayDivision] by case-insensitive [code].
  static RailwayDivision? byCode(String code) =>
      _byCode[code.trim().toUpperCase()];
}
