class ReportParams {
  final String tournamentName;
  final String category;
  final String mode; // elimination | league
  final List<Map<String, dynamic>> standings;
  final List<Map<String, dynamic>> matches;

  /// Color de la categoría, '#RRGGBB' (ver CategoryColors). null = sin color.
  final String? categoryColor;

  /// Nombre de la mesa de la categoría (null en datos sin mesa).
  final String? mesaName;

  const ReportParams({
    required this.tournamentName,
    required this.category,
    required this.mode,
    required this.standings,
    required this.matches,
    this.categoryColor,
    this.mesaName,
  });
}
