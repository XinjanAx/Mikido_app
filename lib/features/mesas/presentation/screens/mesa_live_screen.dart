import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:window_manager/window_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/constants/app_constants.dart';
import '../../../../core/constants/route_constants.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';
import '../../../../core/theme/category_colors.dart';
import '../../../../core/widgets/loading_widget.dart';
import '../../../../core/widgets/theme_toggle_button.dart';
import '../../../auth/presentation/providers/auth_provider.dart';
import '../../../fixtures/domain/entities/match_entity.dart';
import '../../../fixtures/domain/services/foul_rules.dart';
import '../../../fixtures/presentation/providers/fixture_provider.dart'
    show
        disqualifiedPlayersProvider,
        fixtureLocalDataSourceProvider,
        fixtureProvider,
        foulServiceProvider;
import '../../../fixtures/presentation/services/match_result_flow.dart';
import '../../../players/presentation/providers/player_provider.dart'
    show playerAcronymsProvider, playerGuildsProvider, nameWithAcronym;
import '../../../fixtures/presentation/widgets/match_card_widget.dart'
    show MesaTurnBadge;
import '../../../tournaments/domain/entities/tournament_entity.dart';
import '../../../tournaments/presentation/providers/tournament_provider.dart';
import '../../../tournaments/presentation/widgets/category_color_widgets.dart';
import '../providers/mesa_provider.dart';
import '../../../standings/presentation/providers/standing_provider.dart'
    show standingLocalDataSourceProvider;
import '../widgets/match_clock.dart';
import '../widgets/winner_overlay.dart';
import '../widgets/web_qr_panel.dart';

/// Mesa en vivo: la forma normal de registrar resultados (solo admin).
///
/// Muestra el encuentro ACTUAL de la mesa —el primero pendiente de la
/// cola— con su número de turno en grande (pensado para transmitir la
/// pantalla al público), un marcador táctil para cargarlo y, al guardar,
/// pasa solo al siguiente. Debajo/al costado, los próximos encuentros para
/// que los competidores se vayan preparando.
///
/// Las correcciones de encuentros ya jugados se hacen en Encuentros de la
/// categoría. Las reglas de guardado (sin empates en eliminación, avance de
/// ronda con confirmación) son las mismas: submitMatchResult.
/// Por debajo de este ancho del recuadro se usa la vista de celular (reloj y
/// VS arriba de las esquinas, número y categoría en una línea).
const double _narrowCardWidth = 700;

class MesaLiveScreen extends ConsumerStatefulWidget {
  final String mesaId;

  const MesaLiveScreen({super.key, required this.mesaId});

  @override
  ConsumerState<MesaLiveScreen> createState() => _MesaLiveScreenState();
}

class _MesaLiveScreenState extends ConsumerState<MesaLiveScreen> {
  static const _upcomingCount = 4;

  String? _currentId;
  int _home = 0;
  int _away = 0;
  bool _isSaving = false;
  final _saveFocus = FocusNode(canRequestFocus: false, skipTraversal: true);

  /// Cronómetro del encuentro actual (se crea uno nuevo por encuentro con
  /// la configuración de su categoría).
  MatchClockController? _clock;

  /// true si en este encuentro se editó el reloj solo para él (no seguir
  /// la configuración de la categoría).
  bool _clockOverridden = false;

  /// Pantalla completa del encuentro actual (solo escritorio).
  bool _fullscreen = false;

  /// Animación del ganador encima del recuadro del encuentro (null = no hay).
  WinnerBanner Function(VoidCallback onDone)? _banner;
  Completer<void>? _bannerDone;

  /// Muestra la animación del ganador SOLO sobre el recuadro del encuentro
  /// actual y espera a que termine (o a que la toquen).
  Future<void> _showCardBanner(
      WinnerBanner Function(VoidCallback onDone) build) {
    _bannerDone?.complete();
    final done = Completer<void>();
    _bannerDone = done;
    setState(() => _banner = build);
    return done.future;
  }

  void _hideCardBanner() {
    if (!mounted) return;
    setState(() => _banner = null);
    final done = _bannerDone;
    _bannerDone = null;
    if (done != null && !done.isCompleted) done.complete();
  }

  /// Ancho "de diseño" del recuadro en pantalla completa: se dibuja a este
  /// ancho y se escala entero para llenar la pantalla, así letras, reloj y
  /// botones crecen en proporción y la distribución no cambia.
  static const double _fullscreenDesignWidth = 900;

  /// Alto aproximado del recuadro dibujado (sirve para elegir un ancho de
  /// diseño con la proporción de la pantalla y llenarla entera).
  static const double _fullscreenDesignHeight = 700;

