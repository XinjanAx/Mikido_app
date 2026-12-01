import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:vibration/vibration.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';

/// Amarillo de las faltas: el reloj palpita con este color cada segundo.
const Color _yellow = Color(0xFFFFC107);

/// Tamaño del tiempo en escritorio.
const double _timeFontSize = 60;

/// Tamaño del número de round ("1/3") en escritorio.
const double _roundFontSize = 39;

/// Duración legible: menos de un minuto en segundos ("30 seg"), si no
/// "mm:ss min".
String formatDuration(int totalSeconds) => totalSeconds < 60
    ? '$totalSeconds seg'
    : '${formatClock(totalSeconds)} min';

String formatClock(int totalSeconds) {
  final m = totalSeconds ~/ 60;
  final s = totalSeconds % 60;
  return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
}

// ---------------------------------------------------------------------------
// Estado del cronómetro
// ---------------------------------------------------------------------------

enum ClockPhase {
  /// Listo para empezar (round 1, tiempo completo).
  ready,

  /// Corriendo (un round o el descanso, ver [MatchClockController.isResting]).
  running,
  paused,

  /// Terminó un round (y su descanso, si hay) y quedan más: el próximo
  /// toque arranca el siguiente.
  roundOver,

  /// Terminó el último round.
  finished,
}

/// Cronómetro regresivo de un encuentro: [rounds] rounds de [roundSeconds]
/// segundos con [restSeconds] de descanso entre uno y otro (el descanso
/// arranca solo al terminar el round). Vive en la pantalla (no se guarda):
/// al pasar al siguiente encuentro se crea uno nuevo con la configuración
/// de su categoría.
///
/// Mide con un reloj de pared (no sumando ticks), así no se atrasa aunque
/// el dispositivo vaya lento.
class MatchClockController extends ChangeNotifier {
  MatchClockController({
    required int roundSeconds,
    required int rounds,
    required int restSeconds,
  })  : _roundSeconds = roundSeconds,
        _rounds = rounds,
        _restSeconds = restSeconds;

  /// Aviso (una vibración) cuando quedan estos segundos.
  static const int warningSeconds = 10;

  int _roundSeconds;
  int _rounds;
  int _restSeconds;
  int _round = 1;
  bool _resting = false;
  ClockPhase _phase = ClockPhase.ready;

  /// Tiempo corrido del tramo actual (round o descanso) antes de la última
  /// reanudación.
  Duration _elapsedBefore = Duration.zero;
  DateTime? _startedAt;
  Timer? _ticker;
  bool _warned = false;

  /// Sube en 1 con cada segundo que pasa con el reloj corriendo (el widget
  /// lo usa para palpitar).
  int secondTick = 0;
  int _lastShown = -1;

  int get roundSeconds => _roundSeconds;
  int get rounds => _rounds;
  int get restSeconds => _restSeconds;
  int get round => _round;
  ClockPhase get phase => _phase;
  bool get isRunning => _phase == ClockPhase.running;

  /// true durante el descanso entre rounds (corriendo o en pausa).
  bool get isResting => _resting;

  /// Últimos 10 segundos de un round o de un descanso (corriendo o en
  /// pausa): la pantalla muestra el aviso visual.
  bool get inFinalCountdown {
    if (_phase != ClockPhase.running && _phase != ClockPhase.paused) {
      return false;
    }
    final left = remainingSeconds;
    return left > 0 &&
        left <= warningSeconds &&
        _segmentSeconds > warningSeconds;
  }

  /// true si nunca arrancó (se puede reconfigurar sin perder nada).
  bool get isPristine => _phase == ClockPhase.ready && _round == 1;

  int get _segmentSeconds => _resting ? _restSeconds : _roundSeconds;

  Duration get _elapsed =>
      _elapsedBefore +
      (_startedAt == null
          ? Duration.zero
          : DateTime.now().difference(_startedAt!));

