import 'package:dartz/dartz.dart' show Either;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_constants.dart';
import '../../../../core/errors/failures.dart';
import '../../../../core/theme/category_colors.dart';
import '../../domain/entities/tournament_entity.dart';
import '../../../../core/constants/route_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/widgets/loading_widget.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../fixtures/presentation/providers/fixture_provider.dart'
    show fixtureRepositoryProvider, matchesStreamProvider;
import '../../../mesas/presentation/providers/mesa_provider.dart'
    show mesaByIdProvider;
import '../../../mesas/presentation/widgets/mesa_next_match_card.dart';
import '../../../standings/presentation/providers/podium_provider.dart';
import '../../../standings/presentation/widgets/podium_widgets.dart';
import '../providers/tournament_provider.dart';
import '../widgets/category_color_widgets.dart';
import '../widgets/finalize_category_card.dart';

class TournamentDetailScreen extends ConsumerWidget {
  final String tournamentId;

  const TournamentDetailScreen({super.key, required this.tournamentId});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tournament = ref.watch(tournamentByIdProvider(tournamentId));
    final isAdmin = ref.watch(isAdminProvider);
    final hasMatches = ref
            .watch(matchesStreamProvider(tournamentId))
            .valueOrNull
            ?.isNotEmpty ??
        false;
    final podium = ref.watch(podiumProvider(tournamentId));

    if (tournament == null) {
      final isLoading = ref.watch(tournamentsProvider).isLoading;
      return Scaffold(
        appBar: AppBar(),
        body: Center(
          child: isLoading
              ? const LoadingWidget()
              : const Text('Categoría no encontrada'),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        flexibleSpace: CategoryHeaderGradient(tournamentId: tournamentId),
        title: Text(tournament.name),
        actions: [
          if (isAdmin)
            IconButton(
              icon: const Icon(Icons.edit_outlined),
              tooltip: hasMatches
                  ? 'No se puede editar: ya hay encuentros generados'
                  : 'Editar categoría',
              onPressed: () {
                if (hasMatches) {
                  showDialog<void>(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: const Text('No se puede editar'),
                      content: const Text(
                        'Esta categoría ya tiene encuentros generados. Para '
                        'editarlo (por ejemplo, cambiar la modalidad), '
                        'primero elimina los encuentros desde la pantalla '
                        'de Encuentros.',
                      ),
                      actions: [
                        ElevatedButton(
                          onPressed: () => Navigator.pop(context),
                          child: const Text('Entendido'),
                        ),
                      ],
                    ),
                  );
                  return;
                }
                context.push(
                  RouteConstants.tournamentEdit.replaceAll(':id', tournamentId),
                  extra: tournament,
                );
              },
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          // Info general
          _SectionCard(
            title: 'Información',
            child: Column(
              children: [
                if (tournament.mesaId != null)
                  _InfoRow(
                    label: 'Mesa',
                    value:
                        ref.watch(mesaByIdProvider(tournament.mesaId!))?.name ??
                            '—',
                  ),
                _InfoRow(label: 'Modalidad', value: tournament.modeLabel),
                _InfoRow(
                  label: 'Estado',
                  value: tournament.isDraft && hasMatches
                      ? 'Lista para iniciar'
                      : tournament.statusLabel,
                ),
                if (tournament.description != null)
                  _InfoRow(
                      label: 'Descripción', value: tournament.description!),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Iniciar categoría / Quitar del orden de la mesa.
          if (isAdmin && tournament.mesaId != null && !tournament.isFinished)
            _StartCategoryCard(tournament: tournament),

          // Finalizar categoría (cuando ya no quedan encuentros pendientes).
          if (isAdmin) FinalizeCategoryCard(tournament: tournament),

          // Podio (solo con la categoría finalizada).
          if (podium.isNotEmpty) ...[
            PodiumCard(podium: podium),
            const SizedBox(height: 12),
          ],

          // Orden de la mesa (con el siguiente encuentro a jugar).
          if (tournament.mesaId != null) ...[
            MesaNextMatchCard(mesaId: tournament.mesaId!),
            const SizedBox(height: 12),
          ],

          // Acciones rápidas
          Text('Módulos', style: AppTextStyles.titleMedium),
          const SizedBox(height: 12),
          _buildActionGrid(context, isAdmin, tournament.mode),
        ],
      ),
    );
  }

  Widget _buildActionGrid(BuildContext context, bool isAdmin, String mode) {
    final isElimination = mode == AppConstants.tournamentModeElimination;
    final actions = [
      if (isAdmin)
        _QuickAction(
          icon: Icons.people_outline,
          label: 'Participantes',
          color: AppColors.info,
          onTap: () => context.push(
            RouteConstants.playerEnroll.replaceAll(':id', tournamentId),
          ),
        ),
      _QuickAction(
        icon: Icons.account_tree_outlined,
        label: 'Encuentros',
        color: AppColors.warning,
        onTap: () => context.push(
          RouteConstants.fixtures.replaceAll(':id', tournamentId),
        ),
      ),
      _QuickAction(
        icon: isElimination
            ? Icons.account_tree_outlined
            : Icons.leaderboard_outlined,
        label: 'Posiciones',
        color: AppColors.success,
        onTap: () => context.push(
          (isElimination ? RouteConstants.bracket : RouteConstants.standings)
              .replaceAll(':id', tournamentId),
        ),
      ),
      if (isAdmin)
        _QuickAction(
          icon: Icons.picture_as_pdf_outlined,
          label: 'Reportes',
          color: AppColors.accent,
          onTap: () => context.push(
            RouteConstants.reports.replaceAll(':id', tournamentId),
          ),
        ),
    ];

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      childAspectRatio: 1.4,
      children: actions.map((a) => _QuickActionCard(action: a)).toList(),
    );
  }
}

class _SectionCard extends StatelessWidget {
  final String title;
  final Widget child;

  const _SectionCard({required this.title, required this.child});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: AppTextStyles.titleMedium),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label,
                style:
                    AppTextStyles.bodySmall.copyWith(color: AppColors.grey400)),
          ),
          Expanded(
            child: Text(value, style: AppTextStyles.bodyMedium),
          ),
        ],
      ),
    );
  }
}

