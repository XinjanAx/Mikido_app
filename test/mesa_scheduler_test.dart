import 'package:flutter_test/flutter_test.dart';
import 'package:torneo_app/core/constants/app_constants.dart';
import 'package:torneo_app/features/fixtures/data/services/fixture_generator.dart';
import 'package:torneo_app/features/mesas/domain/services/mesa_scheduler.dart';

ScheduleItem item(String id, String cat, String a, String b,
        {String? round, bool played = false}) =>
    ScheduleItem(
      id: id,
      tournamentId: cat,
      round: round ?? 'R',
      homePlayerId: a,
      awayPlayerId: b,
      isPlayed: played,
    );

/// Cantidad de pares de turnos consecutivos que comparten competidor.
int consecutiveConflicts(List<ScheduleItem> q) {
  var n = 0;
  for (var i = 1; i < q.length; i++) {
    if (q[i].sharesPlayerWith(q[i - 1])) n++;
  }
  return n;
}

List<ScheduleItem> leagueItems(String cat, List<String> players) {
  final matches = FixtureGenerator.generate(
    tournamentId: cat,
    mode: AppConstants.tournamentModeLeague,
    playerIds: players,
    playerNames: players,
  );
  return [
    for (final m in matches)
      item(m.id, cat, m.homePlayerId, m.awayPlayerId, round: m.round),
  ];
}