  static bool get _isDesktop =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  static bool get _isMobile =>
      !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  /// Escala el recuadro del encuentro para que llene todo el espacio
  /// disponible (alto incluido) sin deformarse: se dibuja con un ancho de
  /// diseño de la misma proporción que el espacio (su alto casi no depende
  /// del ancho) y después se escala entero, letras incluidas. Se usa en la
  /// vista de escritorio y en pantalla completa.
  Widget _fitToSpace(Widget panel, {bool allowShrink = false}) {
    return LayoutBuilder(builder: (context, box) {
      final designWidth =
          (_fullscreenDesignHeight * box.maxWidth / box.maxHeight)
              .clamp(_fullscreenDesignWidth, 2000.0);
      // Si el espacio es más chico que el tamaño óptimo, NO se achica (las
      // letras quedarían diminutas): se muestra a tamaño normal con scroll.
      final scale = [
        box.maxWidth / designWidth,
        box.maxHeight / _fullscreenDesignHeight,
      ].reduce((a, b) => a < b ? a : b);
      // En pantalla completa sí se achica: la idea es ver todo de una vez
      // (p. ej. un celular en horizontal).
      if (scale < 1 && !allowShrink) {
        return SingleChildScrollView(child: panel);
      }
      return SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.contain,
          alignment: Alignment.topCenter,
          child: SizedBox(width: designWidth, child: panel),
        ),
      );
    });
  }

  Future<void> _setFullscreen(bool value) async {
    if (_fullscreen == value) return;
    if (mounted) setState(() => _fullscreen = value);
    if (_isMobile) {
      // Celular: oculta las barras del sistema (vuelven al deslizar).
      await SystemChrome.setEnabledSystemUIMode(
          value ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
    }
    if (_isDesktop) {
      try {
        await windowManager.setFullScreen(value);
      } catch (_) {
        // Sin control de ventana: igual se ve solo el recuadro.
      }
    }
  }

  @override
  void dispose() {
    _saveFocus.dispose();
    _clock?.dispose();
    if (_fullscreen && _isDesktop) {
      windowManager.setFullScreen(false);
    }
    if (_fullscreen && _isMobile) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    super.dispose();
  }

  /// Desecha un controlador después del frame (el widget del reloj todavía
  /// lo escucha durante este build).
  void _disposeLater(MatchClockController? c) {
    if (c == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => c.dispose());
  }

  /// Cronómetro para [category]: lo crea si no hay, y si la categoría
  /// cambió su configuración mientras el reloj no arrancó, la toma.
  MatchClockController _clockFor(TournamentEntity? category) {
    final seconds =
        category?.clockRoundSeconds ?? TournamentEntity.defaultRoundSeconds;
    final rounds = category?.clockRounds ?? TournamentEntity.defaultRounds;
    final rest =
        category?.clockRestSeconds ?? TournamentEntity.defaultRestSeconds;
    final current = _clock;
    if (current != null &&
        (_clockOverridden ||
            !current.isPristine ||
            (current.roundSeconds == seconds &&
                current.rounds == rounds &&
                current.restSeconds == rest))) {
      return current;
    }
    _disposeLater(current);
    return _clock = MatchClockController(
        roundSeconds: seconds, rounds: rounds, restSeconds: rest);
  }

  /// Hay algo que se perdería al salir: marcador sin guardar o el reloj
  /// ya arrancado (las faltas no: se guardan al marcarlas).
  bool get _hasUnsavedWork =>
      _home != 0 || _away != 0 || (_clock != null && !_clock!.isPristine);

  /// Botón atrás del celular o flecha de la barra: si hay algo sin
  /// guardar, avisa antes de salir.
  Future<void> _confirmLeave() async {
    final ok = await _confirm(
      title: '¿Salir de Mesa en vivo?',
      icon: Icons.warning_amber_rounded,
      color: AppColors.warning,
      body: const TextSpan(children: [
        TextSpan(text: 'Si sales se '),
        TextSpan(
          text: 'pierde',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        TextSpan(text: ' el puntaje y el tiempo del cronómetro.'),
      ]),
      confirmLabel: 'Salir',
    );
    if (!ok || !mounted) return;
    _clock?.reset(); // detiene el reloj
    _home = 0;
    _away = 0;
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _editClock(TournamentEntity? category) async {
    final clock = _clock;
    if (clock == null) return;
    final result = await showClockEditDialog(
      context,
      roundSeconds: clock.roundSeconds,
      rounds: clock.rounds,
      restSeconds: clock.restSeconds,
      categoryName: category?.name ?? 'la categoría',
    );
    if (result == null || !mounted) return;
    clock.configure(
      roundSeconds: result.roundSeconds,
      rounds: result.rounds,
      restSeconds: result.restSeconds,
    );
    if (result.forCategory && category != null) {
      _clockOverridden = false;
      await ref.read(tournamentsProvider.notifier).updateTournament(
            category.copyWith(
              roundSeconds: result.roundSeconds,
              rounds: result.rounds,
              restSeconds: result.restSeconds,
            ),
          );
    } else {
      _clockOverridden = true;
    }
  }

  Future<void> _resetClock() async {
    final clock = _clock;
    if (clock == null) return;
    final ok = await _confirm(
      title: 'Reiniciar cronómetro',
      icon: Icons.restart_alt,
      color: AppColors.warning,
      body: TextSpan(
          text: 'Vuelve al round 1 con ${formatDuration(clock.roundSeconds)}, '
              'detenido.'),
      confirmLabel: 'Reiniciar',
    );
    if (ok && mounted) clock.reset();
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = ref.watch(isAdminProvider);
    final mesa = ref.watch(mesaByIdProvider(widget.mesaId));
    final queueAsync = ref.watch(mesaQueueProvider(widget.mesaId));

    final queue = queueAsync.valueOrNull ?? const <MatchEntity>[];
    final pending = queue.where((m) => !m.isFinished).toList();
    final current = pending.isEmpty ? null : pending.first;
    final upcoming = pending.skip(1).take(_upcomingCount).toList();

    // Encuentro nuevo en pantalla: el marcador arranca en 0 - 0.
    if (current?.id != _currentId) {
      _currentId = current?.id;
      _home = 0;
      _away = 0;
      // Cronómetro nuevo para el encuentro nuevo.
      _disposeLater(_clock);
      _clock = null;
      _clockOverridden = false;
    }

    // Pantalla completa (escritorio): solo el recuadro del encuentro,
    // escalado entero —letras incluidas— para ocupar toda la pantalla.
    // Celular: al volver a vertical se sale de pantalla completa.
    if (_fullscreen &&
        _isMobile &&
        MediaQuery.orientationOf(context) == Orientation.portrait) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _setFullscreen(false));
    }
    if (_fullscreen) {
      if (current != null && isAdmin) {
        return PopScope(
          canPop: false,
          // Atrás / Esc: primero se sale de pantalla completa.
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _setFullscreen(false);
          },
          child: CallbackShortcuts(
            bindings: {
              const SingleActivator(LogicalKeyboardKey.escape): () =>
                  _setFullscreen(false),
            },
            child: Focus(
              autofocus: true,
              child: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: _fitToSpace(_buildCurrent(current), allowShrink: true),
                ),
              ),
            ),
          ),
        );
      }
      // Ya no hay encuentro (terminó la mesa): se sale solo.
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _setFullscreen(false));
    }

    // Atrás (botón del celular o flecha): avisa si hay algo sin guardar.
    // Siempre se intercepta y se decide en el momento: el reloj corre sin
    // reconstruir la pantalla, así que un canPop calculado acá quedaría
    // viejo.
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_hasUnsavedWork) {
          _confirmLeave();
        } else {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${mesa?.name ?? 'Mesa'} · En vivo'),
              // Regla de operación: la cola se calcula en el dispositivo y se
              // sincroniza después; con dos dispositivos cargando la misma
              // mesa ambos verían el mismo "actual".
              Row(
                children: [
                  const Icon(Icons.phonelink_lock,
                      size: 13, color: AppColors.warning),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'Usar un solo dispositivo por mesa',
                      style: AppTextStyles.labelSmall.copyWith(
                        color: AppColors.warning,
                        fontWeight: FontWeight.w600,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            if (queue.isNotEmpty)
              Center(
                child: Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    // Total final (incluye rondas de eliminación por generar).
                    '${queue.length - pending.length} de '
                    '${ref.watch(mesaProjectedTotalProvider(widget.mesaId))}',
                    style: AppTextStyles.bodySmall
                        .copyWith(color: AppColors.grey400),
                  ),
                ),
              ),
            IconButton(
              icon: const Icon(Icons.format_list_numbered),
              tooltip: 'Orden completo',
              onPressed: () => context.push(
                  RouteConstants.mesaQueue.replaceAll(':id', widget.mesaId)),
            ),
            const ThemeToggleButton(),
          ],
        ),
        body: !isAdmin
            ? const Center(
                child: Text('Solo un administrador puede usar Mesa en vivo'))
            : queueAsync.isLoading && queue.isEmpty
                ? const LoadingWidget(message: 'Cargando mesa...')
                : current == null
                    ? _EmptyState(
                        hasMatches: queue.isNotEmpty,
                        notStarted: ref
                            .watch(categoriesByMesaProvider(widget.mesaId))
                            .where((t) => t.isDraft)
                            .map((t) => t.name)
                            .toList(),
                      )
                    : LayoutBuilder(
                        builder: (context, constraints) {
                          final wide = constraints.maxWidth >= 900;
                          final bottomInset =
                              MediaQuery.paddingOf(context).bottom;
                          // QR generado de la categoría del encuentro actual:
                          // lleva directo a sus posiciones en la web.
                          final currentCategory = ref.watch(
                              tournamentByIdProvider(current.tournamentId));
                          final qrTarget = CategoryQrTarget(
                            id: current.tournamentId,
                            name: currentCategory?.name ?? 'Categoría',
                          );
                          final currentPanel = _buildCurrent(current);
                          final upcomingPanel =
                              _UpcomingList(matches: upcoming);
                          if (wide) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(
                                  flex: 7,
                                  // Escritorio: el recuadro ocupa todo el
                                  // alto disponible y crece en proporción
                                  // (letras incluidas).
                                  child: Padding(
                                    padding: EdgeInsets.fromLTRB(
                                        16, 16, 16, 16 + bottomInset),
                                    child: _fitToSpace(currentPanel),
                                  ),
                                ),
                                Expanded(
                                  flex: 3,
                                  child: SingleChildScrollView(
                                    padding: EdgeInsets.fromLTRB(
                                        0, 16, 16, 16 + bottomInset),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: [
                                        // Escritorio: QR de la categoría en
                                        // vivo arriba de los siguientes.
                                        WebQrPanel(
                                            horizontal: true,
                                            category: qrTarget),
                                        const SizedBox(height: 16),
                                        upcomingPanel,
                                      ],
                                    ),
                                  ),
                                ),
                              ],
                            );
                          }
                          return SingleChildScrollView(
                            // Margen inferior + alto de la barra de navegación
                            // de Android (la app se dibuja debajo de ella).
                            padding: EdgeInsets.fromLTRB(
                                12, 12, 12, 12 + bottomInset),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                currentPanel,
                                const SizedBox(height: 16),
                                upcomingPanel,
                                // Celular: botón al final que abre el QR.
                                const SizedBox(height: 16),
                                OutlinedButton.icon(
                                  onPressed: () => showWebQrDialog(context,
                                      category: qrTarget),
                                  icon: const Icon(Icons.qr_code_2),
                                  label: const Text('QR DE POSICIONES EN VIVO'),
                                  style: OutlinedButton.styleFrom(
                                    minimumSize: const Size.fromHeight(50),
                                  ),
                                ),
                                const SizedBox(height: 8),
                              ],
                            ),
                          );
                        },
                      ),
      ),
    );
  }

  Widget _buildCurrent(MatchEntity match) {
    final category = ref.watch(tournamentByIdProvider(match.tournamentId));
    final color = CategoryColors.parse(category?.color) ?? AppColors.accent;
    final guilds = ref.watch(playerGuildsProvider);

    // Descalificado en un encuentro ANTERIOR de la categoría (p. ej. llega
    // al 3er puesto tras ser descalificado en la semifinal): este encuentro
    // no se pelea, se cierra por W.O. (eliminación) o se anula (liga).
    final disqualified =
        ref.watch(disqualifiedPlayersProvider(match.tournamentId));
    final homeOut = disqualified.contains(match.homePlayerId);
    final awayOut = disqualified.contains(match.awayPlayerId);
    final someoneOut = homeOut || awayOut;
    final isElimination = FoulRules.isElimination(category?.mode);
    final busy = _isSaving || someoneOut;
    final clock = _clockFor(category);

    return LayoutBuilder(builder: (context, cardConstraints) {
      // Celular: número y categoría en una línea, reloj arriba del VS.
      final narrow = cardConstraints.maxWidth < _narrowCardWidth;
      final clockWidget = MatchClock(
        controller: clock,
        compact: narrow,
        onEdit: () => _editClock(category),
        onReset: _resetClock,
      );
      final card = Card(
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: color, width: 2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Cabecera: número de turno en grande + categoría y ronda.
            Container(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    color.withValues(alpha: 0.35),
                    color.withValues(alpha: 0.0),
                  ],
                ),
              ),
              child: Column(
                children: [
                  Text(
                    'ENCUENTRO ACTUAL',
                    style: AppTextStyles.labelSmall.copyWith(
                      letterSpacing: 2,
                      fontWeight: FontWeight.w700,
                      color: AppColors.grey400,
                    ),
                  ),
                  // Celular: "#1 Categoría" en una sola línea, mismo tamaño;
                  // el número conserva su color.
                  if (narrow)
                    Text.rich(
                      TextSpan(children: [
                        TextSpan(
                          text: '#${match.mesaOrder}',
                          style: AppTextStyles.titleLarge.copyWith(
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (category != null)
                          TextSpan(
                            text: '  ${category.name}',
                            style: AppTextStyles.titleLarge.copyWith(
                              fontSize: 26,
                              fontWeight: FontWeight.w700,
                              color: color,
                            ),
                          ),
                      ]),
                      textAlign: TextAlign.center,
                    )
                  else
                    FittedBox(
                      child: Text(
                        '#${match.mesaOrder}',
                        style: const TextStyle(
                          fontFamily: 'Poppins',
                          fontSize: 48,
                          height: 1.1,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  // Categoría en grande (se lee de lejos al transmitir); la
                  // ronda debajo, más chica.
                  if (category != null && !narrow)
                    Text(
                      category.name,
                      textAlign: TextAlign.center,
                      style: AppTextStyles.titleLarge.copyWith(
                        fontSize: 26,
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  // Ronda + modalidad: "Final · Eliminación simple".
                  if (match.round != null || category != null)
                    Text(
                      [
                        if (match.round != null) match.round!,
                        if (category != null) category.modeLabel,
                      ].join(' · '),
                      textAlign: TextAlign.center,
                      style: AppTextStyles.titleMedium.copyWith(
                        fontSize: 16,
                        color: AppColors.grey400,
                      ),
                    ),
                ],
              ),
            ),
            // Competidores y marcador. En pantallas angostas (celular) el "VS"
            // va arriba, debajo de la ronda y más chico, para que cada
            // esquina use todo el ancho; en anchas va entre las dos esquinas.
            LayoutBuilder(builder: (context, constraints) {
              final narrow = constraints.maxWidth < _narrowCardWidth;
              final blue = Expanded(
                child: _ScoreColumn(
                  corner: _Corner.blue,
                  name: match.homePlayerName,
                  guild: guilds[match.homePlayerId],
                  score: _home,
                  enabled: !busy,
                  onChanged: (v) => setState(() => _home = v),
                  fouls: match.homeFouls,
                  disqualified: homeOut,
                  onAddFoul: () => _addFoul(match, home: true),
                  onRemoveFoul: () => _removeFoul(match, home: true),
                ),
              );
              final red = Expanded(
                child: _ScoreColumn(
                  corner: _Corner.red,
                  name: match.awayPlayerName,
                  guild: guilds[match.awayPlayerId],
                  score: _away,
                  enabled: !busy,
                  onChanged: (v) => setState(() => _away = v),
                  fouls: match.awayFouls,
                  disqualified: awayOut,
                  onAddFoul: () => _addFoul(match, home: false),
                  onRemoveFoul: () => _removeFoul(match, home: false),
                ),
              );
              TextStyle vsStyle(double size) =>
                  AppTextStyles.titleMedium.copyWith(
                    fontSize: size,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                    // Blanco o negro según el tema, como los nombres.
                    color: AppColors.textPrimary,
                  );

              if (narrow) {
                // Celular: reloj arriba del VS, y debajo las esquinas.
                return Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
                  child: Column(
                    children: [
                      clockWidget,
                      const SizedBox(height: 6),
                      Text('VS', style: vsStyle(20)),
                      const SizedBox(height: 6),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [blue, const SizedBox(width: 8), red],
                      ),
                    ],
                  ),
                );
              }
              // Escritorio: el reloj va donde estaba el VS (a la altura del
              // marcador), por encima de las dos esquinas; el VS, debajo.
              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [blue, const SizedBox(width: 16), red],
                    ),
                    Positioned(
                      top: 128,
                      left: 0,
                      right: 0,
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            clockWidget,
                            const SizedBox(height: 4),
                            Text('VS', style: vsStyle(30)),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
            if (someoneOut)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.error.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppColors.error),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.gpp_bad_outlined,
                          color: AppColors.error),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${homeOut ? match.homePlayerName : match.awayPlayerName}'
                          ' está DESCALIFICADO de esta categoría. '
                          '${isElimination ? 'Este encuentro se cierra por W.O.' : 'Este encuentro se anula.'}',
                          style: AppTextStyles.bodyMedium
                              .copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
              child: SizedBox(
                height: 56,
                child: ElevatedButton.icon(
                  // Sin foco de teclado: en Windows el botón se quedaba con
                  // el foco tras usarlo, y un Enter/Espacio posterior (al
                  // volver a esta pantalla) lo reactivaba y abría la
                  // confirmación sin que nadie tocara el botón.
                  focusNode: _saveFocus,
                  onPressed: _isSaving
                      ? null
                      : someoneOut
                          ? () => _closeForDisqualified(match,
                              homeOut: homeOut, isElimination: isElimination)
                          : () => _confirmAndSave(match),
                  icon: _isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: AppColors.white),
                        )
                      : const Icon(Icons.check_circle_outline),
                  label: Text(
                      !someoneOut
                          ? 'GUARDAR RESULTADO'
                          : isElimination
                              ? 'REGISTRAR W.O.'
                              : 'ANULAR ENCUENTRO',
                      style: const TextStyle(
                          fontWeight: FontWeight.w700, letterSpacing: 1)),
                ),
              ),
            ),
          ],
        ),
      );
      // Escritorio: en los últimos 10 s todo el recuadro late en rojo
      // (verde en el descanso) para que lo vean competidores y público.
      // Animación del ganador: cubre solo este recuadro.
      final banner = _banner;
      final bannerLayer = banner == null
          ? null
          : Positioned.fill(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: banner(_hideCardBanner),
              ),
            );
      // Botón de pantalla completa: escritorio, y celular en horizontal.
      final landscapePhone = _isMobile &&
          MediaQuery.orientationOf(context) == Orientation.landscape;
      final fullscreenButton = Positioned(
        top: 8,
        right: 8,
        child: IconButton(
          tooltip: _fullscreen
              ? 'Salir de pantalla completa (Esc)'
              : 'Pantalla completa',
          onPressed: () => _setFullscreen(!_fullscreen),
          icon: Icon(
            _fullscreen ? Icons.fullscreen_exit : Icons.fullscreen,
            size: 28,
            color: AppColors.textPrimary,
          ),
        ),
      );
      if (narrow) {
        final showButton = landscapePhone || _fullscreen;
        if (bannerLayer == null && !showButton) return card;
        return Stack(children: [
          card,
          if (showButton) fullscreenButton,
          if (bannerLayer != null) bannerLayer,
        ]);
      }
      return Stack(
        children: [
          ClockAlertFrame(controller: clock, child: card),
          fullscreenButton,
          if (bannerLayer != null) bannerLayer,
        ],
      );
    });
  }

  // ---------------------------------------------------------------------
  // Fin de una categoría: aviso con su color y acceso a sus Encuentros.
  // ---------------------------------------------------------------------

  /// Se llama después de cerrar un encuentro. Si con él ya no le quedan
  /// encuentros a la categoría (en eliminación: la Final jugada y nada
  /// pendiente), avisa que terminó.
  Future<void> _announceIfCategoryEnded(String tournamentId) async {
    final category = ref.read(tournamentByIdProvider(tournamentId));
    if (category == null || category.status == AppConstants.statusFinished) {
      return;
    }
    final matches = await ref
        .read(fixtureLocalDataSourceProvider)
        .getMatchesByTournament(tournamentId);
    if (!mounted || matches.isEmpty) return;
    if (matches.any((m) => !m.isFinished)) return;
    // Eliminación: con todos cerrados puede faltar generar la ronda
    // siguiente (si el admin no la confirmó); termina con la Final.
    if (FoulRules.isElimination(category.mode) &&
        !matches.any((m) => m.round == 'Final' && m.isFinished)) {
      return;
    }

    final color = CategoryColors.parse(category.color) ?? AppColors.accent;
    final onColor =
        color.computeLuminance() > 0.5 ? Colors.black : Colors.white;

    // Solo se cierra con uno de los dos botones: ni tocando afuera ni con
    // el botón "atrás" del celular.
    const buttonSize = Size(0, 52);
    final goToMatches = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: false,
        child: AlertDialog(
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: color, width: 2),
          ),
          icon: Icon(Icons.flag_rounded, color: color, size: 44),
          title: Text.rich(
            TextSpan(children: [
              const TextSpan(text: 'Terminó la categoría\n'),
              TextSpan(
                text: category.name,
                style: TextStyle(color: color, fontWeight: FontWeight.w800),
              ),
            ]),
            textAlign: TextAlign.center,
          ),
          content: Text(
            'Ya se jugaron todos sus encuentros.\n\n'
            'Desde la vista de la categoría puedes FINALIZARLA. Si hay que '
            'corregir algún resultado, hazlo antes en Encuentros.',
            textAlign: TextAlign.center,
            style: AppTextStyles.bodyMedium,
          ),
          actionsAlignment: MainAxisAlignment.center,
          actionsOverflowAlignment: OverflowBarAlignment.center,
          actionsOverflowButtonSpacing: 8,
          actions: [
            // Los dos botones con el mismo alto (52) para no errar en el
            // celular.
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(minimumSize: buttonSize),
              onPressed: () => Navigator.pop(dialogContext, false),
              icon: const Icon(Icons.tv),
              label: const Text('Continuar en Mesa en vivo'),
            ),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                minimumSize: buttonSize,
                backgroundColor: color,
                foregroundColor: onColor,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              icon: const Icon(Icons.flag_outlined),
              label: Text('Ver categoría ${category.name}'),
            ),
          ],
        ),
      ),
    );
    if (goToMatches == true && mounted) {
      // La categoría se ve en la ventana normal.
      await _setFullscreen(false);
      if (!mounted) return;
      context.push(
          RouteConstants.tournamentDetail.replaceAll(':id', tournamentId));
    }
  }

  // ---------------------------------------------------------------------
  // Faltas (ver FoulRules): se guardan al momento, cada una con
  // confirmación; la 3ra descalifica de la categoría.
  // ---------------------------------------------------------------------

  /// Versión más reciente del encuentro en la cola, o null si ya no es el
  /// encuentro actual (la cola cambió mientras había un diálogo abierto).
  MatchEntity? _stillCurrent(MatchEntity match) {
    final latest =
        ref.read(mesaQueueProvider(widget.mesaId)).valueOrNull ?? const [];
    final current = latest.where((m) => !m.isFinished).firstOrNull;
    if (current?.id == match.id) return current;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(const SnackBar(
        content: Text('El encuentro actual cambió. No se guardó nada: '
            'revisa el encuentro en pantalla.'),
        backgroundColor: AppColors.warning,
      ));
    return null;
  }

  Future<bool> _confirm({
    required String title,
    required IconData icon,
    required Color color,
    required InlineSpan body,
    required String confirmLabel,
  }) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        icon: Icon(icon, color: color, size: 40),
        title: Text(title, textAlign: TextAlign.center),
        content: Text.rich(body, style: AppTextStyles.bodyMedium),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: color,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return ok == true && mounted;
  }

  TextSpan _playerSpan(MatchEntity match, {required bool home}) => TextSpan(
        text: home ? match.homePlayerName : match.awayPlayerName,
        style: TextStyle(
          color: (home ? _Corner.blue : _Corner.red).color,
          fontWeight: FontWeight.w700,
        ),
      );

  Future<void> _saveFouls(MatchEntity match,
      {required bool home, required int value}) async {
    await ref.read(foulServiceProvider).setFouls(
          match.id,
          home: home ? value : match.homeFouls,
          away: home ? match.awayFouls : value,
        );
  }

  Future<void> _addFoul(MatchEntity match, {required bool home}) async {
    final next = (home ? match.homeFouls : match.awayFouls) + 1;
    if (next >= FoulRules.maxFouls) return _disqualify(match, home: home);

    final ok = await _confirm(
      title: 'Registrar falta',
      icon: Icons.warning_amber_rounded,
      color: AppColors.warning,
      confirmLabel: 'Registrar falta',
      body: TextSpan(children: [
        const TextSpan(text: '¿Hubo falta de '),
        _playerSpan(match, home: home),
        TextSpan(
            text: '?\n\nQuedará con $next de ${FoulRules.maxFouls} faltas '
                'en este encuentro. Con ${FoulRules.maxFouls} queda '
                'descalificado de la categoría.'),
      ]),
    );
    if (!ok) return;
    final latest = _stillCurrent(match);
    if (latest == null) return;
    final value = (home ? latest.homeFouls : latest.awayFouls) + 1;
    if (value >= FoulRules.maxFouls) return _disqualify(latest, home: home);
    await _saveFouls(latest, home: home, value: value);
  }

  Future<void> _removeFoul(MatchEntity match, {required bool home}) async {
    final current = home ? match.homeFouls : match.awayFouls;
    if (current <= 0) return;
    final ok = await _confirm(
      title: 'Quitar falta',
      icon: Icons.undo,
      color: AppColors.accent,
      confirmLabel: 'Quitar falta',
      body: TextSpan(children: [
        const TextSpan(text: '¿Quitar una falta a '),
        _playerSpan(match, home: home),
        TextSpan(
            text: '?\n\nQuedará con ${current - 1} de '
                '${FoulRules.maxFouls} faltas en este encuentro.'),
      ]),
    );
    if (!ok) return;
    final latest = _stillCurrent(match);
    if (latest == null) return;
    final value = (home ? latest.homeFouls : latest.awayFouls) - 1;
    if (value < 0) return;
    await _saveFouls(latest, home: home, value: value);
  }

  /// Tercera falta: descalificación de la categoría.
  Future<void> _disqualify(MatchEntity match, {required bool home}) async {
    final category = ref.read(tournamentByIdProvider(match.tournamentId));
    final isElimination = FoulRules.isElimination(category?.mode);
    final wo = FoulRules.walkoverScore(
        home: _home, away: _away, homeDisqualified: home);

    final ok = await _confirm(
      title: 'Tercera falta: DESCALIFICACIÓN',
      icon: Icons.gpp_bad_outlined,
      color: AppColors.error,
      confirmLabel: 'Descalificar',
      body: TextSpan(children: [
        _playerSpan(match, home: home),
        TextSpan(
            text: ' llega a ${FoulRules.maxFouls} faltas y queda '
                'DESCALIFICADO de la categoría '
                '${category?.name ?? ''}.\n\n'),
        if (isElimination) ...[
          _playerSpan(match, home: !home),
          TextSpan(
              text: ' gana por W.O. (${wo.home} – ${wo.away}) y avanza en '
                  'la llave.'),
        ] else
          const TextSpan(
              text: 'Se anulan TODOS sus encuentros de esta categoría '
                  '(jugados y pendientes): no cuentan en la tabla de '
                  'posiciones, así ningún rival queda en desventaja.'),
        const TextSpan(
            text: '\n\nEsta acción no se puede deshacer desde la app.',
            style: TextStyle(fontWeight: FontWeight.w600)),
      ]),
    );
    if (!ok) return;
    final latest = _stillCurrent(match);
    if (latest == null) return;

    setState(() => _isSaving = true);
    try {
      await _saveFouls(latest, home: home, value: FoulRules.maxFouls);
      if (!mounted) return;
      if (isElimination) {
        await submitMatchResult(
          context: context,
          ref: ref,
          match: latest,
          homeScore: wo.home,
          awayScore: wo.away,
          onSaved: () => _celebrate(latest, wo.home, wo.away, walkover: true),
        );
      } else {
        await ref.read(foulServiceProvider).annulDisqualified(
              tournamentId: latest.tournamentId,
              playerId: home ? latest.homePlayerId : latest.awayPlayerId,
            );
        ref.read(fixtureProvider(latest.tournamentId).notifier).loadMatches();
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('${home ? latest.homePlayerName : latest.awayPlayerName} '
            'descalificado'),
        backgroundColor: AppColors.error,
      ));
    await _announceIfCategoryEnded(latest.tournamentId);
  }

  /// Encuentro con alguien ya descalificado (en un encuentro anterior):
  /// W.O. en eliminación, anulado en liga.
  Future<void> _closeForDisqualified(MatchEntity match,
      {required bool homeOut, required bool isElimination}) async {
    final wo =
        FoulRules.walkoverScore(home: 0, away: 0, homeDisqualified: homeOut);
    final ok = await _confirm(
      title: isElimination ? 'Registrar W.O.' : 'Anular encuentro',
      icon: Icons.gpp_bad_outlined,
      color: AppColors.error,
      confirmLabel: isElimination ? 'Registrar W.O.' : 'Anular',
      body: TextSpan(children: [
        _playerSpan(match, home: homeOut),
        const TextSpan(text: ' está descalificado.\n\n'),
        if (isElimination) ...[
          _playerSpan(match, home: !homeOut),
          TextSpan(text: ' gana por W.O. (${wo.home} – ${wo.away}).'),
        ] else
          const TextSpan(
              text: 'El encuentro se anula y no cuenta en la tabla.'),
      ]),
    );
    if (!ok) return;
    final latest = _stillCurrent(match);
    if (latest == null) return;

    if (!mounted) return;
    setState(() => _isSaving = true);
    try {
      if (isElimination) {
        // ignore: use_build_context_synchronously
        await submitMatchResult(
          context: context,
          ref: ref,
          match: latest,
          homeScore: wo.home,
          awayScore: wo.away,
          onSaved: () => _celebrate(latest, wo.home, wo.away, walkover: true),
        );
      } else {
        await ref.read(foulServiceProvider).annulDisqualified(
              tournamentId: latest.tournamentId,
              playerId: homeOut ? latest.homePlayerId : latest.awayPlayerId,
            );
        ref.read(fixtureProvider(latest.tournamentId).notifier).loadMatches();
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
    if (mounted) await _announceIfCategoryEnded(latest.tournamentId);
  }

  /// Animación del ganador al guardar (ver showWinnerOverlay): pantalla del
  /// color de su esquina; empate en gris; W.O. sobrio; y si con este
  /// encuentro alguien gana la categoría, "¡CAMPEÓN!" con confeti.
  Future<void> _celebrate(MatchEntity match, int home, int away,
      {bool walkover = false}) async {
    if (!mounted) return;
    final category = ref.read(tournamentByIdProvider(match.tournamentId));
    final guilds = ref.read(playerGuildsProvider);
    final score = '$home - $away';

    if (home == away) {
      await _showCardBanner((onDone) => WinnerBanner(
            kind: WinnerKind.draw,
            name: match.homePlayerName,
            secondName: match.awayPlayerName,
            color: AppColors.grey400,
            score: score,
            onDone: onDone,
          ));
      return;
    }

    final homeWon = home > away;
    final winnerId = homeWon ? match.homePlayerId : match.awayPlayerId;
    final winnerName = homeWon ? match.homePlayerName : match.awayPlayerName;
    final cornerColor = homeWon ? _Corner.blue.color : _Corner.red.color;

    final champion = await _championAfter(match, category?.mode);
    if (!mounted) return;
    if (champion != null) {
      final champColor = champion.id == match.homePlayerId
          ? _Corner.blue.color
          : champion.id == match.awayPlayerId
              ? _Corner.red.color
              : (CategoryColors.parse(category?.color) ?? AppColors.accent);
      await showWinnerOverlay(
        context,
        kind: WinnerKind.champion,
        name: champion.name,
        guild: guilds[champion.id],
        color: champColor,
        score: score,
        categoryName: category?.name,
      );
      return;
    }

    await _showCardBanner((onDone) => WinnerBanner(
          kind: walkover ? WinnerKind.walkover : WinnerKind.winner,
          name: winnerName,
          guild: guilds[winnerId],
          color: cornerColor,
          score: score,
          onDone: onDone,
        ));
  }

  /// Campeón de la categoría si con este encuentro quedó definido:
  /// - eliminación: el ganador de la Final;
  /// - liga: con todos los encuentros jugados, el primero de la tabla si
  ///   nadie lo empata (un empate se resuelve al finalizar la categoría).
  Future<({String id, String name})?> _championAfter(
      MatchEntity match, String? mode) async {
    final matches = await ref
        .read(fixtureLocalDataSourceProvider)
        .getMatchesByTournament(match.tournamentId);
    if (FoulRules.isElimination(mode)) {
      if (match.round != 'Final') return null;
      final finalMatch = matches.where((m) => m.id == match.id).firstOrNull;
      final winner = finalMatch?.winner;
      if (winner == null) return null;
      return (
        id: winner,
        name: winner == finalMatch!.homePlayerId
            ? finalMatch.homePlayerName
            : finalMatch.awayPlayerName,
      );
    }
    if (matches.isEmpty || matches.any((m) => !m.isFinished)) return null;
    final out = FoulRules.disqualifiedPlayers(matches);
    final table = (await ref
            .read(standingLocalDataSourceProvider)
            .getStandings(match.tournamentId))
        .where((s) => !out.contains(s.playerId))
        .toList()
      ..sort((a, b) {
        if (b.points != a.points) return b.points.compareTo(a.points);
        return (b.goalsFor - b.goalsAgainst)
            .compareTo(a.goalsFor - a.goalsAgainst);
      });
    if (table.isEmpty) return null;
    if (table.length > 1) {
      final a = table[0], b = table[1];
      final tied = a.points == b.points &&
          (a.goalsFor - a.goalsAgainst) == (b.goalsFor - b.goalsAgainst);
      if (tied) return null;
    }
    return (id: table.first.playerId, name: table.first.playerName);
  }

  Future<void> _confirmAndSave(MatchEntity match) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('Confirmar resultado #${match.mesaOrder}'),
        content: Text.rich(
          TextSpan(
            style: AppTextStyles.titleMedium,
            children: [
              TextSpan(
                text: '${match.homePlayerName}  $_home',
                style: TextStyle(
                    color: _Corner.blue.color, fontWeight: FontWeight.w700),
              ),
              const TextSpan(text: '  –  '),
              TextSpan(
                text: '$_away  ${match.awayPlayerName}',
                style: TextStyle(
                    color: _Corner.red.color, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Corregir'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    // Mientras el diálogo estaba abierto la cola pudo cambiar (encuentros
    // borrados o regenerados, otra sincronización): solo se guarda si este
    // sigue siendo el encuentro actual de la mesa.
    final latest =
        ref.read(mesaQueueProvider(widget.mesaId)).valueOrNull ?? const [];
    final stillCurrent =
        latest.where((m) => !m.isFinished).firstOrNull?.id == match.id;
    if (!stillCurrent) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          content: Text('El encuentro actual cambió (se borraron o '
              'regeneraron encuentros). No se guardó nada: revisa el '
              'encuentro en pantalla.'),
          backgroundColor: AppColors.warning,
        ));
      return;
    }

    setState(() => _isSaving = true);
    // Se capturan antes: al guardar, la pantalla pasa al siguiente encuentro
    // y el marcador vuelve a 0 - 0.
    final home = _home;
    final away = _away;
    final ok = await submitMatchResult(
      context: context,
      ref: ref,
      match: match,
      homeScore: home,
      awayScore: away,
      onSaved: () => _celebrate(match, home, away),
    );
    if (!mounted) return;
    setState(() => _isSaving = false);
    if (ok) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('Resultado #${match.mesaOrder} guardado'),
          duration: const Duration(seconds: 2),
        ));
      await _announceIfCategoryEnded(match.tournamentId);
    }
  }
}

