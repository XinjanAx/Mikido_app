import '../../../../core/constants/app_constants.dart';
import '../entities/match_entity.dart';

/// Reglas de faltas y descalificación.
///
/// - Las faltas se cuentan POR ENCUENTRO (arrancan en 0 en cada uno).
/// - [maxFouls] faltas en un mismo encuentro = descalificado de la
///   categoría. No se guarda una marca aparte: un participante está
///   descalificado si tiene [maxFouls] faltas en algún encuentro de la
///   categoría (así la app y la web lo deducen igual de los encuentros).
/// - Liga: se ANULAN todos sus encuentros (jugados y pendientes):
///   no cuentan en la tabla, así ningún rival gana ni pierde puntos por
///   el orden del calendario. Él queda al final como DESCALIFICADO.
/// - Eliminación: el rival gana por W.O. (marcador que iba; si no iba
///   ganando, 1 punto más que el descalificado) y avanza en la llave.
class FoulRules {
  FoulRules._();

  static const int maxFouls = 3;

  /// Participantes descalificados según los encuentros de UNA categoría.
  static Set<String> disqualifiedPlayers(Iterable<MatchEntity> matches) {
    final out = <String>{};
    for (final m in matches) {
      if (m.homeFouls >= maxFouls) out.add(m.homePlayerId);
      if (m.awayFouls >= maxFouls) out.add(m.awayPlayerId);
    }
    return out;
  }

  static bool isElimination(String? mode) =>
      mode == AppConstants.tournamentModeElimination;

  /// Encuentro anulado por descalificación (solo liga).
  static bool isAnnulled(
          MatchEntity m, Set<String> disqualified, String? mode) =>
      !isElimination(mode) &&
      (disqualified.contains(m.homePlayerId) ||
          disqualified.contains(m.awayPlayerId));

  /// Marcador del W.O.: se mantiene el que iba, pero el rival del
  /// descalificado gana sí o sí.
  static ({int home, int away}) walkoverScore({
    required int home,
    required int away,
    required bool homeDisqualified,
  }) {
    if (homeDisqualified) {
      return (home: home, away: away > home ? away : home + 1);
    }
    return (home: home > away ? home : away + 1, away: away);
  }
}
