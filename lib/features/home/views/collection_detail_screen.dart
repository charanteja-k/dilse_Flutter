import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/extensions/context_extensions.dart';
import '../../../data/models/quick_access_item.dart';
import '../../../data/models/song_model.dart';
import '../../audio_player/viewmodels/audio_player_viewmodel.dart';
import '../../audio_player/views/song_options_bottom_sheet.dart';

/// Dedicated Apple-minimalist monochrome screen for Home 2x2 Quick Access collections
/// (Daily Mix, Nostalgic 50, Top Charts).
/// Adheres strictly to AGENTS.md Invariants 1-4.
class CollectionDetailScreen extends StatelessWidget {
  final QuickAccessItem item;
  final IconData fallbackIcon;

  const CollectionDetailScreen({
    super.key,
    required this.item,
    required this.fallbackIcon,
  });

  @override
  Widget build(BuildContext context) {
    final songs = item.songs;
    final activeId = context.select<AudioPlayerViewModel, String?>(
      (vm) => vm.currentSong?.id,
    );
    final heroImage = (item.imageUrl != null && item.imageUrl!.isNotEmpty)
        ? item.imageUrl!
        : (songs.isNotEmpty ? songs.first.thumbnailUrl : '');

    return Scaffold(
      backgroundColor: context.colors.oledBackground,
      appBar: AppBar(
        backgroundColor: context.colors.oledBackground,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: context.colors.textPrimary,
            size: context.sizes.iconMd,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.typography.titleMedium.copyWith(
            color: context.colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        centerTitle: true,
      ),
      body: songs.isEmpty
          ? Center(
              child: Padding(
                padding: EdgeInsets.all(context.spacing.xl),
                child: Text(
                  'Play a few songs to populate ${item.title}.',
                  textAlign: TextAlign.center,
                  style: context.typography.bodyMedium.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            )
          : CustomScrollView(
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
                    child: Column(
                      children: [
                        SizedBox(height: context.spacing.md),
                        Container(
                          width: context.sizes.heroCardHeight,
                          height: context.sizes.heroCardHeight,
                          decoration: BoxDecoration(
                            borderRadius: context.radius.asBorderRadiusArtwork,
                            color: context.colors.cardDarkSurface,
                            border: Border.all(
                              color: context.colors.solidMatteBorder,
                              width: context.sizes.borderThin,
                            ),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: heroImage.isNotEmpty
                              ? Image.network(
                                  heroImage,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      _buildFallbackHero(context),
                                )
                              : _buildFallbackHero(context),
                        ),
                        SizedBox(height: context.spacing.md),
                        Text(
                          item.title,
                          textAlign: TextAlign.center,
                          style: context.typography.headlineMedium.copyWith(
                            color: context.colors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: context.spacing.xs),
                        Text(
                          '${item.subtitle} • ${songs.length} ${songs.length == 1 ? 'Track' : 'Tracks'}',
                          textAlign: TextAlign.center,
                          style: context.typography.captionMuted.copyWith(
                            color: context.colors.textSecondary,
                          ),
                        ),
                        SizedBox(height: context.spacing.lg),
                        Row(
                          children: [
                            Expanded(
                              child: ElevatedButton.icon(
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  context
                                      .read<AudioPlayerViewModel>()
                                      .playFromQueue(songs, initialIndex: 0);
                                },
                                icon: Icon(
                                  Icons.play_arrow_rounded,
                                  color: context.colors.oledBackground,
                                  size: context.sizes.iconMd,
                                ),
                                label: Text(
                                  'Play All',
                                  style: context.typography.titleMedium.copyWith(
                                    color: context.colors.oledBackground,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: context.colors.textPrimary,
                                  foregroundColor:
                                      context.colors.oledBackground,
                                  elevation: 0,
                                  padding: EdgeInsets.symmetric(
                                    vertical: context.spacing.sm,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius:
                                        context.radius.asBorderRadiusFull,
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(width: context.spacing.sm),
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  final shuffled = List<SongModel>.from(songs)
                                    ..shuffle();
                                  context
                                      .read<AudioPlayerViewModel>()
                                      .playFromQueue(shuffled, initialIndex: 0);
                                },
                                icon: Icon(
                                  Icons.shuffle_rounded,
                                  color: context.colors.textPrimary,
                                  size: context.sizes.iconSm,
                                ),
                                label: Text(
                                  'Shuffle',
                                  style: context.typography.titleMedium.copyWith(
                                    color: context.colors.textPrimary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: context.colors.textPrimary,
                                  side: BorderSide(
                                    color: context.colors.solidMatteBorder,
                                    width: context.sizes.borderThin,
                                  ),
                                  padding: EdgeInsets.symmetric(
                                    vertical: context.spacing.sm,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius:
                                        context.radius.asBorderRadiusFull,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        SizedBox(height: context.spacing.lg),
                      ],
                    ),
                  ),
                ),
                SliverPadding(
                  padding: EdgeInsets.only(
                    left: context.spacing.md,
                    right: context.spacing.md,
                    bottom: context.sizes.miniPlayerHeight + context.spacing.xl,
                  ),
                  sliver: SliverList.separated(
                    itemCount: songs.length,
                    separatorBuilder: (_, _) =>
                        SizedBox(height: context.spacing.xs),
                    itemBuilder: (context, index) {
                      final song = songs[index];
                      final isActive = song.id == activeId;
                      return InkWell(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          context
                              .read<AudioPlayerViewModel>()
                              .playFromQueue(songs, initialIndex: index);
                        },
                        borderRadius: context.radius.asBorderRadiusMd,
                        child: Container(
                          padding: EdgeInsets.symmetric(
                            horizontal: context.spacing.sm,
                            vertical: context.spacing.xs,
                          ),
                          decoration: BoxDecoration(
                            color: isActive
                                ? context.colors.floatingDockSurface
                                : context.colors.cardDarkSurface,
                            borderRadius: context.radius.asBorderRadiusMd,
                            border: Border.all(
                              color: isActive
                                  ? context.colors.textPrimary
                                  : context.colors.solidMatteBorder,
                              width: context.sizes.borderThin,
                            ),
                          ),
                          child: Row(
                            children: [
                              SizedBox(
                                width: context.sizes.avatarSm,
                                child: Text(
                                  '${index + 1}'.padLeft(2, '0'),
                                  textAlign: TextAlign.center,
                                  style: context.typography.captionMuted.copyWith(
                                    color: isActive
                                        ? context.colors.textPrimary
                                        : context.colors.textSecondary,
                                    fontWeight: isActive
                                        ? FontWeight.w700
                                        : FontWeight.w500,
                                  ),
                                ),
                              ),
                              SizedBox(width: context.spacing.xs),
                              ClipRRect(
                                borderRadius: context.radius.asBorderRadiusSm,
                                child: Container(
                                  width: context.sizes.thumbnailMd,
                                  height: context.sizes.thumbnailMd,
                                  color: context.colors.oledBackground,
                                  child: song.thumbnailUrl.isNotEmpty
                                      ? Image.network(
                                          song.thumbnailUrl,
                                          fit: BoxFit.cover,
                                          errorBuilder: (_, _, _) => Icon(
                                            fallbackIcon,
                                            color: context.colors.textSecondary,
                                            size: context.sizes.iconSm,
                                          ),
                                        )
                                      : Icon(
                                          fallbackIcon,
                                          color: context.colors.textSecondary,
                                          size: context.sizes.iconSm,
                                        ),
                                ),
                              ),
                              SizedBox(width: context.spacing.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      song.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.typography.titleMedium
                                          .copyWith(
                                        color: context.colors.textPrimary,
                                        fontWeight: isActive
                                            ? FontWeight.w700
                                            : FontWeight.w600,
                                      ),
                                    ),
                                    SizedBox(height: context.spacing.xxs),
                                    Text(
                                      song.artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.typography.captionMuted
                                          .copyWith(
                                        color: context.colors.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  Icons.more_vert_rounded,
                                  color: context.colors.textSecondary,
                                  size: context.sizes.iconSm,
                                ),
                                onPressed: () {
                                  HapticFeedback.lightImpact();
                                  SongOptionsBottomSheet.show(context, song);
                                },
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildFallbackHero(BuildContext context) {
    return Center(
      child: Icon(
        fallbackIcon,
        color: context.colors.textPrimary,
        size: context.sizes.avatarLg,
      ),
    );
  }
}
