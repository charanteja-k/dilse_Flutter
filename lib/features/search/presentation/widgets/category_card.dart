import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../domain/entities/search_category.dart';

/// Responsive matte category tile featuring 25-degree rotated corner artwork,
/// compact `LayoutBuilder` typography scaling (zero RenderFlex overflows), and
/// tactile press/hover spring feedback.
class CategoryCard extends StatefulWidget {
  final SearchCategory category;
  final String artworkUrl;
  final VoidCallback onTap;

  const CategoryCard({
    super.key,
    required this.category,
    this.artworkUrl = '',
    required this.onTap,
  });

  @override
  State<CategoryCard> createState() => _CategoryCardState();
}

class _CategoryCardState extends State<CategoryCard> {
  bool _isPressed = false;
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final baseColor = widget.category.accentColor;
    final surfaceColor = _isHovered
        ? (Color.lerp(baseColor, Colors.white, 0.08) ?? baseColor)
        : baseColor;
    final art = widget.artworkUrl.isNotEmpty
        ? widget.artworkUrl
        : widget.category.thumbnailUrl;

    final scale = _isPressed ? 0.97 : (_isHovered ? 1.02 : 1.0);

    return RepaintBoundary(
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovered = true),
        onExit: (_) => setState(() => _isHovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _isPressed = true),
          onTapUp: (_) => setState(() => _isPressed = false),
          onTapCancel: () => setState(() => _isPressed = false),
          onTap: () {
            HapticFeedback.lightImpact();
            widget.onTap();
          },
          child: AnimatedScale(
            scale: scale,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            child: Container(
              decoration: BoxDecoration(
                color: surfaceColor,
                borderRadius: BorderRadius.circular(8.0),
                border: Border.all(
                  color: Colors.white.withValues(
                    alpha: _isHovered ? 0.20 : 0.08,
                  ),
                  width: 1.0,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.35),
                    blurRadius: 10.0,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8.0),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // Tilted Overflow Artwork
                    Positioned(
                      right: -6.0,
                      bottom: -6.0,
                      child: Transform.rotate(
                        angle: 25 * math.pi / 180,
                        child: Container(
                          width: 68.0,
                          height: 68.0,
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.24),
                            borderRadius: BorderRadius.circular(4.0),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.40),
                                blurRadius: 10.0,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: art.isNotEmpty
                              ? Image.network(
                                  art,
                                  fit: BoxFit.cover,
                                  cacheWidth: 320,
                                  cacheHeight: 320,
                                  filterQuality: FilterQuality.medium,
                                  errorBuilder: (_, _, _) =>
                                      _buildFallbackArtBox(),
                                )
                              : _buildFallbackArtBox(),
                        ),
                      ),
                    ),

                    // Subtle readability vignette on left edge
                    DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.centerLeft,
                          end: Alignment.centerRight,
                          colors: [
                            Colors.black.withValues(alpha: 0.28),
                            Colors.transparent,
                          ],
                          stops: const [0.0, 0.72],
                        ),
                      ),
                    ),

                    // Responsive Foreground Labels
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final maxH = constraints.maxHeight;
                        final maxW = constraints.maxWidth;
                        final isVeryCompact = maxH < 68;
                        final isCompact = maxH < 85;
                        final isNarrow = maxW < 130;

                        final padH = isNarrow ? 8.0 : 12.0;
                        final padV = isVeryCompact
                            ? 6.0
                            : (isCompact ? 8.0 : 12.0);
                        final iconSize = isVeryCompact ? 9.0 : 11.0;
                        final titleSize = isVeryCompact
                            ? 13.0
                            : (isCompact ? 13.5 : 15.0);
                        final subtitleSize = isCompact ? 9.5 : 11.0;
                        final showSubtitle = maxH > 65;

                        return Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: padH,
                            vertical: padV,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: isVeryCompact ? 6.0 : 8.0,
                                      vertical: isVeryCompact ? 3.0 : 4.0,
                                    ),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withValues(
                                        alpha: 0.28,
                                      ),
                                      borderRadius: BorderRadius.circular(10.0),
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: 0.18,
                                        ),
                                        width: 0.8,
                                      ),
                                    ),
                                    child: Icon(
                                      widget.category.icon,
                                      color: Colors.white,
                                      size: iconSize,
                                    ),
                                  ),
                                  if (_isHovered && maxW > 150)
                                    Container(
                                      width: 24.0,
                                      height: 24.0,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        color: Colors.black.withValues(
                                          alpha: 0.35,
                                        ),
                                      ),
                                      child: const Icon(
                                        Icons.play_arrow_rounded,
                                        color: Colors.white,
                                        size: 16.0,
                                      ),
                                    ),
                                ],
                              ),
                              Padding(
                                padding: const EdgeInsets.only(right: 42.0),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      widget.category.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: textTheme.titleMedium?.copyWith(
                                        color: Colors.white,
                                        fontSize: titleSize,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -0.3,
                                        height: 1.15,
                                      ),
                                    ),
                                    if (showSubtitle) ...[
                                      const SizedBox(height: 1.0),
                                      Text(
                                        widget.category.subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: textTheme.bodySmall?.copyWith(
                                          color: Colors.white.withValues(
                                            alpha: 0.82,
                                          ),
                                          fontSize: subtitleSize,
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFallbackArtBox() {
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.25),
      child: Center(
        child: Icon(
          widget.category.icon,
          color: Colors.white.withValues(alpha: 0.72),
          size: 26.0,
        ),
      ),
    );
  }
}