  /// Segundos restantes del tramo actual (redondeado hacia arriba: muestra
  /// 03:00 hasta que pasa el primer segundo completo).
  int get remainingSeconds {
    final ms = _segmentSeconds * 1000 - _elapsed.inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  /// Toque en el reloj: inicia, pausa, reanuda o arranca el siguiente round.
  void toggle() {
    switch (_phase) {
      case ClockPhase.ready:
      case ClockPhase.paused:
        _start();
      case ClockPhase.running:
        _pause();
      case ClockPhase.roundOver:
        _round++;
        _beginSegment(resting: false);
        _start();
      case ClockPhase.finished:
        break;
    }
  }

  void _beginSegment({required bool resting}) {
    _resting = resting;
    _elapsedBefore = Duration.zero;
    _startedAt = null;
    _warned = false;
  }

  void _start() {
    _startedAt = DateTime.now();
    _phase = ClockPhase.running;
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) => _tick());
    _lastShown = remainingSeconds;
    notifyListeners();
  }

  void _pause() {
    _elapsedBefore = _elapsed;
    _startedAt = null;
    _ticker?.cancel();
    _phase = ClockPhase.paused;
    notifyListeners();
  }

  void _tick() {
    final left = remainingSeconds;
    if (left == _lastShown) return;
    _lastShown = left;
    if (left > 0) {
      // Aviso a los 10 s del final (round y descanso), solo si el tramo
      // dura más que eso.
      if (!_warned &&
          left <= warningSeconds &&
          _segmentSeconds > warningSeconds) {
        _warned = true;
        _vibrate(const [0, 500]);
      }
      secondTick++;
      notifyListeners();
      return;
    }

    // Terminó el tramo.
    _ticker?.cancel();
    _startedAt = null;
    secondTick++;
    SystemSound.play(SystemSoundType.alert);
    if (_resting) {
      // Fin del descanso: el próximo round arranca con un toque.
      _elapsedBefore = Duration(seconds: _restSeconds);
      _phase = ClockPhase.roundOver;
      _vibrate(const [0, 600, 250, 600]);
    } else if (_round >= _rounds) {
      _elapsedBefore = Duration(seconds: _roundSeconds);
      _phase = ClockPhase.finished;
      _vibrate(const [0, 700, 250, 700, 250, 1200]);
    } else if (_restSeconds > 0) {
      // Fin del round: el descanso arranca solo.
      _vibrate(const [0, 600, 250, 600]);
      _beginSegment(resting: true);
      _start();
      return; // _start ya notificó
    } else {
      _elapsedBefore = Duration(seconds: _roundSeconds);
      _phase = ClockPhase.roundOver;
      _vibrate(const [0, 600, 250, 600]);
    }
    notifyListeners();
  }

  /// Celular: vibración notoria (no la "háptica" de toque, que el sistema
  /// puede tener apagada). En escritorio no hace nada.
  static Future<void> _vibrate(List<int> pattern) async {
    if (kIsWeb || !(Platform.isAndroid || Platform.isIOS)) return;
    try {
      if (!await Vibration.hasVibrator()) return;
      await Vibration.vibrate(pattern: pattern);
    } catch (_) {
      // Sin vibrador o plugin no disponible.
    }
  }

  /// Vuelve al round 1 con el tiempo completo, detenido.
  void reset() {
    _ticker?.cancel();
    _beginSegment(resting: false);
    _round = 1;
    _phase = ClockPhase.ready;
    _lastShown = -1;
    notifyListeners();
  }

  /// Cambia la configuración y reinicia.
  void configure({
    required int roundSeconds,
    required int rounds,
    required int restSeconds,
  }) {
    _roundSeconds = roundSeconds;
    _rounds = rounds;
    _restSeconds = restSeconds;
    reset();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }
}

// ---------------------------------------------------------------------------
// Reloj en pantalla
// ---------------------------------------------------------------------------

/// Reloj de Mesa en vivo: round arriba, tiempo en grande y estado abajo.
/// Un toque pausa/reanuda; el menú ⋮ tiene Editar y Reiniciar. Mientras
/// corre, palpita en amarillo cada segundo.
class MatchClock extends StatefulWidget {
  const MatchClock({
    super.key,
    required this.controller,
    required this.onEdit,
    required this.onReset,
    this.compact = false,
  });