class _QuickAction {
  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _QuickAction({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });
}

class _QuickActionCard extends StatelessWidget {
  final _QuickAction action;

  const _QuickActionCard({required this.action});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: action.onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: action.color.withOpacity(0.15),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(action.icon, color: action.color, size: 24),
              ),
              const SizedBox(height: 10),
              Text(action.label,
                  style: AppTextStyles.titleMedium,
                  textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Iniciar categoría": con los encuentros ya generados, la categoría pasa a
/// En curso y sus encuentros entran al orden de la mesa (turnos rotativos).
/// "Quitar del orden": la devuelve a Borrador mientras no se haya jugado
/// ningún encuentro.
class _StartCategoryCard extends ConsumerStatefulWidget {
  final TournamentEntity tournament;

  const _StartCategoryCard({required this.tournament});

  @override
  ConsumerState<_StartCategoryCard> createState() => _StartCategoryCardState();
}

class _StartCategoryCardState extends ConsumerState<_StartCategoryCard> {
  bool _busy = false;

  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
    required Color color,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: color),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return ok ?? false;
  }

  Future<void> _run(
      Future<Either<Failure, void>> Function() action, String okText) async {
    setState(() => _busy = true);
    final result = await action();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(result.fold((f) => f.message, (_) => okText)),
      backgroundColor: result.isLeft() ? AppColors.error : AppColors.success,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tournament;
    final matches =
        ref.watch(matchesStreamProvider(t.id)).valueOrNull ?? const [];
    final real = matches.where((m) => !m.isBye).toList();
    final anyPlayed = real.any((m) => m.isFinished);
    final mesaName = ref.watch(mesaByIdProvider(t.mesaId!))?.name ?? 'la mesa';
    final color = CategoryColors.parse(t.color) ?? AppColors.primary;
    final repo = ref.read(fixtureRepositoryProvider);

    Widget card({required Widget child}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Card(
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(color: color.withValues(alpha: 0.6)),
            ),
            child: Padding(padding: const EdgeInsets.all(16), child: child),
          ),
        );

    if (t.isDraft) {
      if (real.isEmpty) {
        return card(
          child: Row(children: [
            Icon(Icons.info_outline, color: AppColors.grey400),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Genera los encuentros en Encuentros para poder iniciar la '
                'categoría.',
                style: AppTextStyles.bodyMedium,
              ),
            ),
          ]),
        );
      }
      return card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Lista para iniciar',
                style: AppTextStyles.titleMedium
                    .copyWith(color: color, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(
              'Tiene ${real.length} encuentros generados que todavía no '
              'están en el orden de $mesaName.',
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.grey400),
            ),
            const SizedBox(height: 12),
            SizedBox(
              height: 50,
              child: ElevatedButton.icon(
                style: ElevatedButton.styleFrom(
                  backgroundColor: color,
                  foregroundColor: color.computeLuminance() > 0.5
                      ? Colors.black
                      : Colors.white,
                ),
                onPressed: _busy
                    ? null
                    : () async {
                        final ok = await _confirm(
                          title: 'Iniciar ${t.name}',
                          message: 'Sus ${real.length} encuentros se '
                              'agregarán al orden de $mesaName, '
                              'intercalados con las categorías en curso. '
                              'El encuentro actual y el siguiente no se '
                              'mueven.\n\nSi ordenaste la mesa a mano, los '
                              'demás pendientes se vuelven a ordenar '
                              'automáticamente.',
                          confirmLabel: 'Iniciar',
                          color: color,
                        );
                        if (ok) {
                          await _run(() => repo.startCategory(t.id),
                              '${t.name} iniciada');
                        }
                      },
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.play_arrow_rounded),
                label: const Text('INICIAR CATEGORÍA',
                    style: TextStyle(
                        fontWeight: FontWeight.w700, letterSpacing: 1)),
              ),
            ),
          ],
        ),
      );
    }

    // En curso sin nada jugado: se puede volver a borrador.
    if (t.isActive && real.isNotEmpty && !anyPlayed) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: OutlinedButton.icon(
          onPressed: _busy
              ? null
              : () async {
                  final ok = await _confirm(
                    title: 'Quitar del orden',
                    message: '${t.name} vuelve a Borrador y sus encuentros '
                        'salen del orden de $mesaName. Podrás iniciarla de '
                        'nuevo cuando quieras.',
                    confirmLabel: 'Quitar',
                    color: AppColors.warning,
                  );
                  if (ok) {
                    await _run(() => repo.unstartCategory(t.id),
                        '${t.name} quitada del orden');
                  }
                },
          icon: const Icon(Icons.remove_circle_outline),
          label: const Text('Quitar del orden de la mesa'),
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.warning,
            side: const BorderSide(color: AppColors.warning, width: 1.5),
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}
