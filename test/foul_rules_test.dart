import 'package:flutter_test/flutter_test.dart';
import 'package:torneo_app/features/fixtures/domain/entities/match_entity.dart';
import 'package:torneo_app/features/fixtures/domain/services/foul_rules.dart';

MatchEntity m(String id, String home, String away,
        {int hf = 0, int af = 0, String status = 'pending'}) =>
    MatchEntity(
      id: id,
      tournamentId: 't',
      homePlayerId: home,
      awayPlayerId: away,
      homePlayerName: home,
      awayPlayerName: away,
      status: status,
      homeFouls: hf,
      awayFouls: af,
    );

void main() {
  test('3 faltas en un encuentro = descalificado; 2 no', () {
    final dq = FoulRules.disqualifiedPlayers([
      m('1', 'ana', 'pedro', af: 3),
      m('2', 'luis', 'rosa', hf: 2, af: 1),
    ]);
    expect(dq, {'pedro'});
  });

  test('las faltas no se suman entre encuentros', () {
    final dq = FoulRules.disqualifiedPlayers([
      m('1', 'ana', 'pedro', af: 2),
      m('2', 'pedro', 'luis', hf: 2),
    ]);
    expect(dq, isEmpty);
  });

  test('liga anula todos los encuentros del descalificado; eliminación no',
      () {
    final dq = {'pedro'};
    final played = m('1', 'ana', 'pedro', status: 'finished');
    final other = m('2', 'ana', 'luis', status: 'finished');
    expect(FoulRules.isAnnulled(played, dq, 'league'), isTrue);
    expect(FoulRules.isAnnulled(other, dq, 'league'), isFalse);
    expect(FoulRules.isAnnulled(played, dq, 'elimination'), isFalse);
  });

  test('W.O.: se mantiene el marcador si el rival ya ganaba', () {
    final wo = FoulRules.walkoverScore(home: 5, away: 2, homeDisqualified: false);
    expect((wo.home, wo.away), (5, 2));
  });

  test('W.O.: si el rival no ganaba, 1 punto más que el descalificado', () {
    expect(
        FoulRules.walkoverScore(home: 4, away: 1, homeDisqualified: true),
        (home: 4, away: 5));
    expect(
        FoulRules.walkoverScore(home: 0, away: 0, homeDisqualified: false),
        (home: 1, away: 0));
    expect(
        FoulRules.walkoverScore(home: 3, away: 3, homeDisqualified: false),
        (home: 4, away: 3));
  });
}