  final MatchClockController controller;
  final VoidCallback onEdit;
  final VoidCallback onReset;

  /// Celular: un poco más chico.
  final bool compact;

  @override
  State<MatchClock> createState() => _MatchClockState();
}

class _MatchClockState extends State<MatchClock>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
    value: 1, // sin palpitar al aparecer
  );
  int _seenTick = 0;

  @override
  void initState() {
    super.initState();
    _seenTick = widget.controller.secondTick;
    widget.controller.addListener(_onClock);
  }

  @override
  void didUpdateWidget(MatchClock old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onClock);
      widget.controller.addListener(_onClock);
      _seenTick = widget.controller.secondTick;
      _pulse.value = 1;
    }
  }

  void _onClock() {
    final c = widget.controller;
    if (c.secondTick != _seenTick) {
      _seenTick = c.secondTick;
      _pulse.forward(from: 0);
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onClock);
    _pulse.dispose();
    super.dispose();
  }

  String _status(MatchClockController c) {
    switch (c.phase) {
      case ClockPhase.ready:
        return 'TOCA PARA INICIAR';
      case ClockPhase.running:
        return c.isResting ? 'DESCANSO · TOCA PARA PAUSAR' : 'TOCA PARA PAUSAR';
      case ClockPhase.paused:
        return c.isResting
            ? 'DESCANSO EN PAUSA · TOCA PARA SEGUIR'
            : 'EN PAUSA · TOCA PARA SEGUIR';
      case ClockPhase.roundOver:
        return c.isResting
            ? 'FIN DEL DESCANSO · TOCA PARA EL ROUND ${c.round + 1}'
            : 'FIN DEL ROUND ${c.round} · TOCA PARA EL ${c.round + 1}';
      case ClockPhase.finished:
        return '¡TIEMPO!';
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.controller;
    final compact = widget.compact;
    final ended =
        c.phase == ClockPhase.finished || c.phase == ClockPhase.roundOver;
    // Tema claro/oscuro (leerlo de Theme hace que el reloj se redibuje al
    // cambiar de tema). En claro el amarillo del texto es más oscuro para
    // que se lea sobre fondo blanco; el borde sigue igual al de FALTA.
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final background =
        isDark ? const Color(0xFF15181D) : AppColors.surfaceVariant;
    final textYellow = isDark ? _yellow : const Color(0xFFD08A00);
    // Descanso: el tiempo en verde para distinguirlo del round.
    final restColor =
        isDark ? const Color(0xFF66BB6A) : const Color(0xFF2E7D32);
    // Últimos 10 s: rojo (round) o verde (descanso), con franja de aviso.
    final warn = c.inFinalCountdown;
    final warnColor = c.isResting ? restColor : AppColors.error;
    final baseColor = warn
        ? warnColor
        : ended
            ? AppColors.error
            : c.phase == ClockPhase.paused
                ? AppColors.grey400
                : c.isResting
                    ? restColor
                    : AppColors.textPrimary;
    // Color al que late cada segundo: amarillo normal; en el aviso, el
    // mismo color de aviso más claro (más fuerte que el amarillo).
    final pulseColor = warn
        ? Color.lerp(warnColor, Colors.white, isDark ? 0.35 : 0.0)!
        : textYellow;
    final pulseBg = warn ? warnColor : _yellow;

    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        // 1 justo al cambiar de segundo → 0 al terminar la animación.
        final p =
            c.isRunning ? 1 - Curves.easeOut.transform(_pulse.value) : 0.0;
        final textColor = Color.lerp(baseColor, pulseColor, p)!;
        // Solo palpita el color (el tamaño no cambia).
        // El brillo exterior se dibuja acá con el MISMO valor p que el color
        // de los números (antes lo hacía la elevación de Material, que
        // calcula su sombra aparte y quedaba desfasada medio segundo).
        return RepaintBoundary(
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(10),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
                if (p > 0)
                  BoxShadow(
                    color: pulseBg.withValues(alpha: 0.55 * p),
                    blurRadius: 22,
                    spreadRadius: 1,
                  ),
              ],
            ),
            child: Material(
              animationDuration: Duration.zero,
              color: Color.lerp(
                background,
                ended ? AppColors.error : pulseBg,
                ended
                    ? (isDark ? 0.25 : 0.15)
                    : (warn ? 0.35 : (isDark ? 0.18 : 0.22)) * p,
              ),
              // Mismo borde que el botón FALTA: amarillo, 1.5, radio 10.
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
                side: const BorderSide(color: _yellow, width: 1.5),
              ),
              elevation: 0,
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: c.phase == ClockPhase.finished ? null : c.toggle,
                canRequestFocus: false,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                      compact ? 14 : 18, 6, 4, compact ? 8 : 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(width: 32), // equilibra el menú ⋮
                          // Round actual (número arriba del reloj). En
                          // escritorio solo "1/3" a 39 px, con aire arriba
                          // para no quedar pegado al borde; en celular
                          // "ROUND 1/3" chico.
                          Padding(
                            padding: EdgeInsets.only(top: compact ? 0 : 8),
                            child: Text(
                              compact
                                  ? 'ROUND ${c.round}/${c.rounds}'
                                  : '${c.round}/${c.rounds}',
                              style: compact
                                  ? AppTextStyles.labelSmall.copyWith(
                                      color: textYellow,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 1.5,
                                      fontSize: 12,
                                    )
                                  : TextStyle(
                                      fontFamily: 'Poppins',
                                      fontSize: _roundFontSize,
                                      height: 1.1,
                                      fontWeight: FontWeight.w800,
                                      color: textYellow,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures()
                                      ],
                                    ),
                            ),
                          ),
                          SizedBox(
                            width: 32,
                            height: 32,
                            child: PopupMenuButton<String>(
                              // Con el tiempo corriendo no se puede editar ni
                              // reiniciar (primero hay que pausar).
                              enabled: !c.isRunning,
                              tooltip: c.isRunning
                                  ? 'Pausa el reloj para editarlo'
                                  : 'Opciones del cronómetro',
                              padding: EdgeInsets.zero,
                              iconSize: 20,
                              icon: Icon(Icons.more_vert,
                                  color: c.isRunning
                                      ? AppColors.grey400.withValues(alpha: 0.3)
                                      : AppColors.grey400),
                              onSelected: (v) => v == 'edit'
                                  ? widget.onEdit()
                                  : widget.onReset(),
                              itemBuilder: (_) => const [
                                PopupMenuItem(
                                  value: 'edit',
                                  child: ListTile(
                                    leading: Icon(Icons.tune),
                                    title: Text('Editar'),
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'reset',
                                  child: ListTile(
                                    leading: Icon(Icons.restart_alt),
                                    title: Text('Reiniciar'),
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      Padding(
                        padding: const EdgeInsets.only(right: 14),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (c.phase == ClockPhase.paused)
                              Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Icon(Icons.pause_circle_filled,
                                    color: textColor, size: compact ? 26 : 32),
                              ),
                            Text(
                              formatClock(c.remainingSeconds),
                              style: TextStyle(
                                fontFamily: 'Poppins',
                                fontSize: compact ? 46 : _timeFontSize,
                                height: 1.05,
                                fontWeight: FontWeight.w800,
                                color: textColor,
                                fontFeatures: const [
                                  FontFeature.tabularFigures()
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (warn)
                        // Franja de aviso: se lee de lejos.
                        Container(
                          margin: const EdgeInsets.only(right: 14, top: 2),
                          padding: EdgeInsets.symmetric(
                              horizontal: 10, vertical: compact ? 3 : 5),
                          decoration: BoxDecoration(
                            color: warnColor,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            c.isResting
                                ? 'ÚLTIMOS 10 SEG DE DESCANSO'
                                : 'ÚLTIMOS 10 SEGUNDOS',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              fontSize: compact ? 11 : 15,
                              letterSpacing: 1,
                            ),
                          ),
                        )
                      else
                        Padding(
                          padding: const EdgeInsets.only(right: 14),
                          child: Text(
                            _status(c),
                            textAlign: TextAlign.center,
                            style: AppTextStyles.labelSmall.copyWith(
                              color:
                                  ended ? AppColors.error : AppColors.grey400,
                              fontWeight: FontWeight.w700,
                              fontSize: compact ? 9 : 10,
                              letterSpacing: 0.8,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Configuración (formulario de categoría y menú Editar)
// ---------------------------------------------------------------------------

/// Duración de cada round (pasos de 30 s), cantidad de rounds y, con más
/// de un round, el descanso entre ellos (pasos de 15 s).
class ClockConfigFields extends StatelessWidget {
  const ClockConfigFields({
    super.key,
    required this.roundSeconds,
    required this.rounds,
    required this.restSeconds,
    required this.onChanged,
  });

  final int roundSeconds;
  final int rounds;
  final int restSeconds;
  final void Function(int roundSeconds, int rounds, int restSeconds) onChanged;

  static const int minSeconds = 30;
  static const int maxSeconds = 30 * 60;
  static const int step = 30;
  static const int maxRounds = 12;
  static const int minRest = 15;
  static const int maxRest = 5 * 60;
  static const int restStep = 15;

  @override
  Widget build(BuildContext context) {
    final total = roundSeconds * rounds + restSeconds * (rounds - 1);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _Stepper(
          icon: Icons.timer_outlined,
          label: 'Tiempo de cada round',
          value: formatDuration(roundSeconds),
          onMinus: roundSeconds > minSeconds
              ? () => onChanged(roundSeconds - step, rounds, restSeconds)
              : null,
          onPlus: roundSeconds < maxSeconds
              ? () => onChanged(roundSeconds + step, rounds, restSeconds)
              : null,
        ),
        const SizedBox(height: 10),
        _Stepper(
          icon: Icons.repeat,
          label: 'Rounds por encuentro',
          value: '$rounds',
          onMinus: rounds > 1
              ? () => onChanged(roundSeconds, rounds - 1, restSeconds)
              : null,
          onPlus: rounds < maxRounds
              ? () => onChanged(roundSeconds, rounds + 1, restSeconds)
              : null,
        ),
        // El descanso solo tiene sentido con más de un round.
        if (rounds > 1) ...[
          const SizedBox(height: 10),
          _Stepper(
            icon: Icons.self_improvement,
            label: 'Descanso entre rounds',
            value: formatDuration(restSeconds),
            onMinus: restSeconds > minRest
                ? () => onChanged(roundSeconds, rounds, restSeconds - restStep)
                : null,
            onPlus: restSeconds < maxRest
                ? () => onChanged(roundSeconds, rounds, restSeconds + restStep)
                : null,
          ),
        ],
        const SizedBox(height: 8),
        Text(
          rounds == 1
              ? 'Cada encuentro dura ${formatDuration(roundSeconds)}.'
              : '$rounds rounds de ${formatDuration(roundSeconds)} con '
                  '${formatDuration(restSeconds)} de descanso '
                  '(${formatDuration(math.min(total, 99 * 60 + 59))} en total).',
          style: AppTextStyles.bodySmall.copyWith(color: AppColors.grey400),
        ),
      ],
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.icon,
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 6),
      decoration: BoxDecoration(
        color: AppColors.surfaceVariant,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20, color: AppColors.grey400),
          const SizedBox(width: 10),
          Expanded(child: Text(label, style: AppTextStyles.bodyMedium)),
          IconButton(
            onPressed: onMinus,
            icon: const Icon(Icons.remove_circle_outline),
            tooltip: 'Menos',
          ),
          SizedBox(
            width: 84,
            child: Text(
              value,
              textAlign: TextAlign.center,
              style: AppTextStyles.titleMedium.copyWith(
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          IconButton(
            onPressed: onPlus,
            icon: const Icon(Icons.add_circle_outline),
            tooltip: 'Más',
          ),
        ],
      ),
    );
  }
}

/// Menú ⋮ → Editar: nueva configuración para el encuentro actual y,
/// opcionalmente, para toda la categoría. null si canceló.
Future<({int roundSeconds, int rounds, int restSeconds, bool forCategory})?>
    showClockEditDialog(
  BuildContext context, {
  required int roundSeconds,
  required int rounds,
  required int restSeconds,
  required String categoryName,
}) {
  var seconds = roundSeconds;
  var count = rounds;
  var rest = restSeconds;
  var forCategory = false;
  return showDialog(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setState) => AlertDialog(
        title: const Text('Editar cronómetro'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClockConfigFields(
                roundSeconds: seconds,
                rounds: count,
                restSeconds: rest,
                onChanged: (s, r, d) => setState(() {
                  seconds = s;
                  count = r;
                  rest = d;
                }),
              ),
              const SizedBox(height: 8),
              CheckboxListTile(
                value: forCategory,
                onChanged: (v) => setState(() => forCategory = v ?? false),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                title: Text('Guardar también en $categoryName'),
                subtitle: const Text(
                    'Los siguientes encuentros de la categoría usarán esta '
                    'configuración.'),
              ),
              Text(
                'El cronómetro de este encuentro se reinicia.',
                style:
                    AppTextStyles.bodySmall.copyWith(color: AppColors.warning),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, (
              roundSeconds: seconds,
              rounds: count,
              restSeconds: rest,
              forCategory: forCategory,
            )),
            child: const Text('Aplicar'),
          ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Aviso de los últimos 10 segundos en todo el recuadro del encuentro
// ---------------------------------------------------------------------------

/// Envuelve el recuadro del encuentro: en los últimos 10 s de un round (o
/// de un descanso) dibuja encima un borde grueso que late cada segundo,
/// rojo (o verde en el descanso). Se ve de lejos y no tapa nada: el borde
/// va por encima del recuadro y no recibe toques.
class ClockAlertFrame extends StatefulWidget {
  const ClockAlertFrame({
    super.key,
    required this.controller,
    required this.child,
    this.borderRadius = 16,
  });

  final MatchClockController controller;
  final Widget child;
  final double borderRadius;

  @override
  State<ClockAlertFrame> createState() => _ClockAlertFrameState();
}

class _ClockAlertFrameState extends State<ClockAlertFrame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 650),
    value: 1,
  );
  int _seenTick = 0;
  bool _warn = false;

  @override
  void initState() {
    super.initState();
    _seenTick = widget.controller.secondTick;
    widget.controller.addListener(_onClock);
  }

  @override
  void didUpdateWidget(ClockAlertFrame old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_onClock);
      widget.controller.addListener(_onClock);
      _seenTick = widget.controller.secondTick;
      _warn = widget.controller.inFinalCountdown;
    }
  }

  void _onClock() {
    final c = widget.controller;
    final warn = c.inFinalCountdown;
    if (c.secondTick != _seenTick) {
      _seenTick = c.secondTick;
      if (warn && c.isRunning) _pulse.forward(from: 0);
    }
    if (warn != _warn) setState(() => _warn = warn);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onClock);
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final color = widget.controller.isResting
        ? (isDark ? const Color(0xFF66BB6A) : const Color(0xFF2E7D32))
        : AppColors.error;
    return Stack(
      children: [
        widget.child,
        if (_warn)
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: _pulse,
                builder: (context, _) {
                  // Late fuerte al cambiar de segundo y baja sin apagarse.
                  final p = widget.controller.isRunning
                      ? 1 - Curves.easeOut.transform(_pulse.value)
                      : 0.0;
                  return DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(widget.borderRadius),
                      border: Border.all(
                        color: color.withValues(alpha: 0.55 + 0.45 * p),
                        width: 4 + 4 * p,
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}
