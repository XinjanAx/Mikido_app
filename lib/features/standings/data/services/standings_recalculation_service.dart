import 'package:uuid/uuid.dart';

import '../../../../core/constants/supabase_constants.dart';
import '../../../../core/database/app_database.dart';
import '../../../fixtures/data/datasources/fixture_local_datasource.dart';
import '../../../fixtures/domain/services/foul_rules.dart';
import '../../data/models/standing_model.dart';
import '../datasources/standing_local_datasource.dart';
import 'standings_calculator.dart';

/// Recalcula la tabla de posiciones completa de un torneo a partir de los
/// partidos finalizados guardados localmente, y encola el resultado para
/// subirlo a Supabase. Usado tanto al registrar un resultado desde Fixtures
/// como desde el formulario de Results, para que ambos caminos queden
/// consistentes.
class StandingsRecalculationService {
  final FixtureLocalDataSource _matches;
  final StandingLocalDataSource _standings;
  final AppDatabase _db;

  const StandingsRecalculationService(this._matches, this._standings, this._db);

  Future<void> recalculate(String tournamentId) async {
    final allMatches = await _matches.getMatchesByTournament(tournamentId);
    final mode = (await _db.getTournamentById(tournamentId))?.mode;

    // Liga: los encuentros de un descalificado no cuentan
    // (ver FoulRules).
    final disqualified = FoulRules.disqualifiedPlayers(allMatches);
    final finished = allMatches
        .where((m) =>
            m.isFinished && !FoulRules.isAnnulled(m, disqualified, mode))
        .toList();

    final existing = await _standings.getStandings(tournamentId);
    if (finished.isEmpty && existing.isEmpty && disqualified.isEmpty) return;
    final existingIds = <String, String>{
      for (final s in existing) s.playerId: s.id,
    };

    Future<void> save(StandingModel model) async {
      await _standings.upsert(model, dirty: true);
      await _db.enqueueUpsert(
          SupabaseConstants.standingsTable, model.id, model.toJson());
    }

    final stats = StandingsCalculator.compute(finished);
    final written = <String>{};
    for (final s in stats) {
      written.add(s.playerId);
      await save(StandingModel(
        id: existingIds[s.playerId] ?? const Uuid().v4(),
        tournamentId: tournamentId,
        playerId: s.playerId,
        playerName: s.playerName,
        played: s.played,
        won: s.won,
        drawn: s.drawn,
        lost: s.lost,
        goalsFor: s.goalsFor,
        goalsAgainst: s.goalsAgainst,
        points: s.points,
      ));
    }

    // Quien se quedó sin encuentros válidos (el descalificado, o un rival
    // que solo había jugado contra él) queda en cero en vez de conservar
    // números viejos.
    final names = <String, String>{
      for (final s in existing) s.playerId: s.playerName,
      for (final m in allMatches) ...{
        m.homePlayerId: m.homePlayerName,
        m.awayPlayerId: m.awayPlayerName,
      },
    };
    final toZero = {
      ...existing.map((s) => s.playerId),
      if (!FoulRules.isElimination(mode)) ...disqualified,
    }.difference(written);
    for (final playerId in toZero) {
      await save(StandingModel(
        id: existingIds[playerId] ?? const Uuid().v4(),
        tournamentId: tournamentId,
        playerId: playerId,
        playerName: names[playerId] ?? '',
        played: 0,
        won: 0,
        drawn: 0,
        lost: 0,
        goalsFor: 0,
        goalsAgainst: 0,
        points: 0,
      ));
    }
  }
}
