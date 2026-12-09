import 'package:flutter/material.dart';
import '../../../core/extensions/context_extensions.dart';

/// Rotating Vinyl Record Player with realistic physical grooves and ambient optical sheen.
/// Pure presentation widget following AGENTS.md Invariant 2 (tokenized context delivery).
class VinylRecordPlayer extends StatefulWidget {
  final String imageUrl;
  final bool isPlaying;
  final Color dominantColor;
  final Color vibrantColor;
  final double size;

  const VinylRecordPlayer({
    super.key,
    required this.imageUrl,
    required this.isPlaying,
    required this.dominantColor,
    required this.vibrantColor,
    this.size = 280,
  });

  @override
  State<VinylRecordPlayer> createState() => _VinylRecordPlayerState();
}

class _VinylRecordPlayerState extends State<VinylRecordPlayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _rotationController;

  @override
  void initState() {
    super.initState();
    _rotationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 18),
    );

    if (widget.isPlaying) {
      _rotationController.repeat();
    }
  }

  @override
  void didUpdateWidget(covariant VinylRecordPlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isPlaying != oldWidget.isPlaying) {
      if (widget.isPlaying) {
        _rotationController.repeat();
      } else {
        _rotationController.stop();
      }
    }
  }

  @override
  void dispose() {
    _rotationController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final discSize = widget.size;
    final labelSize = discSize * 0.42;

    return Center(
      child: Stack(
        alignment: Alignment.center,
        children: [
          // 1. Subtle Monochrome Halo Behind the Vinyl (no neon glows)
          AnimatedContainer(
            duration: const Duration(milliseconds: 500),
            width: discSize * 0.96,
            height: discSize * 0.96,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: context.colors.textPrimary.withAlpha(
                    widget.isPlaying ? 26 : 12,
                  ),
                  blurRadius: 32,
                  spreadRadius: 2,
                ),
                BoxShadow(
                  color: context.colors.oledBackground.withAlpha(90),
                  blurRadius: 36,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
          ),

          // 2. The Rotating Vinyl Disc
          RotationTransition(
            turns: _rotationController,
            child: Container(
              width: discSize,
              height: discSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: const Color(0xFF101014),
                border: Border.all(
                  color: context.colors.solidMatteBorder,
                  width: context.sizes.borderThin,
                ),
              ),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Realistic Vinyl Grooves & Optical Light Sheen
                  Positioned.fill(
                    child: CustomPaint(painter: _VinylGroovesPainter()),
                  ),

                  // Center Label (Song Album Artwork)
                  ClipOval(
                    child: SizedBox(
                      width: labelSize,
                      height: labelSize,
                      child: Stack(
                        alignment: Alignment.center,
                        children: [
                          widget.imageUrl.isNotEmpty
                              ? Image.network(
                                  widget.imageUrl,
                                  fit: BoxFit.cover,
                                  width: labelSize,
                                  height: labelSize,
                                  errorBuilder: (context, error, stackTrace) =>
                                      Container(
                                        color: context.colors.cardDarkSurface,
                                        child: Icon(
                                          Icons.music_note_rounded,
                                          color: context.colors.textSecondary,
                                          size: context.sizes.iconLg,
                                        ),
                                      ),
                                )
                              : Container(
                                  color: context.colors.cardDarkSurface,
                                  child: Icon(
                                    Icons.music_note_rounded,
                                    color: context.colors.textSecondary,
                                    size: context.sizes.iconLg,
                                  ),
                                ),
                          // Subtle dark rim around artwork label
                          Container(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: context.colors.oledBackground.withAlpha(
                                  128,
                                ),
                                width: 2,
                              ),
                            ),
                          ),
                          // Center Spindle Hole
                          Container(
                            width: context.sizes.iconSm,
                            height: context.sizes.iconSm,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: context.colors.oledBackground,
                              border: Border.all(
                                color: context.colors.solidMatteBorder,
                                width: context.sizes.borderThin * 2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Custom painter rendering realistic micro-grooves and dual optical sheen across the vinyl disc.
class _VinylGroovesPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    final groovePaint = Paint()
      ..color = const Color(0xFFFFFFFF).withAlpha(14)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.9;

    // Concentric vinyl groove tracks
    const int numGrooves = 18;
    final double startRadius = radius * 0.44;
    final double step = (radius * 0.92 - startRadius) / numGrooves;

    for (int i = 0; i < numGrooves; i++) {
      canvas.drawCircle(center, startRadius + (i * step), groovePaint);
    }

    // Subtle lacquer highlight arc (matte monochrome)
    final sheenPaint = Paint()
      ..shader = SweepGradient(
        colors: [
          Colors.transparent,
          const Color(0xFFFFFFFF).withAlpha(16),
          Colors.transparent,
          Colors.transparent,
          const Color(0xFFFFFFFF).withAlpha(16),
          Colors.transparent,
        ],
        stops: const [0.0, 0.22, 0.45, 0.5, 0.72, 0.95],
      ).createShader(Rect.fromCircle(center: center, radius: radius));

    canvas.drawCircle(center, radius, sheenPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
