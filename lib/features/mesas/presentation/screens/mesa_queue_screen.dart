import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/route_constants.dart';
import '../../../../core/sync/sync_engine_provider.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/category_colors.dart';
import '../../../../core/widgets/empty_state_widget.dart';
import '../../../../core/widgets/loading_widget.dart';
import '../../../auth/presentation/providers/auth_provider.dart'
    show isAdminProvider;
import '../../../fixtures/domain/entities/match_entity.dart';
import '../../../fixtures/presentation/widgets/match_card_widget.dart'
    show MesaTurnBadge;
import '../../../players/presentation/providers/player_provider.dart'
    show playerAcronymsProvider;
import '../../../tournaments/presentation/providers/tournament_provider.dart';
import '../../../tournaments/presentation/widgets/category_color_widgets.dart';
import '../providers/mesa_provider.dart';

/// Orden de encuentros de la mesa: todas sus categorías mezcladas en un
/// solo turno global. El orden lo arma el algoritmo (turnos rotativos, ver
/// MesaScheduler) y un admin puede ajustarlo a mano con "Editar orden"
/// (arrastrar y soltar). Los resultados se cargan desde Mesa en vivo o
/// Encuentros de cada categoría (tocar un encuentro lleva ahí).
class MesaQueueScreen extends ConsumerStatefulWidget {
  final String mesaId;

  const MesaQueueScreen({super.key, required this.mesaId});

  @override
  ConsumerState<MesaQueueScreen> createState() => _MesaQueueScreenState();
}

class _MesaQueueScreenState extends ConsumerState<MesaQueueScreen> {
  bool _hidePlayed = false;

  /// Modo edición: copia de trabajo de los encuentros que se pueden mover
  /// (null = no se está editando).
  List<MatchEntity>? _draft;

  /// Lo que no se mueve: jugados y el encuentro actual (en su orden).
  List<MatchEntity> _fixed = const [];
  bool _saving = false;

  /// Separa la cola en lo fijo y lo que se puede mover (mismas reglas que
  /// el orden automático, salvo que a mano el siguiente sí se puede mover:
  /// solo el actual queda fijo).
  ({List<MatchEntity> fixed, List<MatchEntity> movable}) _split(
      List<MatchEntity> queue) {
    // Mesa sin ningún encuentro jugado: todavía no empezó, se mueve todo.
    if (!queue.any((m) => m.isFinished)) {
      return (fixed: const <MatchEntity>[], movable: [...queue]);
    }
    final fixed = <MatchEntity>[];
    final movable = <MatchEntity>[];
    var pendingSeen = 0;
    for (final m in queue) {
      if (m.isFinished) {
        fixed.add(m);
      } else if (pendingSeen < 1) {
        fixed.add(m);
        pendingSeen++;
      } else {
        movable.add(m);
      }
    }
    return (fixed: fixed, movable: movable);
  }

  void _startEditing(List<MatchEntity> queue) {
    final parts = _split(queue);
    setState(() {
      _fixed = parts.fixed;
      _draft = [...parts.movable];
    });
  }

  /// Fase de cada encuentro dentro de su categoría según el orden con que
  /// se empezó a editar (jornada 1 < jornada 2; cuartos < semis...).
  Map<String, int> _phaseRank(List<MatchEntity> list) {
    final rank = <String, int>{};
    final seen = <String, List<String>>{};
    for (final m in [..._fixed, ...list]) {
      final phases = seen.putIfAbsent(m.tournamentId, () => []);
      final round = m.round ?? '';
      if (!phases.contains(round)) phases.add(round);
      rank[m.id] = phases.indexOf(round);
    }
    return rank;
  }

  /// true si en [list] cada categoría sigue en orden de ronda/jornada.
  bool _keepsCategoryOrder(List<MatchEntity> list, Map<String, int> rank) {
    final lastRank = <String, int>{};
    for (final m in [..._fixed, ...list]) {
      final r = rank[m.id]!;
      if (r < (lastRank[m.tournamentId] ?? 0)) return false;
      lastRank[m.tournamentId] = r;
    }
    return true;
  }

