/// Encuentro visto por el planificador de la mesa: solo lo necesario para
/// decidir el turno (quién juega, de qué categoría y ronda, y si ya se
/// jugó). Los BYE nunca llegan acá — no ocupan turno.
class ScheduleItem {
  final String id;
  final String tournamentId;
  final String? round;
  final String homePlayerId;
  final String awayPlayerId;

  /// Ya jugado (o en curso): su lugar en la cola queda fijo.
  final bool isPlayed;

  const ScheduleItem({
    required this.id,
    required this.tournamentId,
    required this.round,
    required this.homePlayerId,
    required this.awayPlayerId,
    required this.isPlayed,
  });

  bool sharesPlayerWith(ScheduleItem other) =>
      homePlayerId == other.homePlayerId ||
      homePlayerId == other.awayPlayerId ||
      awayPlayerId == other.homePlayerId ||
      awayPlayerId == other.awayPlayerId;

  bool involves(String playerId) =>
      homePlayerId == playerId || awayPlayerId == playerId;
}

/// Orden global de encuentros dentro de una mesa — lógica pura, sin base
/// de datos (la persistencia vive en MesaScheduleService).
///
/// Reglas:
/// - **Descanso**: un encuentro no debería compartir competidor con el
///   inmediatamente anterior. Cuando no hay ninguna opción que lo cumpla
///   (típico del final de una eliminación con pocos competidores), la regla
///   se relaja y se toma igual el siguiente.
/// - **Turnos rotativos**: al iniciar (o regenerar) una categoría se
///   reordenan los pendientes dando un turno a cada categoría por vez.
/// - **Fijos**: lo ya jugado, el encuentro actual y el siguiente no se
///   mueven nunca.
/// - Nadie edita el orden a mano.
class MesaScheduler {
  MesaScheduler._();

  /// Índice desde el cual se puede insertar: el primer encuentro de la cola
  /// que todavía no se jugó. Todo lo anterior ya pasó y queda fijo.
  static int _firstPendingIndex(List<ScheduleItem> queue) {
    final idx = queue.indexWhere((m) => !m.isPlayed);
    return idx == -1 ? queue.length : idx;
  }

  static bool _conflict(ScheduleItem? a, ScheduleItem? b) =>
      a != null && b != null && a.sharesPlayerWith(b);

  /// Fase de un encuentro (su ronda): en liga cada jornada va después de
  /// la anterior.
  static String _phaseOf(ScheduleItem m) => m.round ?? '';

  /// Turnos que lleva sin jugar cada competidor del encuentro, mirando
  /// hacia atrás desde el final de [placed] (más grande = más descansado).
  static int _restScore(ScheduleItem item, List<ScheduleItem> placed) {
    int restOf(String playerId) {
      for (var i = placed.length - 1; i >= 0; i--) {
        if (placed[i].involves(playerId)) return placed.length - 1 - i;
      }
      return 1 << 20; // todavía no jugó en esta mesa
    }

    final a = restOf(item.homePlayerId);
    final b = restOf(item.awayPlayerId);
    return a < b ? a : b;
  }

  /// Encuentros pendientes que no se mueven nunca: el ACTUAL (puede estar
  /// peleándose) y el SIGUIENTE (ya anunciado, sus competidores se están
  /// preparando).
  static const int fixedPending = 2;

  /// Primer índice que se puede reordenar o donde se puede insertar.
  static int _firstMovableIndex(List<ScheduleItem> queue) {
    // Mesa sin ningún encuentro jugado: todavía no empezó, no hay "actual"
    // ni "siguiente" que proteger → se puede mover todo.
    if (!queue.any((m) => m.isPlayed)) return 0;
    var i = _firstPendingIndex(queue);
    var fixed = 0;
    while (i < queue.length && fixed < fixedPending) {
      if (!queue[i].isPlayed) fixed++;
      i++;
    }
    return i;
  }

  /// Mejor encuentro de [list] (una categoría) para el próximo turno:
  /// solo de su fase actual (la ronda/jornada de su primer pendiente) y,
  /// entre esos, el de competidores más descansados.
  static ScheduleItem? _bestOf(
    List<ScheduleItem> list,
    List<ScheduleItem> placed, {
    required bool requireRest,
  }) {
    if (list.isEmpty) return null;
    final last = placed.isEmpty ? null : placed.last;
    final phase = _phaseOf(list.first);
    ScheduleItem? best;
    var bestScore = -1;
    for (final c in list) {
      if (_phaseOf(c) != phase) continue;
      if (requireRest && _conflict(last, c)) continue;
      final score = _restScore(c, placed);
      if (score > bestScore) {
        best = c;
        bestScore = score;
      }
    }
    return best;
  }

