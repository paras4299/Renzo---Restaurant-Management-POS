import 'package:flutter/material.dart';
import '../theme/design_system.dart';

/// Renzo brand logo widget - used across POS and Captain app
class RenzoLogo extends StatelessWidget {
  final double size;
  final bool showTagline;
  final bool darkBackground;

  const RenzoLogo({super.key, this.size = 1.0, this.showTagline = false, this.darkBackground = false});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Logo image
        ClipRRect(
          borderRadius: BorderRadius.circular(16 * size),
          child: Image.asset(
            'assets/images/renzo_logo.png',
            width: 80 * size,
            height: 80 * size,
            fit: BoxFit.contain,
          ),
        ),
        SizedBox(height: 12 * size),
        // Brand name
        Text(
          'RENZO',
          style: TextStyle(
            color: darkBackground ? Colors.white : const Color(0xFF1A1A2E),
            fontSize: 28 * size,
            fontWeight: FontWeight.w900,
            letterSpacing: 3,
          ),
        ),
        if (showTagline) ...[
          SizedBox(height: 4 * size),
          Text(
            'Restaurant POS System',
            style: TextStyle(
              color: darkBackground ? AppColors.textDisabled : const Color(0xFF888888),
              fontSize: 12 * size,
              fontWeight: FontWeight.w400,
              letterSpacing: 1,
            ),
          ),
        ],
      ],
    );
  }
}

/// Compact inline logo for navbar/headers
class RenzoLogoInline extends StatelessWidget {
  const RenzoLogoInline({super.key});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: Image.asset(
            'assets/images/renzo_logo.png',
            width: 32,
            height: 32,
            fit: BoxFit.contain,
          ),
        ),
        const SizedBox(width: 8),
        const Text(
          'RENZO',
          style: TextStyle(
            color: Color(0xFF333333),
            fontWeight: FontWeight.w800,
            fontSize: 16,
            letterSpacing: 1,
          ),
        ),
      ],
    );
  }
}
