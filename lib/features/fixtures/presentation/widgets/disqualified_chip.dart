import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_text_styles.dart';

/// Etiqueta roja para un participante descalificado (3 faltas) o un
/// encuentro anulado / ganado por W.O.
class DisqualifiedChip extends StatelessWidget {
  final String label;
  const DisqualifiedChip({super.key, this.label = 'DESC.'});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: AppColors.error,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: AppTextStyles.labelSmall.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          fontSize: 10,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

/// Faltas de un competidor en un encuentro, como tarjetitas (amarillas;
/// roja la 3ra). No muestra nada si no tiene faltas.
class FoulCards extends StatelessWidget {
  final int fouls;
  const FoulCards({super.key, required this.fouls});

  @override
  Widget build(BuildContext context) {
    if (fouls <= 0) return const SizedBox.shrink();
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < fouls.clamp(0, 3); i++)
          Container(
            width: 7,
            height: 10,
            margin: const EdgeInsets.only(left: 2),
            decoration: BoxDecoration(
              color: i == 2 ? AppColors.error : const Color(0xFFFFC107),
              borderRadius: BorderRadius.circular(1.5),
            ),
          ),
      ],
    );
  }
}