  /// TURNOS ROTATIVOS POR CATEGORÍA: reordena los pendientes de la mesa
  /// (salvo el actual y el siguiente, ver [fixedPending]) dando un turno a
  /// cada categoría por vez — A, B, C, A, B, C... — y agrega [newItems]
  /// (una categoría que se inicia o se regenera) a la rotación.
  ///
  /// - Cada categoría conserva su orden interno (ronda/jornada).
  /// - Descanso: si el encuentro que le toca a una categoría tiene a alguien
  ///   que acaba de pelear, busca otro de su misma fase; si no tiene, cede
  ///   el turno a la siguiente categoría. Si nadie puede, se relaja.
  /// - Una categoría sin pendientes sale de la rotación.
  ///
  /// Así una categoría chica o casi terminada termina pronto y una grande
  /// empieza de inmediato, sin importar en qué orden se iniciaron.
  static List<ScheduleItem> rotate({
    required List<ScheduleItem> queue,
    List<ScheduleItem> newItems = const [],
  }) {
    final movable = _firstMovableIndex(queue);
    final result = <ScheduleItem>[...queue.sublist(0, movable)];

    // Ya jugados que quedaron más atrás (resultados cargados fuera de
    // orden): van junto a lo jugado, no se rotan.
    final rest = queue.sublist(movable);
    result.addAll(rest.where((m) => m.isPlayed));

    // Pendientes por categoría, en el orden en que ya estaban; las
    // categorías entran a la rotación por orden de aparición.
    final perCat = <String, List<ScheduleItem>>{};
    for (final m in rest.where((m) => !m.isPlayed)) {
      perCat.putIfAbsent(m.tournamentId, () => []).add(m);
    }
    for (final m in newItems) {
      perCat.putIfAbsent(m.tournamentId, () => []).add(m);
    }
    final cats = perCat.keys.toList();

    var turn = 0;
    while (perCat.values.any((l) => l.isNotEmpty)) {
      ScheduleItem? pick;
      var pickedAt = -1;
      for (final requireRest in const [true, false]) {
        for (var k = 0; k < cats.length; k++) {
          final idx = (turn + k) % cats.length;
          final c =
              _bestOf(perCat[cats[idx]]!, result, requireRest: requireRest);
          if (c != null) {
            pick = c;
            pickedAt = idx;
            break;
          }
        }
        if (pick != null) break;
      }
      result.add(pick!);
      perCat[cats[pickedAt]]!.remove(pick);
      // La próxima vuelta empieza por la categoría que sigue.
      turn = (pickedAt + 1) % cats.length;
    }
    return result;
  }

  /// Ronda nueva de eliminación (semifinal, final, 3er puesto...) de una
  /// categoría que ya está en juego: cada encuentro va al primer hueco
  /// válido de la cola — después del último encuentro ya jugado de su
  /// misma categoría (de ahí salen sus competidores) y del primer
  /// pendiente de la mesa, sin quedar pegado a un encuentro que comparta
  /// competidor ni antes ni después. Lo que venía detrás se corre un
  /// lugar. Si no hay hueco que cumpla el descanso, va al final.
  ///
  /// Los encuentros nuevos conservan entre sí el orden de [newItems].
  static List<ScheduleItem> insertEarliest({
    required List<ScheduleItem> queue,
    required List<ScheduleItem> newItems,
  }) {
    final result = [...queue];
    // Nunca antes del actual ni del siguiente (ya anunciados).
    var minPos = _firstMovableIndex(result);

    for (final item in newItems) {
      final lastOwnPlayed = result.lastIndexWhere(
          (m) => m.tournamentId == item.tournamentId && m.isPlayed);
      if (lastOwnPlayed + 1 > minPos) minPos = lastOwnPlayed + 1;

      var pos = -1;
      for (var p = minPos; p <= result.length; p++) {
        final prev = p > 0 ? result[p - 1] : null;
        final next = p < result.length ? result[p] : null;
        if (!_conflict(prev, item) && !_conflict(item, next)) {
          pos = p;
          break;
        }
      }
      if (pos == -1) pos = result.length;

      result.insert(pos, item);
      minPos = pos + 1;
    }
    return result;
  }
}
