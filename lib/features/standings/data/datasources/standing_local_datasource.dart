import 'package:drift/drift.dart';

import '../../../../core/database/app_database.dart';
import '../models/standing_model.dart';

abstract class StandingLocalDataSource {
  Future<List<StandingModel>> getStandings(String tournamentId);
  Future<List<StandingModel>> getAllStandings();
  Stream<List<StandingModel>> watchStandings(String tournamentId);

  Future<void> upsert(StandingModel standing, {required bool dirty});
  Future<bool> isDirty(String id);
  Future<void> markSynced(String id);

  /// Borra las posiciones de categorías eliminadas.
  Future<void> deleteOrphans();
}

class StandingLocalDataSourceImpl implements StandingLocalDataSource {
  final AppDatabase _db;
  const StandingLocalDataSourceImpl(this._db);

  StandingModel _toModel(Standing row) => StandingModel(
        id: row.id,
        tournamentId: row.tournamentId,
        playerId: row.playerId,
        playerName: row.playerName,
        played: row.played,
        won: row.won,
        drawn: row.drawn,
        lost: row.lost,
        goalsFor: row.goalsFor,
        goalsAgainst: row.goalsAgainst,
        points: row.points,
        manualRank: row.manualRank,
      );

  @override
  Future<List<StandingModel>> getStandings(String tournamentId) async =>
      (await _db.getStandingsByTournament(tournamentId))
          .map(_toModel)
          .toList();

  @override
  Future<List<StandingModel>> getAllStandings() async =>
      (await _db.getAllStandingsLocal()).map(_toModel).toList();

  @override
  Stream<List<StandingModel>> watchStandings(String tournamentId) =>
      _db.watchStandings(tournamentId).map((rows) => rows.map(_toModel).toList());

  @override
  Future<void> upsert(StandingModel standing, {required bool dirty}) {
    return _db.upsertStanding(StandingsCompanion.insert(
      id: standing.id,
      tournamentId: standing.tournamentId,
      playerId: standing.playerId,
      playerName: standing.playerName,
      played: Value(standing.played),
      won: Value(standing.won),
      drawn: Value(standing.drawn),
      lost: Value(standing.lost),
      goalsFor: Value(standing.goalsFor),
      goalsAgainst: Value(standing.goalsAgainst),
      points: Value(standing.points),
      manualRank: Value(standing.manualRank),
      dirty: Value(dirty),
    ));
  }

  @override
  Future<bool> isDirty(String id) async {
    final row = await _db.getStandingById(id);
    return row?.dirty ?? false;
  }

  @override
  Future<void> markSynced(String id) => _db.clearStandingDirty(id);

  @override
  Future<void> deleteOrphans() => _db.deleteOrphanStandings();
}
