import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/theme/tokens/app_colors.dart';
import '../../data/datasources/curated_artists_catalog.dart';
import '../../domain/usecases/get_dynamic_artists_usecase.dart';

/// Matte Obsidian featured artist card featuring an unobstructed portrait-framed
/// artist photo (top-aligned `Alignment(0, -0.35)` so faces never clip), a clean
/// circular monogram fallback medallion, a corner badge pill, and a dedicated
/// dark nameplate below so text never covers an artist's face.
class ArtistCard extends StatefulWidget {
  final DynamicArtistItem artist;
  final VoidCallback onTap;

  const ArtistCard({super.key, required this.artist, required this.onTap});

  @override
  State<ArtistCard> createState() => _ArtistCardState();
}

class _ArtistCardState extends State<ArtistCard> {
  bool _isPressed = false;
  bool _isHovered = false;

  String _initials(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return '?';
    if (parts.length == 1) return parts.first[0].toUpperCase();
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors =
        theme.extension<AppColors>() ??
        (isDark ? AppColors.dark : AppColors.light);
    final textTheme = theme.textTheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final cachePx = (260 * dpr).round().clamp(200, 720);
    final imageUrl = widget.artist.imageUrl;
    final hasLegitPhoto = PlaylistArtistFilter.isLegitimateArtistImage(
      imageUrl,
    );

    final scale = _isPressed ? 0.96 : (_isHovered ? 1.02 : 1.0);
    final cardSurface = colors.cardDarkSurface;
    final borderColor = _isHovered
        ? colors.textPrimary.withValues(alpha: 0.36)
        : colors.solidMatteBorder;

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
                color: cardSurface,
                borderRadius: BorderRadius.circular(18.0),
                border: Border.all(color: borderColor, width: 1.0),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.08),
                    blurRadius: 12.0,
                    offset: const Offset(0, 6),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18.0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Upper Portrait Frame — completely unobstructed by artist name/subtitle
                    Expanded(
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          if (hasLegitPhoto)
                            Image.network(
                              imageUrl,
                              fit: BoxFit.cover,
                              alignment: const Alignment(0.0, -0.35),
                              cacheWidth: cachePx,
                              cacheHeight: cachePx,
                              filterQuality: FilterQuality.high,
                              errorBuilder: (_, _, _) =>
                                  _buildInitialsPlaceholder(context),
                            )
                          else
                            _buildInitialsPlaceholder(context),

                          // Subtle bottom-edge blend only (keeps face 100% bright & clear)
                          if (hasLegitPhoto)
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              height: 36,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.transparent,
                                      cardSurface.withValues(alpha: 0.85),
                                    ],
                                  ),
                                ),
                              ),
                            ),

                          if (_isHovered)
                            ColoredBox(
                              color: colors.textPrimary.withValues(alpha: 0.04),
                            ),

                          // Compact top-left status badge tucked cleanly away from center face
                          Positioned(
                            top: 8.0,
                            left: 8.0,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7.0,
                                vertical: 3.0,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.62),
                                borderRadius: BorderRadius.circular(8.0),
                                border: Border.all(
                                  color: Colors.white.withValues(alpha: 0.18),
                                  width: 0.8,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    widget.artist.isFromUserHistory
                                        ? Icons.star_rounded
                                        : Icons.local_fire_department_rounded,
                                    size: 10.5,
                                    color: widget.artist.isFromUserHistory
                                        ? const Color(0xFFFFD700)
                                        : Colors.white,
                                  ),
                                  const SizedBox(width: 4.0),
                                  Text(
                                    widget.artist.badge,
                                    style: textTheme.labelSmall?.copyWith(
                                      fontSize: 9.0,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.5,
                                      color: Colors.white,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    // Dedicated Lower Nameplate — zero overlap with face or initials medallion
                    Container(
                      color: cardSurface,
                      padding: const EdgeInsets.fromLTRB(12.0, 9.0, 12.0, 11.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.artist.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleMedium?.copyWith(
                              color: colors.textPrimary,
                              fontSize: 14.0,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.25,
                            ),
                          ),
                          const SizedBox(height: 2.0),
                          Text(
                            widget.artist.genre,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              color: colors.textSecondary,
                              fontSize: 11.0,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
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

  Widget _buildInitialsPlaceholder(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors =
        theme.extension<AppColors>() ??
        (isDark ? AppColors.dark : AppColors.light);
    final textTheme = theme.textTheme;
    return Container(
      color: colors.surfaceContainer,
      alignment: Alignment.center,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final circleSize = (constraints.biggest.shortestSide * 0.52).clamp(
            44.0,
            82.0,
          );
          return Container(
            width: circleSize,
            height: circleSize,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: colors.cardDarkSurface,
              border: Border.all(color: colors.solidMatteBorder, width: 1.2),
            ),
            alignment: Alignment.center,
            child: Text(
              _initials(widget.artist.name),
              style: textTheme.titleLarge?.copyWith(
                fontSize: (circleSize * 0.36).clamp(16.0, 26.0),
                color: colors.textPrimary.withValues(alpha: 0.90),
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          );
        },
      ),
    );
  }
}
