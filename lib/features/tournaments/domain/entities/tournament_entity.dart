import 'package:equatable/equatable.dart';
import '../../../../core/constants/app_constants.dart';

class TournamentEntity extends Equatable {
  final String id;
  final String name;
  final String mode; // elimination | league
  final String status; // draft | active | finished | cancelled
  final String? description;
  final DateTime startDate;
  final DateTime endDate;
  final String createdBy;
  final DateTime? createdAt;

  /// Mesa a la que pertenece esta categoría (null solo en datos viejos).
  final String? mesaId;

  /// Color de la categoría, '#RRGGBB' (ver CategoryColors).
  final String? color;

  /// Cronómetro: duración de cada round (segundos) y cantidad de rounds.
  /// null en categorías anteriores (ver [clockRoundSeconds]/[clockRounds]).
  final int? roundSeconds;
  final int? rounds;

  /// Descanso entre rounds (segundos); solo aplica con más de un round.
  final int? restSeconds;

  static const int defaultRoundSeconds = 180;
  static const int defaultRounds = 1;
  static const int defaultRestSeconds = 60;

  int get clockRoundSeconds => roundSeconds ?? defaultRoundSeconds;
  int get clockRounds => rounds ?? defaultRounds;
  int get clockRestSeconds => restSeconds ?? defaultRestSeconds;

  const TournamentEntity({
    required this.id,
    required this.name,
    required this.mode,
    required this.status,
    this.description,
    required this.startDate,
    required this.endDate,
    required this.createdBy,
    this.createdAt,
    this.mesaId,
    this.color,
    this.roundSeconds,
    this.rounds,
    this.restSeconds,
  });

  TournamentEntity copyWith({
    String? name,
    String? mode,
    String? status,
    String? description,
    DateTime? startDate,
    DateTime? endDate,
    String? color,
    int? roundSeconds,
    int? rounds,
    int? restSeconds,
  }) =>
      TournamentEntity(
        id: id,
        name: name ?? this.name,
        mode: mode ?? this.mode,
        status: status ?? this.status,
        description: description ?? this.description,
        startDate: startDate ?? this.startDate,
        endDate: endDate ?? this.endDate,
        createdBy: createdBy,
        createdAt: createdAt,
        mesaId: mesaId,
        color: color ?? this.color,
        roundSeconds: roundSeconds ?? this.roundSeconds,
        rounds: rounds ?? this.rounds,
        restSeconds: restSeconds ?? this.restSeconds,
      );

  bool get isDraft => status == AppConstants.statusDraft;
  bool get isActive => status == AppConstants.statusActive;
  bool get isFinished => status == AppConstants.statusFinished;

  String get modeLabel {
    switch (mode) {
      case AppConstants.tournamentModeElimination:
        return 'Eliminación simple';
      case AppConstants.tournamentModeLeague:
        return 'Liga';
      default:
        return mode;
    }
  }

  String get statusLabel {
    switch (status) {
      case AppConstants.statusDraft:
        return 'Borrador';
      case AppConstants.statusActive:
        return 'En curso';
      case AppConstants.statusFinished:
        return 'Finalizado';
      case AppConstants.statusCancelled:
        return 'Cancelado';
      default:
        return status;
    }
  }

  @override
  List<Object?> get props => [
        id,
        name,
        mode,
        status,
        description,
        startDate,
        endDate,
        createdBy,
        createdAt,
        mesaId,
        color,
        roundSeconds,
        rounds,
        restSeconds];
}