/// Nombre del competidor + marcador grande con botones − / +. Tocar el
/// número permite escribirlo.
/// Esquina de cada competidor en Mesa en vivo. Fija, no aleatoria: el
/// primero del encuentro (local) va en la esquina azul, a la izquierda, y el
/// segundo (visitante) en la roja, a la derecha.
enum _Corner {
  blue('ESQUINA AZUL', Color(0xFF1E88E5)),
  red('ESQUINA ROJA', Color(0xFFE53935));

  const _Corner(this.label, this.color);
  final String label;
  final Color color;
}

class _ScoreColumn extends StatelessWidget {
  final _Corner corner;
  final String name;

  /// Gremio completo del competidor (null si no tiene).
  final String? guild;
  final int score;
  final bool enabled;
  final ValueChanged<int> onChanged;

  /// Faltas en este encuentro y si ya está descalificado.
  final int fouls;
  final bool disqualified;
  final VoidCallback onAddFoul;
  final VoidCallback onRemoveFoul;

  const _ScoreColumn({
    required this.corner,
    required this.name,
    this.guild,
    required this.score,
    required this.enabled,
    required this.onChanged,
    required this.fouls,
    required this.disqualified,
    required this.onAddFoul,
    required this.onRemoveFoul,
  });

  @override
  Widget build(BuildContext context) {
    final color = corner.color;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.6), width: 1.5),
      ),
      child: _buildContent(context, color),
    );
  }

  Widget _buildContent(BuildContext context, Color color) {
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Text(
            corner.label,
            style: AppTextStyles.labelSmall.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.2,
            ),
          ),
        ),
        SizedBox(
          height: 72,
          child: Center(
            child: Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: AppTextStyles.titleLarge.copyWith(fontSize: 26),
            ),
          ),
        ),
        // Gremio completo, más chico. La línea se reserva siempre (aunque
        // no tenga gremio) para que las dos esquinas queden alineadas.
        SizedBox(
          height: 22,
          child: Text(
            guild ?? '',
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppTextStyles.bodyMedium.copyWith(
              fontSize: 14,
              color: AppColors.grey400,
            ),
          ),
        ),
        const SizedBox(height: 4),
        InkWell(
          canRequestFocus: false,
          borderRadius: BorderRadius.circular(12),
          onTap: enabled ? () => _typeScore(context) : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: FittedBox(
              child: Text(
                '$score',
                style: TextStyle(
                  fontFamily: 'Poppins',
                  fontSize: 130,
                  height: 1.1,
                  fontWeight: FontWeight.w700,
                  color: color,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _RoundButton(
              icon: Icons.remove,
              color: color,
              onTap: enabled && score > 0 ? () => onChanged(score - 1) : null,
            ),
            const SizedBox(width: 16),
            _RoundButton(
              icon: Icons.add,
              color: color,
              filled: true,
              onTap: enabled && score < AppConstants.maxMatchScore
                  ? () => onChanged(score + 1)
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 12),
        _FoulsBar(
          fouls: fouls,
          disqualified: disqualified,
          enabled: enabled,
          onAdd: onAddFoul,
          onRemove: onRemoveFoul,
        ),
      ],
    );
  }

  Future<void> _typeScore(BuildContext context) async {
    final controller = TextEditingController(text: '$score');
    final value = await showDialog<int>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(name),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(labelText: 'Marcador'),
          onSubmitted: (v) =>
              Navigator.pop(dialogContext, int.tryParse(v) ?? score),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(
                dialogContext, int.tryParse(controller.text) ?? score),
            child: const Text('Aceptar'),
          ),
        ],
      ),
    );
    if (value != null) {
      onChanged(value.clamp(0, AppConstants.maxMatchScore));
    }
  }
}

