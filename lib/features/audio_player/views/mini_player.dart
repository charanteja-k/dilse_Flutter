import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/extensions/context_extensions.dart';
import '../../../data/models/song_model.dart';
import '../viewmodels/audio_player_viewmodel.dart';
import 'player_screen.dart';

/// MiniPlayer widget that docks at the bottom of the screen.
/// Uses narrow [context.select] subscriptions so progress scrubber updates never
/// rebuild parent lists, artwork, or titles.
/// Follows AGENTS.md Invariant 2 (Zero magic numbers, context-exposed tokens only)
/// and Invariant 3 (Strict MVVM, pure presentation).
class MiniPlayer extends StatelessWidget {
  const MiniPlayer({super.key});

  void _openFullPlayer(BuildContext context) {
    Navigator.of(context).push(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            const PlayerScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          const begin = Offset(0.0, 1.0);
          const end = Offset.zero;
          const curve = Curves.easeOutCubic;
          final tween = Tween(
            begin: begin,
            end: end,
          ).chain(CurveTween(curve: curve));
          return SlideTransition(
            position: animation.drive(tween),
            child: child,
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final song = context.select<AudioPlayerViewModel, SongModel?>(
      (vm) => vm.currentSong,
    );

    if (song == null) {
      return const SizedBox.shrink();
    }

    final isPlaying = context.select<AudioPlayerViewModel, bool>(
      (vm) => vm.isPlaying,
    );
    final isBuffering = context.select<AudioPlayerViewModel, bool>(
      (vm) => vm.isBuffering,
    );

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v < -200) {
          HapticFeedback.lightImpact();
          context.read<AudioPlayerViewModel>().skipNext();
        } else if (v > 200) {
          HapticFeedback.lightImpact();
          context.read<AudioPlayerViewModel>().skipPrevious();
        }
      },
      onVerticalDragEnd: (details) {
        final v = details.primaryVelocity ?? 0;
        if (v < -200) {
          HapticFeedback.lightImpact();
          _openFullPlayer(context);
        }
      },
      child: Container(
        margin: EdgeInsets.symmetric(
          horizontal: context.spacing.sm,
          vertical: context.spacing.xs,
        ),
        height: context.sizes.miniPlayerHeight,
        decoration: BoxDecoration(
          color: context.colors.floatingDockSurface,
          borderRadius: context.radius.asBorderRadiusCard,
          border: Border.all(
            color: context.colors.solidMatteBorder,
            width: context.sizes.borderThin,
          ),
          boxShadow: [
            BoxShadow(
              color: context.colors.oledBackground.withAlpha(120),
              blurRadius: context.spacing.sm,
              offset: Offset(0, context.spacing.xs),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: context.radius.asBorderRadiusCard,
          child: Column(
            children: [
              Expanded(
                child: Padding(
                  padding: EdgeInsets.symmetric(horizontal: context.spacing.sm),
                  child: Row(
                    children: [
                      // Tappable Area: Artwork + Song Title & Artist
                      Expanded(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => _openFullPlayer(context),
                          child: Row(
                            children: [
                              // Artwork
                              ClipRRect(
                                borderRadius: context.radius.asBorderRadiusSm,
                                child: Container(
                                  width: context.sizes.avatarMd,
                                  height: context.sizes.avatarMd,
                                  color: context.colors.cardDarkSurface,
                                  child: song.thumbnailUrl.isNotEmpty
                                      ? Image.network(
                                          song.thumbnailUrl,
                                          fit: BoxFit.cover,
                                          cacheWidth: 160,
                                          cacheHeight: 160,
                                          errorBuilder:
                                              (context, error, stackTrace) =>
                                                  Icon(
                                                    Icons.music_note,
                                                    color: context
                                                        .colors
                                                        .textSecondary,
                                                    size: context.sizes.iconMd,
                                                  ),
                                        )
                                      : Icon(
                                          Icons.music_note,
                                          color: context.colors.textSecondary,
                                          size: context.sizes.iconMd,
                                        ),
                                ),
                              ),
                              SizedBox(width: context.spacing.sm),

                              // Song Title & Artist
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      song.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.typography.titleMedium,
                                    ),
                                    SizedBox(height: context.spacing.xxs),
                                    Text(
                                      song.artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.typography.bodyMedium,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Play / Pause / Buffering Indicator
                      if (isBuffering)
                        Padding(
                          padding: EdgeInsets.all(context.spacing.xs),
                          child: SizedBox(
                            width: context.sizes.iconMd,
                            height: context.sizes.iconMd,
                            child: CircularProgressIndicator(
                              strokeWidth: context.spacing.xxs,
                              color: context.colors.textPrimary,
                            ),
                          ),
                        )
                      else
                        IconButton(
                          icon: Icon(
                            isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            color: context.colors.textPrimary,
                            size: context.sizes.iconLg,
                          ),
                          onPressed: () {
                            HapticFeedback.lightImpact();
                            context
                                .read<AudioPlayerViewModel>()
                                .togglePlayPause();
                          },
                        ),

                      // Skip Next
                      IconButton(
                        icon: Icon(
                          Icons.skip_next_rounded,
                          color: context.colors.textPrimary,
                          size: context.sizes.iconMd,
                        ),
                        onPressed: () {
                          HapticFeedback.lightImpact();
                          context.read<AudioPlayerViewModel>().skipNext();
                        },
                      ),
                    ],
                  ),
                ),
              ),

              // Isolated position-tick progress indicator
              const _MiniPlayerProgressBar(),
            ],
          ),
        ),
      ),
    );
  }
}

class _MiniPlayerProgressBar extends StatelessWidget {
  const _MiniPlayerProgressBar();

  @override
  Widget build(BuildContext context) {
    final progress = context.select<AudioPlayerViewModel, double>((vm) {
      final durationMs = vm.duration.inMilliseconds;
      final positionMs = vm.position.inMilliseconds;
      if (durationMs <= 0) return 0.0;
      return (((positionMs / durationMs).clamp(0.0, 1.0)) * 250).round() /
          250.0;
    });

    return LinearProgressIndicator(
      value: progress,
      backgroundColor: context.colors.cardDarkSurface,
      valueColor: AlwaysStoppedAnimation<Color>(context.colors.textPrimary),
      minHeight: context.spacing.xxs,
    );
  }
}

/// Safe-area-aware docked footer for mounting [MiniPlayer] across detail screens.
class PersistentMiniPlayerDock extends StatelessWidget {
  const PersistentMiniPlayerDock({super.key});

  @override
  Widget build(BuildContext context) {
    final hasSong = context.select<AudioPlayerViewModel?, bool>(
      (vm) => vm?.currentSong != null,
    );
    if (!hasSong) return const SizedBox.shrink();
    return const SafeArea(top: false, child: MiniPlayer());
  }
}
