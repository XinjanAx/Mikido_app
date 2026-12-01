import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../fixtures/presentation/providers/fixture_provider.dart'
    show matchesStreamProvider;
import '../../../standings/domain/entities/standing_entity.dart';
import '../../../standings/domain/services/tiebreak_detector.dart';
import '../../../standings/presentation/providers/standing_provider.dart';
import '../../../standings/presentation/widgets/tiebreak_resolution_dialog.dart';
import '../../domain/entities/tournament_entity.dart';
import '../providers/tournament_provider.dart';

/// "Finalizar categoría" (vista de la categoría, solo admin). Aparece
/// cuando ya no quedan encuentros pendientes:
/// - eliminación: la Final jugada y, si existe, también el 3er puesto (si
///   falta, se avisa en vez de ocultar el botón sin explicación);
/// - liga: todos los encuentros jugados; si hay empates sin resolver
///   (mismos puntos y diferencia), primero se resuelven a mano.
class FinalizeCategoryCard extends ConsumerWidget {
  const FinalizeCategoryCard({super.key, required this.tournament});

  final TournamentEntity tournament;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (tournament.isFinished || tournament.isDraft) {
      return const SizedBox.shrink();
    }
    final isElimination =
        tournament.mode == AppConstants.tournamentModeElimination;
    final matches =
        ref.watch(matchesStreamProvider(tournament.id)).valueOrNull ?? const [];
    final thirdPlace =
        matches.where((m) => m.round == 'Tercer puesto').firstOrNull;
    final main = matches.where((m) => m.round != 'Tercer puesto').toList();
    // En eliminación no basta "todo lo cargado está jugado" (el cuadro
    // pudo quedar esperando una ronda): hace falta la Final.
    final mainComplete = main.isNotEmpty &&
        main.every((m) => m.isFinished) &&
        (!isElimination || main.any((m) => m.round == 'Final'));
    final needsThird =
        isElimination && thirdPlace != null && !thirdPlace.isFinished;

    if (!mainComplete) return const SizedBox.shrink();

    if (needsThird) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.warning.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.warning),
          ),
          child: Row(
            children: [
              const Icon(Icons.military_tech_outlined,
                  color: AppColors.warning),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Falta el partido por el tercer puesto '
                  '(${thirdPlace.homePlayerName} vs '
                  '${thirdPlace.awayPlayerName}) para poder finalizar la '
                  'categoría.',
                  style: AppTextStyles.bodySmall,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final standings =
        ref.watch(standingsStreamProvider(tournament.id)).valueOrNull ??
            const <StandingEntity>[];
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: SizedBox(
        height: 50,
        child: ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: AppColors.success),
          onPressed: () =>
              _confirmFinalize(context, ref, standings, isElimination),
          icon: const Icon(Icons.flag_outlined),
          label: const Text('FINALIZAR CATEGORÍA',
              style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: 1)),
        ),
      ),
    );
  }

  /// Sin empates: confirmar y finalizar. Con empates en liga: el diálogo
  /// de desempate ("Guardar y finalizar") ya es la confirmación. En
  /// eliminación no se buscan empates (compararía jugadores que nunca se
  /// enfrentaron).
  Future<void> _confirmFinalize(
    BuildContext context,
    WidgetRef ref,
    List<StandingEntity> standings,
    bool isElimination,
  ) async {
    final tied =
        isElimination ? const <TiedGroup>[] : detectTiedGroups(standings);

    if (tied.isEmpty) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Finalizar categoría'),
          content: const Text('Ya no se podrán registrar ni corregir '
              'resultados. ¿Confirmas que la categoría terminó?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style:
                  ElevatedButton.styleFrom(backgroundColor: AppColors.success),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Finalizar'),
            ),
          ],
        ),
      );
      if (ok == true) await _finalize(ref);
      return;
    }

    if (!context.mounted) return;
    final resolution = await showTiebreakResolutionDialog(context, tied);
    if (resolution == null) return;
    for (final entry in resolution.entries) {
      final standing = standings.firstWhere((s) => s.id == entry.key);
      await ref.read(saveManualRankUseCaseProvider)(standing, entry.value);
    }
    await _finalize(ref);
  }

  Future<void> _finalize(WidgetRef ref) async {
    final current = ref.read(tournamentByIdProvider(tournament.id));
    if (current == null) return;
    await ref.read(tournamentsProvider.notifier).updateTournament(
          current.copyWith(status: AppConstants.statusFinished),
        );
  }
}
