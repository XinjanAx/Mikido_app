import '../../../../core/extensions/datetime_extensions.dart';
import '../../domain/entities/match_entity.dart';

class MatchModel extends MatchEntity {
  const MatchModel({
    required super.id,
    required super.tournamentId,
    required super.homePlayerId,
    required super.awayPlayerId,
    required super.homePlayerName,
    required super.awayPlayerName,
    super.homeScore,
    super.awayScore,
    required super.status,
    super.scheduledAt,
    super.round,
    super.matchNumber,
    super.createdAt,
    super.mesaOrder,
    super.homeFouls,
    super.awayFouls,
  });

  factory MatchModel.fromJson(Map<String, dynamic> json) => MatchModel(
        id: json['id'] as String,
        tournamentId: json['tournament_id'] as String,
        homePlayerId: json['home_player_id'] as String,
        awayPlayerId: json['away_player_id'] as String,
        homePlayerName: json['home_player_name'] as String? ?? '',
        awayPlayerName: json['away_player_name'] as String? ?? '',
        homeScore: json['home_score'] as int?,
        awayScore: json['away_score'] as int?,
        status: json['status'] as String? ?? 'pending',
        scheduledAt: json['scheduled_at'] != null
            ? DateTime.tryParse(json['scheduled_at'] as String)
            : null,
        round: json['round'] as String?,
        matchNumber: json['match_number'] as int?,
        createdAt: json['created_at'] != null
            ? DateTime.tryParse(json['created_at'] as String)
            : null,
        mesaOrder: json['mesa_order'] as int?,
        homeFouls: json['home_fouls'] as int? ?? 0,
        awayFouls: json['away_fouls'] as int? ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'tournament_id': tournamentId,
        'home_player_id': homePlayerId,
        'away_player_id': awayPlayerId,
        'home_player_name': homePlayerName,
        'away_player_name': awayPlayerName,
        'home_score': homeScore,
        'away_score': awayScore,
        'status': status,
        'scheduled_at': scheduledAt?.toApiDateTime(),
        'round': round,
        'match_number': matchNumber,
        'mesa_order': mesaOrder,
        'home_fouls': homeFouls,
        'away_fouls': awayFouls,
      };

  /// Copia con otro turno de mesa (lo único que cambia MesaScheduleService).
  MatchModel withMesaOrder(int? order) => MatchModel(
        id: id,
        tournamentId: tournamentId,
        homePlayerId: homePlayerId,
        awayPlayerId: awayPlayerId,
        homePlayerName: homePlayerName,
        awayPlayerName: awayPlayerName,
        homeScore: homeScore,
        awayScore: awayScore,
        status: status,
        scheduledAt: scheduledAt,
        round: round,
        matchNumber: matchNumber,
        createdAt: createdAt,
        mesaOrder: order,
        homeFouls: homeFouls,
        awayFouls: awayFouls,
      );

  /// Copia con otro estado/marcador/faltas (faltas, descalificación).
  MatchModel copyWith({
    String? status,
    int? homeScore,
    int? awayScore,
    bool clearScores = false,
    int? homeFouls,
    int? awayFouls,
  }) =>
      MatchModel(
        id: id,
        tournamentId: tournamentId,
        homePlayerId: homePlayerId,
        awayPlayerId: awayPlayerId,
        homePlayerName: homePlayerName,
        awayPlayerName: awayPlayerName,
        homeScore: clearScores ? null : (homeScore ?? this.homeScore),
        awayScore: clearScores ? null : (awayScore ?? this.awayScore),
        status: status ?? this.status,
        scheduledAt: scheduledAt,
        round: round,
        matchNumber: matchNumber,
        createdAt: createdAt,
        mesaOrder: mesaOrder,
        homeFouls: homeFouls ?? this.homeFouls,
        awayFouls: awayFouls ?? this.awayFouls,
      );

  Map<String, dynamic> toInsertJson() {
    final j = toJson();
    j.remove('id');
    return j;
  }
}
