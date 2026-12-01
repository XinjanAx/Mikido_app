import '../entities/standing_entity.dart';

/// Un grupo de 2+ jugadores empatados en puntos y diferencia (los dos
/// criterios de [orden ya aplicados en la consulta de standings]) — no hay
/// forma automática de decidir quién queda arriba, así que el admin lo
/// resuelve a mano antes de finalizar el torneo.
class TiedGroup {
  final String? groupLabel;
  final List<StandingEntity> members;

  const TiedGroup({this.groupLabel, required this.members});
}

/// Detecta empates sin resolver en una lista de posiciones ya ordenada
/// (puntos desc, diferencia desc), comparando a todos los jugadores entre
/// sí (liga).
List<TiedGroup> detectTiedGroups(List<StandingEntity> standings) {
  final buckets = <String, List<StandingEntity>>{};
  for (final s in standings) {
    final key = '${s.points}|${s.goalDifference}';
    buckets.putIfAbsent(key, () => []).add(s);
  }

  final tied = <TiedGroup>[];
  for (final members in buckets.values) {
    if (members.length < 2) continue;
    tied.add(TiedGroup(members: members));
  }

  // El empate por el puesto más alto se muestra primero.
  tied.sort((a, b) => b.members.first.points.compareTo(a.members.first.points));
  return tied;
}