  void _onReorder(int oldIndex, int newIndex) {
    final draft = _draft!;
    final rank = _phaseRank(draft);
    final moved = [...draft];
    if (newIndex > oldIndex) newIndex--;
    final item = moved.removeAt(oldIndex);
    moved.insert(newIndex, item);
    if (!_keepsCategoryOrder(moved, rank)) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text('No se puede: rompería el orden de rondas o jornadas '
            'de su categoría (por ejemplo, una final antes de su semifinal).'),
        backgroundColor: AppColors.error,
      ));
      return;
    }
    setState(() => _draft = moved);
  }

  /// Competidor que pelearía dos veces seguidas si [m] va en la posición
  /// [i] del borrador (null si no hay choque).
  String? _restWarning(int i) {
    final draft = _draft!;
    final m = draft[i];
    final prev = i > 0 ? draft[i - 1] : (_fixed.isEmpty ? null : _fixed.last);
    if (prev == null) return null;
    for (final id in [m.homePlayerId, m.awayPlayerId]) {
      if (id == prev.homePlayerId || id == prev.awayPlayerId) {
        return id == m.homePlayerId ? m.homePlayerName : m.awayPlayerName;
      }
    }
    return null;
  }

  Future<void> _save() async {
    final draft = _draft!;
    setState(() => _saving = true);
    final ok = await ref.read(mesaScheduleServiceProvider).saveManualOrder(
        widget.mesaId, [..._fixed, ...draft].map((m) => m.id).toList());
    if (!mounted) return;
    setState(() {
      _saving = false;
      if (ok) _draft = null;
    });
    if (ok) {
      unawaited(ref.read(syncEngineProvider).trySync());
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ok
          ? 'Orden guardado'
          : 'La cola cambió mientras editabas (se jugó o se generó un '
              'encuentro). Vuelve a editar.'),
      backgroundColor: ok ? AppColors.success : AppColors.error,
    ));
    if (!ok) setState(() => _draft = null);
  }

  Future<void> _cancel() async {
    setState(() => _draft = null);
  }

  @override
  Widget build(BuildContext context) {
    final mesa = ref.watch(mesaByIdProvider(widget.mesaId));
    final isAdmin = ref.watch(isAdminProvider);
    final queueAsync = ref.watch(mesaQueueProvider(widget.mesaId));
    final queue = queueAsync.valueOrNull ?? const <MatchEntity>[];
    final playedCount = queue.where((m) => m.isFinished).length;
    final editing = _draft != null;
    final canEdit = isAdmin && _split(queue).movable.length > 1;

    return PopScope(
      // Editando: atrás = cancelar la edición.
      canPop: !editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && editing) _cancel();
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(editing
              ? 'Editar orden'
              : mesa != null
                  ? 'Orden - ${mesa.name}'
                  : 'Orden de la mesa'),
          actions: editing
              ? [
                  TextButton(
                    onPressed: _saving ? null : _cancel,
                    child: const Text('Cancelar'),
                  ),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilledButton.icon(
                      onPressed: _saving ? null : _save,
                      icon: _saving
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.check),
                      label: const Text('Guardar'),
                    ),
                  ),
                ]
              : [
                  // Solo tiene sentido si ya hay encuentros jugados.
                  if (playedCount > 0)
                    IconButton(
                      icon: Icon(_hidePlayed
                          ? Icons.visibility_outlined
                          : Icons.visibility_off_outlined),
                      tooltip: _hidePlayed
                          ? 'Mostrar los $playedCount encuentros jugados'
                          : 'Ocultar los $playedCount encuentros jugados',
                      onPressed: () =>
                          setState(() => _hidePlayed = !_hidePlayed),
                    ),
                  if (canEdit)
                    IconButton(
                      icon: const Icon(Icons.swap_vert),
                      tooltip: 'Editar orden',
                      onPressed: () => _startEditing(queue),
                    ),
                ],
        ),
        body: editing ? _buildEditor() : _buildList(queueAsync),
      ),
    );
  }

  Widget _buildList(AsyncValue<List<MatchEntity>> queueAsync) {
    return queueAsync.when(
      loading: () => const LoadingWidget(message: 'Cargando orden...'),
      error: (e, _) => Center(child: Text('$e')),
      data: (queue) {
        if (queue.isEmpty) {
          return const EmptyStateWidget(
            icon: Icons.format_list_numbered,
            title: 'Sin encuentros',
            subtitle: 'Cuando se inicien las categorías de esta mesa, sus '
                'encuentros aparecerán aquí en orden.',
          );
        }

        final played = queue.where((m) => m.isFinished).length;
        final nextIdx = queue.indexWhere((m) => !m.isFinished);
        final visible =
            _hidePlayed ? queue.where((m) => !m.isFinished).toList() : queue;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Text(
                // Total final (incluye rondas de eliminación por generar).
                '$played de '
                '${ref.watch(mesaProjectedTotalProvider(widget.mesaId))} '
                'encuentros jugados',
                style:
                    AppTextStyles.bodySmall.copyWith(color: AppColors.grey400),
              ),
            ),
            Expanded(
              child: ListView.builder(
                padding: const EdgeInsets.only(bottom: 24),
                itemCount: visible.length,
                itemBuilder: (_, i) {
                  final m = visible[i];
                  final isNext = nextIdx != -1 && m.id == queue[nextIdx].id;
                  return _QueueTile(
                    match: m,
                    isNext: isNext,
                    onTap: () => context.push(RouteConstants.fixtures
                        .replaceAll(':id', m.tournamentId)),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }

  /// Modo edición: arriba (fijo, con candado) el encuentro actual;
  /// debajo, la lista que se arrastra. Los turnos se ven como quedarían.
  Widget _buildEditor() {
    final draft = _draft!;
    final pendingFixed = _fixed.where((m) => !m.isFinished).toList();
    final firstNumber = _fixed.length + 1;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.info.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: AppColors.info.withValues(alpha: 0.5)),
          ),
          child: Text(
            _fixed.isEmpty
                ? 'Mantén presionado y arrastra para mover. Como todavía no '
                    'se jugó ningún encuentro, puedes mover todos. Si inicias '
                    'otra categoría, la mesa se vuelve a ordenar sola.'
                : 'Mantén presionado y arrastra para mover. Solo el encuentro '
                    'actual no se mueve. Si inicias otra categoría, la mesa se '
                    'vuelve a ordenar sola.',
            style: AppTextStyles.bodySmall,
          ),
        ),
        for (final m in pendingFixed)
          _QueueTile(
            match: m,
            isNext: false,
            locked: true,
            displayTurn: _fixed.indexOf(m) + 1,
            onTap: null,
          ),
        const Divider(height: 16, indent: 16, endIndent: 16),
        Expanded(
          child: ReorderableListView.builder(
            padding: const EdgeInsets.only(bottom: 24),
            buildDefaultDragHandles: false,
            itemCount: draft.length,
            onReorder: _onReorder,
            itemBuilder: (_, i) {
              final m = draft[i];
              return ReorderableDelayedDragStartListener(
                key: ValueKey(m.id),
                index: i,
                child: _QueueTile(
                  match: m,
                  isNext: false,
                  displayTurn: firstNumber + i,
                  restWarning: _restWarning(i),
                  dragIndex: i,
                  onTap: null,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _QueueTile extends ConsumerWidget {
  final MatchEntity match;
  final bool isNext;
  final VoidCallback? onTap;

  /// Modo edición: fijo (el actual), con candado.
  final bool locked;

  /// Modo edición: turno que tendría con el orden del borrador.
  final int? displayTurn;

  /// Modo edición: competidor que pelearía dos veces seguidas acá.
  final String? restWarning;

  /// Modo edición: índice para el asa de arrastre (escritorio).
  final int? dragIndex;

  const _QueueTile({
    required this.match,
    required this.isNext,
    required this.onTap,
    this.locked = false,
    this.displayTurn,
    this.restWarning,
    this.dragIndex,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final category = ref.watch(tournamentByIdProvider(match.tournamentId));
    final acronyms = ref.watch(playerAcronymsProvider);
    final finished = match.isFinished;
    final subtitle = [
      if (category != null) category.name,
      if (match.round != null) match.round!,
    ].join(' · ');
    // El siguiente se resalta con el color de SU categoría.
    final highlight = CategoryColors.parse(category?.color) ?? AppColors.accent;

    final warn = restWarning != null;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      shape: isNext || warn
          ? RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                  color: warn ? AppColors.warning : highlight, width: 1.5),
            )
          : null,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Opacity(
          opacity: finished ? 0.6 : 1,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CategoryColorStrip(hex: category?.color, width: 6),
                Expanded(
                    child: _content(subtitle, finished, highlight, acronyms)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(String subtitle, bool finished, Color highlight,
      Map<String, String> acronyms) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          MesaTurnBadge(
            turn: displayTurn ?? match.mesaOrder!,
            highlighted: isNext,
            highlightColor: highlight,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (isNext)
                  Text('SIGUIENTE',
                      style: AppTextStyles.labelSmall.copyWith(
                        color: highlight,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.6,
                      )),
                // El acrónimo del gremio va en letra más delgada para
                // diferenciarlo del nombre.
                Text.rich(
                  TextSpan(children: [
                    TextSpan(text: match.homePlayerName),
                    if (acronyms[match.homePlayerId] != null)
                      TextSpan(
                        text: ' - ${acronyms[match.homePlayerId]}',
                        style: const TextStyle(fontWeight: FontWeight.w400),
                      ),
                    const TextSpan(text: '  vs  '),
                    TextSpan(text: match.awayPlayerName),
                    if (acronyms[match.awayPlayerId] != null)
                      TextSpan(
                        text: ' - ${acronyms[match.awayPlayerId]}',
                        style: const TextStyle(fontWeight: FontWeight.w400),
                      ),
                  ]),
                  style: AppTextStyles.titleMedium,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                if (subtitle.isNotEmpty)
                  Text(subtitle,
                      style: AppTextStyles.bodySmall
                          .copyWith(color: AppColors.grey400),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis),
                if (restWarning != null)
                  Text('⚠ $restWarning pelea dos seguidos',
                      style: AppTextStyles.bodySmall.copyWith(
                        color: AppColors.warning,
                        fontWeight: FontWeight.w700,
                      )),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (locked)
            Icon(Icons.lock_outline, color: AppColors.grey400)
          else if (dragIndex != null)
            // Asa: en escritorio arrastra al instante (en el celular,
            // también con mantener presionada la tarjeta).
            ReorderableDragStartListener(
              index: dragIndex!,
              child: Icon(Icons.drag_handle, color: AppColors.grey400),
            )
          else
            finished
                ? Text('${match.homeScore} - ${match.awayScore}',
                    style: AppTextStyles.titleMedium
                        .copyWith(color: AppColors.primary))
                : Icon(Icons.chevron_right, color: AppColors.grey400),
        ],
      ),
    );
  }
}
