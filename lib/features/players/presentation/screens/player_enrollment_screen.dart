import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:torneo_app/core/constants/route_constants.dart';
import 'package:torneo_app/core/sync/sync_engine_provider.dart';
import 'package:torneo_app/core/theme/app_colors.dart';
import 'package:torneo_app/features/fixtures/presentation/providers/fixture_provider.dart';
import 'package:torneo_app/features/players/presentation/providers/player_provider.dart';
import 'package:torneo_app/features/tournaments/presentation/providers/tournament_provider.dart';
import 'package:torneo_app/features/tournaments/presentation/widgets/category_color_widgets.dart';

class PlayerEnrollmentScreen extends ConsumerStatefulWidget {
  final String tournamentId;
  const PlayerEnrollmentScreen({required this.tournamentId});

  @override
  ConsumerState<PlayerEnrollmentScreen> createState() =>
      PlayerEnrollmentScreenState();
}

class PlayerEnrollmentScreenState
    extends ConsumerState<PlayerEnrollmentScreen> {
  String _searchQuery = '';
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _unenroll(String playerId, String playerName) async {
    // No se puede quitar la inscripción de alguien que ya tiene
    // encuentros generados en este torneo — desinscribirlo dejaría esos
    // partidos con un jugador que ya no está inscrito.
    final matches = await ref
        .read(fixtureLocalDataSourceProvider)
        .getMatchesByTournament(widget.tournamentId);
    final hasMatches = matches
        .any((m) => m.homePlayerId == playerId || m.awayPlayerId == playerId);

    if (hasMatches) {
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (_) => AlertDialog(
            title: const Text('No se puede desinscribir'),
            content: Text(
              '"$playerName" ya tiene encuentros generados en esta categoría. '
              'No se puede quitar su inscripción.',
            ),
            actions: [
              ElevatedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Entendido'),
              ),
            ],
          ),
        );
      }
      return;
    }

    final success = await ref.read(playersProvider.notifier).unenrollPlayer(
          playerId: playerId,
          tournamentId: widget.tournamentId,
        );
    if (success) {
      ref.invalidate(playersByTournamentProvider(widget.tournamentId));
    } else if (mounted) {
      final error = ref.read(playersProvider).errorMessage;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Error al desinscribir: ${error ?? ''}')),
      );
    }
  }

  Future<void> _enroll(String playerId) async {
    final success = await ref.read(playersProvider.notifier).enrollPlayer(
          playerId: playerId,
          tournamentId: widget.tournamentId,
        );
    if (success) {
      ref.invalidate(playersByTournamentProvider(widget.tournamentId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final allPlayers = ref.watch(playersProvider).players;
    final enrolledAsync =
        ref.watch(playersByTournamentProvider(widget.tournamentId));
    final tournament = ref.watch(tournamentByIdProvider(widget.tournamentId));

    // Filtrar jugadores disponibles por búsqueda
    final availablePlayers = allPlayers.where((p) {
      if (_searchQuery.isEmpty) return true;
      final q = _searchQuery.toLowerCase();
      return p.name.toLowerCase().contains(q) ||
          (p.guildAcronym?.toLowerCase().contains(q) ?? false) ||
          (p.email?.toLowerCase().contains(q) ?? false);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        flexibleSpace:
            CategoryHeaderGradient(tournamentId: widget.tournamentId),
        title: Text(tournament != null
            ? 'Participantes - ${tournament.name}'
            : 'Participantes de la categoría'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Actualizar',
            onPressed: () async {
              await ref.read(syncEngineProvider).trySync();
              ref.invalidate(playersByTournamentProvider(widget.tournamentId));
            },
          ),
        ],
      ),
      body: Column(
        children: [
          const SizedBox(height: 8),

          // Buscador
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _searchController,
              onChanged: (v) => setState(() => _searchQuery = v),
              decoration: InputDecoration(
                hintText: 'Buscar participante...',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () {
                          _searchController.clear();
                          setState(() => _searchQuery = '');
                        },
                      )
                    : null,
              ),
            ),
          ),

          const SizedBox(height: 8),

          // Lista
          Expanded(
            child: enrolledAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('Error: $e')),
              data: (enrolled) {
                final enrolledIds = enrolled.map((p) => p.id).toSet();
                final inscritos = enrolled.where((p) {
                  return _searchQuery.isEmpty ||
                      p.name
                          .toLowerCase()
                          .contains(_searchQuery.toLowerCase()) ||
                      (p.guildAcronym
                              ?.toLowerCase()
                              .contains(_searchQuery.toLowerCase()) ??
                          false) ||
                      (p.email
                              ?.toLowerCase()
                              .contains(_searchQuery.toLowerCase()) ??
                          false);
                }).toList();
                final disponibles = availablePlayers
                    .where((p) => !enrolledIds.contains(p.id))
                    .toList();

                return ListView(
                  padding: const EdgeInsets.only(bottom: 88),
                  children: [
                    // ── Inscritos ──
                    Container(
                      color: AppColors.surfaceVariant,
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
                      child: Row(
                        children: [
                          const Text(
                            'INSCRITOS',
                            style: TextStyle(
                              color: AppColors.accent,
                              fontWeight: FontWeight.w700,
                              fontSize: 11,
                              letterSpacing: 1,
                            ),
                          ),
                          const Spacer(),
                          Text(
                            '${inscritos.length} inscrito(s)',
                            style: TextStyle(
                              color: AppColors.grey400,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (inscritos.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        child: Text(
                          'Sin participantes',
                          style:
                              TextStyle(color: AppColors.grey600, fontSize: 13),
                        ),
                      )
                    else
                      ..._withDividers(inscritos.map((p) => ListTile(
                            leading: CircleAvatar(
                              backgroundColor: Colors.green.withOpacity(0.15),
                              child: Text(
                                p.name[0].toUpperCase(),
                                style: const TextStyle(color: Colors.green),
                              ),
                            ),
                            title: Text(p.nameWithAcronym),
                            subtitle: p.email != null ? Text(p.email!) : null,
                            trailing: IconButton(
                              icon: const Icon(Icons.remove_circle_outline,
                                  color: Colors.red, size: 20),
                              tooltip: 'Desinscribir',
                              onPressed: () => _unenroll(p.id, p.name),
                            ),
                          ))),
                    const Divider(height: 1),

                    // ── Disponibles (no inscritos) ──
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                      child: Text(
                        'DISPONIBLES',
                        style: TextStyle(
                          color: AppColors.grey400,
                          fontWeight: FontWeight.w700,
                          fontSize: 11,
                          letterSpacing: 1,
                        ),
                      ),
                    ),

                    ..._withDividers(disponibles.map((p) => ListTile(
                          leading: CircleAvatar(
                            backgroundColor: Colors.blueGrey.withOpacity(0.15),
                            child: Text(
                              p.name[0].toUpperCase(),
                              style: const TextStyle(color: Colors.blueGrey),
                            ),
                          ),
                          title: Text(p.nameWithAcronym),
                          subtitle: p.email != null ? Text(p.email!) : null,
                          trailing: TextButton(
                            onPressed: () => _enroll(p.id),
                            child: const Text('Inscribir'),
                          ),
                        ))),

                    if (disponibles.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(
                          allPlayers.isEmpty
                              ? 'Todavía no hay jugadores registrados en el club'
                              : _searchQuery.isNotEmpty
                                  ? 'Ningún jugador coincide con la búsqueda'
                                  : 'Todos los participantes están inscritos',
                          style:
                              TextStyle(color: AppColors.grey600, fontSize: 13),
                          textAlign: TextAlign.center,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(RouteConstants.playerCreate),
        icon: const Icon(Icons.person_add_outlined),
        label: const Text('Nuevo participante'),
      ),
    );
  }
}

/// Línea divisoria entre cada participante (de lado a lado), para que se vea
/// claro a qué nombre corresponde cada botón "Inscribir"/"Desinscribir".
List<Widget> _withDividers(Iterable<Widget> tiles) => [
      for (final tile in tiles) ...[
        tile,
        Divider(height: 1, thickness: 1, color: AppColors.border),
      ],
    ];