/// Faltas del competidor en el encuentro: tres tarjetas (amarillas; la
/// tercera roja) y los botones para quitar / marcar una falta. Si ya está
/// descalificado, solo la etiqueta DESCALIFICADO.
class _FoulsBar extends StatelessWidget {
  final int fouls;
  final bool disqualified;
  final bool enabled;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  const _FoulsBar({
    required this.fouls,
    required this.disqualified,
    required this.enabled,
    required this.onAdd,
    required this.onRemove,
  });

  static const _yellow = Color(0xFFFFC107);

  @override
  Widget build(BuildContext context) {
    if (disqualified) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: AppColors.error,
          borderRadius: BorderRadius.circular(20),
        ),
        child: Text(
          'DESCALIFICADO',
          style: AppTextStyles.labelSmall.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.2,
          ),
        ),
      );
    }

    final cards = [
      for (var i = 0; i < FoulRules.maxFouls; i++)
        Expanded(
          child: Container(
            height: 24,
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              color: i < fouls
                  ? (i == FoulRules.maxFouls - 1 ? AppColors.error : _yellow)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(3),
              border: Border.all(
                color: i < fouls ? Colors.transparent : AppColors.grey400,
                width: 1.2,
              ),
            ),
          ),
        ),
    ];

    // Las 3 marcas ocupan la mitad del ancho de la esquina; debajo, el
    // mismo patrón que el marcador: − FALTA +.
    final isDark = Theme.of(context).brightness == Brightness.dark;
    // Tema claro: amarillo oscuro para que se lea sobre el fondo claro.
    final textYellow = isDark ? _yellow : const Color(0xFF9A6200);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FractionallySizedBox(
          widthFactor: 0.5,
          child: Row(children: cards),
        ),
        const SizedBox(height: 8),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Tooltip(
            message: 'Quitar falta',
            child: _RoundButton(
              icon: Icons.remove,
              color: textYellow,
              size: 40,
              onTap: enabled && fouls > 0 ? onRemove : null,
            ),
          ),
          const SizedBox(width: 16),
          Text(
            'FALTA',
            style: AppTextStyles.labelLarge.copyWith(
              color: enabled ? textYellow : AppColors.grey400,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.5,
            ),
          ),
          const SizedBox(width: 16),
          Tooltip(
            message: 'Marcar falta',
            child: _RoundButton(
              icon: Icons.add,
              color: _yellow,
              filled: true,
              size: 40,
              // Ícono oscuro sobre el amarillo (blanco no se lee).
              filledIconColor: Colors.black87,
              onTap: enabled ? onAdd : null,
            ),
          ),
        ]),
      ],
    );
  }
}

