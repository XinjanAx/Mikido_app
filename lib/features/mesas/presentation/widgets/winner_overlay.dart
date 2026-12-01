import 'dart:async';
import 'dart:math' as math;

import 'package:confetti/confetti.dart';
import 'package:flutter/material.dart';

/// Tipo de cierre del encuentro que se anuncia.
enum WinnerKind {
  /// Ganó un competidor (pantalla del color de su esquina).
  winner,

  /// Empate (liga): gris, con los dos nombres.
  draw,

  /// Ganó por W.O. (rival descalificado): sobrio, sin festejo.
  walkover,

  /// Ganó la categoría (final de eliminación o líder de la liga al
  /// terminar): dorado y con confeti.
  champion,
}

const Color _gold = Color(0xFFFFC107);

/// Anuncio a pantalla completa del ganador al guardar un resultado en Mesa
/// en vivo. Dura unos segundos (más el de campeón) y se salta tocando.
Future<void> showWinnerOverlay(
  BuildContext context, {
  required WinnerKind kind,
  required String name,
  String? guild,
  required Color color,
  required String score,
  String? secondName,
  String? categoryName,
}) {
  final duration = kind == WinnerKind.champion
      ? const Duration(milliseconds: 5000)
      : const Duration(milliseconds: 2600);
  return showGeneralDialog<void>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Cerrar',
    barrierColor: Colors.transparent,
    transitionDuration: const Duration(milliseconds: 250),
    transitionBuilder: (context, anim, _, child) =>
        FadeTransition(opacity: anim, child: child),
    pageBuilder: (dialogContext, _, __) {
      var closed = false;
      return WinnerBanner(
        kind: kind,
        name: name,
        guild: guild,
        color: color,
        score: score,
        secondName: secondName,
        categoryName: categoryName,
        duration: duration,
        onDone: () {
          if (closed) return;
          closed = true;
          Navigator.of(dialogContext).pop();
        },
      );
    },
  );
}

/// Contenido de la animación, del tamaño de donde se ponga: a pantalla
/// completa (campeón, ver [showWinnerOverlay]) o encima del recuadro del
/// encuentro actual en Mesa en vivo. Llama a [onDone] al terminar o al
/// tocarlo.
class WinnerBanner extends StatefulWidget {
  const WinnerBanner({
    super.key,
    required this.kind,
    required this.name,
    this.guild,
    required this.color,
    required this.score,
    this.secondName,
    this.categoryName,
    this.duration = const Duration(milliseconds: 2600),
    required this.onDone,
  });

  final WinnerKind kind;
  final String name;
  final String? guild;
  final Color color;
  final String score;
  final String? secondName;
  final String? categoryName;
  final Duration duration;

  final VoidCallback onDone;

  @override
  State<WinnerBanner> createState() => _WinnerBannerState();
}

