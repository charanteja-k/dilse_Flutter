import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../data/models/song_model.dart';
import '../../features/audio_player/viewmodels/audio_player_viewmodel.dart';
import '../extensions/context_extensions.dart';
import 'dilse_notification.dart';

/// Shared non-destructive swipe-right wrapper that queues [song] as "Play Next"
/// with haptic confirmation and springs back without removing the row.
class SwipeToPlayNextTile extends StatelessWidget {
  final Key tileKey;
  final SongModel song;
  final Widget child;

  const SwipeToPlayNextTile({
    super.key,
    required this.tileKey,
    required this.song,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    return Dismissible(
      key: tileKey,
      direction: DismissDirection.startToEnd,
      dismissThresholds: const {DismissDirection.startToEnd: 0.25},
      background: Container(
        alignment: Alignment.centerLeft,
        padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
        decoration: BoxDecoration(
          color: colors.successEmerald.withValues(alpha: 0.16),
          borderRadius: context.radius.asBorderRadiusMd,
          border: Border.all(
            color: colors.successEmerald.withValues(alpha: 0.45),
            width: context.sizes.borderThin,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.playlist_play_rounded,
              color: colors.successEmerald,
              size: context.sizes.iconMd,
            ),
            SizedBox(width: context.spacing.xs),
            Text(
              'Play Next',
              style: context.typography.titleMedium.copyWith(
                color: colors.successEmerald,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
      confirmDismiss: (_) async {
        HapticFeedback.mediumImpact();
        final player = context.read<AudioPlayerViewModel?>();
        if (player == null) return false;
        if (player.isLiveRadioMode) {
          DilSeNotification.info(
            context,
            'Queue Unavailable',
            subtitle: 'Switch off Live Radio to queue tracks.',
          );
          return false;
        }
        final ok = await player.playNext(song);
        if (ok && context.mounted) {
          DilSeNotification.info(context, 'Playing next', subtitle: song.title);
        }
        return false;
      },
      child: child,
    );
  }
}