class _RoundButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback? onTap;
  final bool filled;

  /// Color de la esquina del competidor.
  final Color color;

  /// Diámetro (marcador 56; faltas, más chico).
  final double size;

  /// Color del ícono cuando está relleno (blanco salvo fondos claros).
  final Color filledIconColor;

  const _RoundButton({
    required this.icon,
    required this.color,
    this.onTap,
    this.filled = false,
    this.size = 56,
    this.filledIconColor = AppColors.white,
  });

  @override
  Widget build(BuildContext context) {
    final enabledColor = this.color;
    final color = onTap == null ? AppColors.grey400 : enabledColor;
    return Material(
      color: filled && onTap != null ? enabledColor : Colors.transparent,
      shape: CircleBorder(side: BorderSide(color: color, width: 2)),
      child: InkWell(
        canRequestFocus: false, // ver _saveFocus
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon,
              size: size * 0.54,
              color: filled && onTap != null ? filledIconColor : color),
        ),
      ),
    );
  }
}

class _UpcomingList extends ConsumerWidget {
  final List<MatchEntity> matches;

  const _UpcomingList({required this.matches});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // En la lista de siguientes va el acrónimo del gremio (más corto).
    final acronyms = ref.watch(playerAcronymsProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 4, bottom: 8),
          child: Text(
            'A CONTINUACIÓN',
            style: AppTextStyles.labelSmall.copyWith(
              letterSpacing: 2,
              fontWeight: FontWeight.w700,
              color: AppColors.grey400,
            ),
          ),
        ),
        if (matches.isEmpty)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text('No hay más encuentros generados por ahora.',
                style:
                    AppTextStyles.bodySmall.copyWith(color: AppColors.grey400)),
          ),
        for (final m in matches)
          Builder(builder: (context) {
            final category = ref.watch(tournamentByIdProvider(m.tournamentId));
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              clipBehavior: Clip.antiAlias,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    CategoryColorStrip(hex: category?.color, width: 6),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          children: [
                            MesaTurnBadge(turn: m.mesaOrder!),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${nameWithAcronym(acronyms, m.homePlayerId, m.homePlayerName)}'
                                    '  vs  '
                                    '${nameWithAcronym(acronyms, m.awayPlayerId, m.awayPlayerName)}',
                                    style: AppTextStyles.titleMedium,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  Text(
                                    [
                                      if (category != null) category.name,
                                      if (m.round != null) m.round!,
                                    ].join(' · '),
                                    style: AppTextStyles.bodySmall
                                        .copyWith(color: AppColors.grey400),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  final bool hasMatches;

  /// Categorías de la mesa todavía sin iniciar (no están en la cola).
  final List<String> notStarted;

  const _EmptyState({required this.hasMatches, this.notStarted = const []});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              hasMatches ? Icons.emoji_events_outlined : Icons.hourglass_empty,
              size: 64,
              color: AppColors.grey400,
            ),
            const SizedBox(height: 16),
            Text(
              hasMatches
                  ? 'No quedan encuentros pendientes'
                  : 'Aún no hay encuentros en esta mesa',
              style: AppTextStyles.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              hasMatches
                  ? 'Si una categoría de eliminación espera la siguiente '
                      'ronda, confírmala desde Encuentros de esa categoría. '
                      'Cuando se genere, aparecerá aquí.'
                  : 'Genera los encuentros de las categorías de esta mesa '
                      'para empezar.',
              style: AppTextStyles.bodySmall.copyWith(color: AppColors.grey400),
              textAlign: TextAlign.center,
            ),
            if (notStarted.isNotEmpty) ...[
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.warning.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.warning),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.play_circle_outline,
                        color: AppColors.warning),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'Sin iniciar en esta mesa: ${notStarted.join(', ')}. '
                        'Inícialas desde la vista de cada categoría para '
                        'que sus encuentros entren al orden.',
                        style: AppTextStyles.bodyMedium
                            .copyWith(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