class _WinnerBannerState extends State<WinnerBanner>
    with TickerProviderStateMixin {
  late final AnimationController _intro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  )..forward();

  /// Salida: se desvanece en vez de cortarse de golpe.
  late final AnimationController _outro = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 500),
    value: 1,
  );
  ConfettiController? _confetti;
  Timer? _autoClose;
  bool _closed = false;

  bool get _isChampion => widget.kind == WinnerKind.champion;

  @override
  void initState() {
    super.initState();
    if (_isChampion) {
      _confetti = ConfettiController(duration: const Duration(seconds: 3))
        ..play();
    }
    _autoClose = Timer(widget.duration, _close);
  }

  Future<void> _close() async {
    if (_closed || !mounted) return;
    _closed = true;
    _autoClose?.cancel();
    await _outro.animateTo(0, curve: Curves.easeOut);
    if (mounted) widget.onDone();
  }

  @override
  void dispose() {
    _autoClose?.cancel();
    _intro.dispose();
    _outro.dispose();
    _confetti?.dispose();
    super.dispose();
  }

  String get _label {
    switch (widget.kind) {
      case WinnerKind.winner:
        return 'GANADOR';
      case WinnerKind.draw:
        return 'EMPATE';
      case WinnerKind.walkover:
        return 'GANA POR W.O.';
      case WinnerKind.champion:
        return '¡CAMPEÓN!';
    }
  }

  IconData get _icon {
    switch (widget.kind) {
      case WinnerKind.winner:
      case WinnerKind.champion:
        return Icons.emoji_events;
      case WinnerKind.draw:
        return Icons.handshake_outlined;
      case WinnerKind.walkover:
        return Icons.gpp_maybe_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _outro,
      child: LayoutBuilder(
          builder: (context, box) => _build(context, box.biggest)),
    );
  }

  Widget _build(BuildContext context, Size size) {
    // Letras proporcionales al espacio que cubre (se lee de lejos).
    final base = math.min(size.width, size.height * 1.4);
    final background = switch (widget.kind) {
      WinnerKind.draw => const Color(0xFF424242),
      WinnerKind.walkover => Color.lerp(widget.color, Colors.black, 0.45)!,
      WinnerKind.champion => Color.lerp(widget.color, Colors.black, 0.25)!,
      WinnerKind.winner => widget.color,
    };
    final accent = _isChampion ? _gold : Colors.white;

    final pop = CurvedAnimation(parent: _intro, curve: Curves.elasticOut);
    final slide = CurvedAnimation(
        parent: _intro, curve: const Interval(0.2, 1, curve: Curves.easeOut));

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _close,
      child: Material(
        color: Colors.transparent,
        // Borde fino dorado.
        child: Container(
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: _gold,
              width: 2,
            ),
          ),
          child: Stack(
            children: [
              // Fondo del color de la esquina (o dorado oscuro / gris).
              Positioned.fill(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      radius: 1.1,
                      colors: [
                        background.withValues(alpha: 0.96),
                        Color.lerp(background, Colors.black, 0.35)!
                            .withValues(alpha: 0.97),
                      ],
                    ),
                  ),
                ),
              ),
              Center(
                child: Padding(
                  padding: EdgeInsets.all(base * 0.05),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ScaleTransition(
                        scale: pop,
                        child: Icon(_icon, size: base * 0.14, color: accent),
                      ),
                      SizedBox(height: base * 0.015),
                      FadeTransition(
                        opacity: slide,
                        child: Text(
                          _label,
                          style: TextStyle(
                            fontFamily: 'Poppins',
                            fontSize: base * 0.055,
                            fontWeight: FontWeight.w800,
                            letterSpacing: base * 0.006,
                            color: accent,
                          ),
                        ),
                      ),
                      if (_isChampion && widget.categoryName != null)
                        FadeTransition(
                          opacity: slide,
                          child: Text(
                            widget.categoryName!.toUpperCase(),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: base * 0.03,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 2,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                      SizedBox(height: base * 0.02),
                      ScaleTransition(
                        scale: pop,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            widget.kind == WinnerKind.draw &&
                                    widget.secondName != null
                                ? '${widget.name}\n${widget.secondName}'
                                : widget.name,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: base * 0.09,
                              height: 1.1,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              shadows: const [
                                Shadow(blurRadius: 18, color: Colors.black45),
                              ],
                            ),
                          ),
                        ),
                      ),
                      if (widget.guild != null &&
                          widget.kind != WinnerKind.draw)
                        FadeTransition(
                          opacity: slide,
                          child: Text(
                            widget.guild!,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: base * 0.032,
                              color: Colors.white70,
                            ),
                          ),
                        ),
                      SizedBox(height: base * 0.025),
                      FadeTransition(
                        opacity: slide,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                              horizontal: base * 0.035, vertical: base * 0.008),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.25),
                            borderRadius: BorderRadius.circular(base * 0.02),
                            border: Border.all(
                                color: accent.withValues(alpha: 0.6), width: 2),
                          ),
                          child: Text(
                            widget.score,
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              fontSize: base * 0.05,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              fontFeatures: const [
                                FontFeature.tabularFigures()
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Confeti solo para el campeón: desde arriba a la izquierda,
              // al centro y a la derecha.
              if (_confetti != null)
                for (final align in const [
                  Alignment.topLeft,
                  Alignment.topCenter,
                  Alignment.topRight,
                ])
                  Align(
                    alignment: align,
                    child: ConfettiWidget(
                      confettiController: _confetti!,
                      blastDirectionality: BlastDirectionality.explosive,
                      emissionFrequency: 0.06,
                      numberOfParticles: 18,
                      gravity: 0.25,
                      shouldLoop: false,
                      colors: [
                        _gold,
                        const Color(0xFFFFE082),
                        widget.color,
                        Colors.white,
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
