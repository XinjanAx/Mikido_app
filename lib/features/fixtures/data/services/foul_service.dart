import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/supabase_constants.dart';
import '../../../../core/database/app_database.dart';
import '../../../standings/data/services/standings_recalculation_service.dart';
import '../datasources/fixture_local_datasource.dart';
import '../models/match_model.dart';

/// Guarda las faltas de un encuentro y aplica la anulación por
/// descalificación en liga (ver FoulRules). Todo queda local y se
/// encola para subir a Supabase, como el resto de los cambios.
class FoulService {
  final FixtureLocalDataSource _matches;
  final StandingsRecalculationService _standingsRecalc;
  final AppDatabase _db;

  const FoulService(this._matches, this._standingsRecalc, this._db);

  Future<void> _save(MatchModel m) async {
    await _matches.upsert(m, dirty: true);
    await _db.enqueueUpsert(SupabaseConstants.matchesTable, m.id, m.toJson());
  }

  /// Cambia las faltas del encuentro (no toca marcador ni estado).
  Future<MatchModel> setFouls(String matchId,
      {required int home, required int away}) async {
    final existing = await _matches.getMatchById(matchId);
    if (existing == null) {
      throw StateError('Encuentro no encontrado: $matchId');
    }
    final updated = existing.copyWith(homeFouls: home, awayFouls: away);
    await _save(updated);
    return updated;
  }

  /// Liga: cierra sin marcador todos los encuentros que le quedaban
  /// al descalificado en la categoría (incluido el actual), para que salgan
  /// de la cola de la mesa, y recalcula la tabla sin sus encuentros.
  Future<void> annulDisqualified({
    required String tournamentId,
    required String playerId,
  }) async {
    final all = await _matches.getMatchesByTournament(tournamentId);
    for (final m in all) {
      final involved =
          m.homePlayerId == playerId || m.awayPlayerId == playerId;
      if (!involved || m.isFinished) continue;
      await _save(m.copyWith(
        status: AppConstants.matchStatusFinished,
        clearScores: true,
      ));
    }
    try {
      await _standingsRecalc.recalculate(tournamentId);
    } catch (_) {
      // No interrumpir la descalificación si falla el recálculo.
    }
  }
}
