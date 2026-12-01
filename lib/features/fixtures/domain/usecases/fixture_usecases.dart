import 'package:dartz/dartz.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/errors/failures.dart';
import '../entities/match_entity.dart';
import '../repositories/fixture_repository.dart';

class GetMatchesUseCase {
  final FixtureRepository repository;
  const GetMatchesUseCase(this.repository);
  Future<Either<Failure, List<MatchEntity>>> call(String tournamentId) =>
      repository.getMatchesByTournament(tournamentId);
}

class GenerateFixtureUseCase {
  final FixtureRepository repository;
  const GenerateFixtureUseCase(this.repository);

  /// Genera el fixture según la modalidad:
  /// - elimination: cuadro eliminatorio directo
  /// - league: todos contra todos (round-robin completo)
  Future<Either<Failure, List<MatchEntity>>> call({
    required String tournamentId,
    required String mode,
    required List<String> playerIds,
    required List<String> playerNames,
    int timesPlayed = 1,
    List<String>? manualBracketOrder,
  }) {
    _validateInputs(playerIds, mode, timesPlayed, manualBracketOrder);
    return repository.generateFixture(
      tournamentId: tournamentId,
      mode: mode,
      playerIds: playerIds,
      playerNames: playerNames,
      timesPlayed: timesPlayed,
      manualBracketOrder: manualBracketOrder,
    );
  }

  void _validateInputs(List<String> playerIds, String mode, int timesPlayed,
      List<String>? manualBracketOrder) {
    if (playerIds.length < 2) {
      throw ArgumentError('Se necesitan al menos 2 participantes');
    }
    if (mode == AppConstants.tournamentModeLeague && timesPlayed < 1) {
      throw ArgumentError('El número de veces jugadas debe ser al menos 1');
    }
    if (mode == AppConstants.tournamentModeElimination &&
        manualBracketOrder != null) {
      if (manualBracketOrder.toSet().length != playerIds.length) {
        throw ArgumentError(
            'El orden manual del cuadro debe incluir a todos los participantes una sola vez');
      }
    }
  }
}

class UpdateMatchResultUseCase {
  final FixtureRepository repository;
  const UpdateMatchResultUseCase(this.repository);

  Future<Either<Failure, MatchEntity>> call({
    required String matchId,
    required int homeScore,
    required int awayScore,
  }) =>
      repository.updateMatchResult(
        matchId: matchId,
        homeScore: homeScore,
        awayScore: awayScore,
      );
}

class DeleteFixtureUseCase {
  final FixtureRepository repository;
  const DeleteFixtureUseCase(this.repository);

  Future<Either<Failure, void>> call(String tournamentId) =>
      repository.deleteFixture(tournamentId);
}
