import 'package:flutter/material.dart';

import '../../features/auth/views/widgets/google_brand_mark.dart';
import '../extensions/context_extensions.dart';

/// Universal monochrome DilSe "d"-note emblem backed by the bundled
/// transparent glyph asset ([assetPath]), tinted strictly via context tokens
/// so it renders crisply in both OLED Dark and Clean Light modes.
///
/// Adheres to AGENTS.md Invariants 2, 3 & 4.
class DilSeLogo extends StatelessWidget {
  static const String assetPath = 'assets/dilse_logo_mark.png';
  static const String solidAssetPath = 'assets/dilse_logo.png';

  final double? size;
  final Color? color;

  const DilSeLogo({
    super.key,
    this.size,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final effectiveSize = size ?? context.sizes.iconLg;
    final effectiveColor = color ?? context.colors.textPrimary;

    return Image.asset(
      assetPath,
      width: effectiveSize,
      height: effectiveSize,
      fit: BoxFit.contain,
      color: effectiveColor,
      colorBlendMode: BlendMode.srcIn,
      filterQuality: FilterQuality.high,
      semanticLabel: 'DilSe Logo',
      errorBuilder: (_, _, _) => CustomPaint(
        size: Size(effectiveSize, effectiveSize),
        painter: DilSeLogoPainter(
          color: effectiveColor,
          traceProgress: 1.0,
          fillProgress: 1.0,
        ),
      ),
    );
  }
}
