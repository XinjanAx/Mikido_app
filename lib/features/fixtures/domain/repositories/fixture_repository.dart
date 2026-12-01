import 'package:dartz/dartz.dart';
import '../../../../core/errors/failures.dart';
import '../entities/match_entity.dart';

abstract class FixtureRepository {
  Future<Either<Failure, List<MatchEntity>>> getMatchesByTournament(
      String tournamentId);
  Future<Either<Failure, List<MatchEntity>>> generateFixture({
    required String tournamentId,
    required String mode,
    required List<String> playerIds,
    required List<String> playerNames,
    int timesPlayed = 1,
    List<String>? manualBracketOrder,
  });
  Future<Either<Failure, MatchEntity>> updateMatchResult({
    required String matchId,
    required int homeScore,
    required int awayScore,
  });
  Future<Either<Failure, void>> deleteFixture(String tournamentId);

  /// "Iniciar categoría": pasa a En curso y sus encuentros entran a la cola
  /// de la mesa (turnos rotativos).
  Future<Either<Failure, void>> startCategory(String tournamentId);

  /// "Quitar del orden": vuelve a Borrador y sus encuentros salen de la
  /// cola. Solo si ningún encuentro se jugó.
  Future<Either<Failure, void>> unstartCategory(String tournamentId);
  Stream<List<MatchEntity>> watchMatches(String tournamentId);
}