void main() {
  group('rotate (turnos rotativos por categoría)', () {
    test('una liga sola en una mesa vacía: nadie combate dos seguidos', () {
      final league = leagueItems('A', ['a1', 'a2', 'a3', 'a4', 'a5', 'a6']);
      final q = MesaScheduler.rotate(queue: const [], newItems: league);
      expect(q.length, league.length);
      expect(consecutiveConflicts(q), 0);
    });

    test('una categoría casi terminada no queda atrapada detrás de una nueva',
        () {
      // Caso real: Test (eliminación) con 2 semis pendientes + Cat 2 (liga).
      final queue = [
        item('c1', 'E', 'a', 'b', played: true),
        item('s1', 'E', 'a', 'c', round: 'Semifinal'),
        item('s2', 'E', 'd', 'e', round: 'Semifinal'),
      ];
      final big = leagueItems('L', ['l1', 'l2', 'l3', 'l4', 'l5', 'l6']);
      final q = MesaScheduler.rotate(queue: queue, newItems: big);
      // Las dos semis son el actual y el siguiente: quedan primeras.
      expect(q.take(3).map((m) => m.id), ['c1', 's1', 's2']);
      expect(q.length, queue.length + big.length);
    });

    test('dos categorías nuevas se alternan y la chica termina pronto', () {
      final small = [
        item('e1', 'E', 'a', 'b', round: 'Semifinal'),
        item('e2', 'E', 'c', 'd', round: 'Semifinal'),
      ];
      final big = leagueItems('L', ['l1', 'l2', 'l3', 'l4', 'l5', 'l6']);
      final q1 = MesaScheduler.rotate(queue: const [], newItems: small);
      // Primero ya hay 2 pendientes (actual y siguiente fijos); sumamos más
      // de la chica para ver la alternancia.
      final more = [
        ...q1,
        item('e3', 'E', 'f', 'g', round: 'Semifinal'),
        item('e4', 'E', 'h', 'i', round: 'Semifinal'),
      ];
      final q = MesaScheduler.rotate(queue: more, newItems: big);
      final lastSmall = q.lastIndexWhere((m) => m.tournamentId == 'E');
      // Sin nada jugado todo se rota: E, L, E, L, E, L, E → la chica
      // termina en el 7º turno, no al final de la liga.
      expect(lastSmall, lessThanOrEqualTo(6));
      expect(consecutiveConflicts(q), 0);
    });

    test('tres categorías avanzan parejas', () {
      final a = leagueItems('A', ['a1', 'a2', 'a3', 'a4']);
      final b = leagueItems('B', ['b1', 'b2', 'b3', 'b4']);
      final c = leagueItems('C', ['c1', 'c2', 'c3', 'c4']);
      var q = MesaScheduler.rotate(queue: const [], newItems: a);
      q = MesaScheduler.rotate(queue: q, newItems: b);
      q = MesaScheduler.rotate(queue: q, newItems: c);
      // En los primeros 9 turnos hay encuentros de las tres.
      final first = q.take(9).map((m) => m.tournamentId).toSet();
      expect(first, {'A', 'B', 'C'});
      expect(consecutiveConflicts(q), 0);
    });

    test('lo jugado, el actual y el siguiente no se mueven', () {
      final queue = [
        item('p1', 'A', 'x', 'y', played: true),
        item('n1', 'A', 'z', 'w'), // actual
        item('n2', 'A', 'x', 'v'), // siguiente
        item('n3', 'A', 'z', 'y'),
      ];
      final b = leagueItems('B', ['b1', 'b2', 'b3', 'b4']);
      final q = MesaScheduler.rotate(queue: queue, newItems: b);
      expect(q.take(3).map((m) => m.id), ['p1', 'n1', 'n2']);
    });

    test('sin nada jugado, también se reordenan los dos primeros', () {
      // Mesa que todavía no empezó: no hay actual ni siguiente que fijar.
      final queue = [
        item('a1', 'A', 'x', 'y'),
        item('a2', 'A', 'z', 'w'),
        item('a3', 'A', 'x', 'w'),
      ];
      final b = [item('b1', 'B', 'k', 'l')];
      final q = MesaScheduler.rotate(queue: queue, newItems: b);
      // B entra en el turno 2 (rotación A, B, A...), antes que a2.
      expect(q.map((m) => m.id).take(2), ['a1', 'b1']);
    });

    test('jornadas de liga en orden', () {
      final league = leagueItems('A', ['a1', 'a2', 'a3', 'a4']);
      final q = MesaScheduler.rotate(queue: const [], newItems: league);
      final rounds = q.map((m) => m.round!).toList();
      final firstIdx = {
        for (final r in rounds.toSet()) r: rounds.indexOf(r),
      };
      final sorted = [...firstIdx.keys]..sort();
      final byAppearance = [...firstIdx.keys]
        ..sort((x, y) => firstIdx[x]!.compareTo(firstIdx[y]!));
      expect(byAppearance, sorted);
    });
  });
  group('insertEarliest (ronda nueva de eliminación)', () {
    test('la semifinal va en el primer hueco con descanso', () {
      final queue = [
        item('q1', 'E', 'a', 'b', played: true),
        item('q2', 'E', 'c', 'd', played: true), // ganan a y c
        item('l1', 'L', 'x', 'y'),
        item('l2', 'L', 'z', 'w'),
      ];
      final semi = item('s1', 'E', 'a', 'c', round: 'Semifinal');
      final q = MesaScheduler.insertEarliest(queue: queue, newItems: [semi]);
      // l1 (actual) y l2 (siguiente) no se mueven: va después.
      expect(q.map((m) => m.id), ['q1', 'q2', 'l1', 'l2', 's1']);
    });

    test('sin otros encuentros en la mesa se relaja la regla y va al final', () {
      final queue = [
        item('s1', 'E', 'a', 'b', played: true),
        item('s2', 'E', 'c', 'd', played: true),
      ];
      final fin = item('f', 'E', 'a', 'c', round: 'Final');
      final third = item('t', 'E', 'b', 'd', round: 'Tercer puesto');
      final q = MesaScheduler.insertEarliest(
          queue: queue, newItems: [third, fin]);
      expect(q.map((m) => m.id), ['s1', 's2', 't', 'f']);
    });

    test('nunca antes de un encuentro ya jugado de su categoría', () {
      // Resultado cargado fuera de orden: q2 (jugado) está detrás de l1
      // (pendiente). La semifinal no puede ir antes de q2.
      final queue = [
        item('q1', 'E', 'a', 'b', played: true),
        item('l1', 'L', 'x', 'y'),
        item('q2', 'E', 'c', 'd', played: true),
        item('l2', 'L', 'z', 'w'),
        item('l3', 'L', 'x', 'z'),
      ];
      final semi = item('s1', 'E', 'a', 'c', round: 'Semifinal');
      final q = MesaScheduler.insertEarliest(queue: queue, newItems: [semi]);
      expect(q.indexWhere((m) => m.id == 's1'),
          greaterThan(q.indexWhere((m) => m.id == 'q2')));
      expect(consecutiveConflicts(q), 0);
    });

    test('los encuentros existentes no cambian su orden relativo', () {
      final queue = [
        item('q1', 'E', 'a', 'b', played: true),
        item('l1', 'L', 'x', 'y'),
        item('l2', 'L', 'z', 'w'),
        item('l3', 'L', 'x', 'z'),
      ];
      final q = MesaScheduler.insertEarliest(
          queue: queue,
          newItems: [item('n1', 'E', 'a', 'k'), item('n2', 'E', 'm', 'n')]);
      expect(q.where((m) => m.tournamentId == 'L').map((m) => m.id),
          ['l1', 'l2', 'l3']);
      expect(q.indexOf(q.firstWhere((m) => m.id == 'n1')),
          lessThan(q.indexOf(q.firstWhere((m) => m.id == 'n2'))));
    });
  });
}
