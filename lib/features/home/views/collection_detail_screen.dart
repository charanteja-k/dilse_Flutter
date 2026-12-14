import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/extensions/context_extensions.dart';
import '../../../core/utils/image_utils.dart';
import '../../../core/utils/track_square_art_upgrader.dart';
import '../../../core/widgets/dilse_notification.dart';
import '../../../core/widgets/swipe_to_play_next_tile.dart';
import '../../../data/models/quick_access_item.dart';
import '../../../data/models/song_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../audio_player/viewmodels/audio_player_viewmodel.dart';
import '../../audio_player/views/mini_player.dart';
import '../../audio_player/views/song_options_bottom_sheet.dart';

/// Dedicated Apple-minimalist monochrome screen for Home 2x2 Quick Access collections
/// and Search Browse curated categories (with optional async [songLoader]).
/// Adheres strictly to AGENTS.md Invariants 1-4.
class CollectionDetailScreen extends StatefulWidget {
  final QuickAccessItem item;
  final IconData fallbackIcon;
  final Future<List<SongModel>> Function()? songLoader;
  final Future<List<SongModel>> Function()? onRefreshMix;
  final Future<List<SongModel>> Function(List<SongModel> currentSongs)?
  onLoadMore;

  const CollectionDetailScreen({
    super.key,
    required this.item,
    required this.fallbackIcon,
    this.songLoader,
    this.onRefreshMix,
    this.onLoadMore,
  });

  @override
  State<CollectionDetailScreen> createState() => _CollectionDetailScreenState();
}

class _CollectionDetailScreenState extends State<CollectionDetailScreen> {
  final ScrollController _scrollController = ScrollController();
  final TrackSquareArtUpgrader _artUpgrader = TrackSquareArtUpgrader();
  late List<SongModel> _songs;
  bool _isLoading = false;
  bool _isRefreshing = false;
  bool _isLoadingMore = false;
  bool _hasRefreshedHero = false;
  bool _noMoreNewTracks = false;
  int _hydrationEpoch = 0;

  @override
  void initState() {
    super.initState();
    _songs = widget.item.songs;
    if (_songs.isEmpty && widget.songLoader != null) {
      _loadRemoteSongs();
    } else if (_songs.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_hydrateMissingTrackArt());
      });
    }
  }

  Future<void> _hydrateMissingTrackArt() async {
    AudioRepository? repo;
    try {
      repo = Provider.of<AudioRepository?>(context, listen: false);
    } catch (_) {}
    if (repo == null || _songs.isEmpty) return;

    final epoch = ++_hydrationEpoch;
    final updated = await _artUpgrader.upgradeTopVisibleTracks(
      _songs,
      audioRepository: repo,
      maxTracks: 18,
      chunkSize: 3,
    );
    if (!mounted || epoch != _hydrationEpoch || updated == null) return;
    setState(() {
      _songs = updated;
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _loadRemoteSongs() async {
    setState(() => _isLoading = true);
    try {
      final fetched = await widget.songLoader!();
      if (mounted) {
        setState(() {
          _songs = fetched;
          _isLoading = false;
          _noMoreNewTracks = false;
        });
        unawaited(_hydrateMissingTrackArt());
      }
    } catch (_) {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleRefreshMix() async {
    if (_isRefreshing || _isLoading) return;
    final loader = widget.onRefreshMix ?? widget.songLoader;
    if (loader == null) return;

    HapticFeedback.lightImpact();
    setState(() {
      _isRefreshing = true;
      _noMoreNewTracks = false;
    });
    try {
      final refreshed = await loader();
      if (!mounted) return;
      setState(() {
        if (refreshed.isNotEmpty) {
          _songs = refreshed;
          _hasRefreshedHero = true;
        }
        _isRefreshing = false;
      });
      unawaited(_hydrateMissingTrackArt());
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
        );
      }
    } catch (_) {
      if (mounted) setState(() => _isRefreshing = false);
    }
  }

  Future<void> _handleLoadMore() async {
    if (_isLoadingMore ||
        _isRefreshing ||
        _isLoading ||
        widget.onLoadMore == null) {
      return;
    }
    HapticFeedback.lightImpact();
    setState(() {
      _isLoadingMore = true;
      _noMoreNewTracks = false;
    });
    try {
      final previousCount = _songs.length;
      final merged = await widget.onLoadMore!(_songs);
      if (!mounted) return;
      setState(() {
        _songs = merged;
        _isLoadingMore = false;
        _noMoreNewTracks = merged.length <= previousCount;
      });
      unawaited(_hydrateMissingTrackArt());
    } catch (_) {
      if (mounted) setState(() => _isLoadingMore = false);
    }
  }

  static bool _isLowResOrEmptyArtwork(String? rawUrl) {
    final clean = (rawUrl ?? '').trim().toLowerCase();
    if (clean.isEmpty) return true;
    return clean.contains('50x50') ||
        clean.contains('150x150') ||
        clean.contains('/default.jpg') ||
        clean.contains('/mqdefault.jpg') ||
        clean.contains('/hqdefault.jpg');
  }

  String _bestTrackArtwork(List<SongModel> songs) {
    String fallback = '';
    for (final s in songs) {
      final upgraded = ImageUtils.toHighResUrl(s.thumbnailUrl);
      if (upgraded.isEmpty) continue;
      if (fallback.isEmpty) fallback = upgraded;
      if (!_isLowResOrEmptyArtwork(s.thumbnailUrl)) {
        return upgraded;
      }
    }
    return fallback;
  }

  String _resolveHeroImage(List<SongModel> songs) {
    final itemRaw = widget.item.imageUrl ?? '';
    final itemUpgraded = ImageUtils.toHighResUrl(itemRaw);
    final resolvedTrackArt = _bestTrackArtwork(songs);

    if (songs.isNotEmpty &&
        resolvedTrackArt.isNotEmpty &&
        (_hasRefreshedHero || _isLowResOrEmptyArtwork(itemRaw))) {
      return resolvedTrackArt;
    }
    if (itemUpgraded.isNotEmpty) return itemUpgraded;
    return resolvedTrackArt;
  }

  @override
  Widget build(BuildContext context) {
    final songs = _songs;
    final activeId = context.select<AudioPlayerViewModel, String?>(
      (vm) => vm.currentSong?.id,
    );
    final heroImage = _resolveHeroImage(songs);
    final trackFallbackHero = _bestTrackArtwork(songs);

    return Scaffold(
      backgroundColor: context.colors.oledBackground,
      bottomNavigationBar: const PersistentMiniPlayerDock(),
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
          widget.item.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: context.typography.titleMedium.copyWith(
            color: context.colors.textPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        centerTitle: true,
        actions: [
          if (widget.onRefreshMix != null)
            IconButton(
              tooltip: 'Refresh Mix',
              onPressed: _isRefreshing ? null : _handleRefreshMix,
              icon: _isRefreshing
                  ? SizedBox(
                      width: context.sizes.iconSm,
                      height: context.sizes.iconSm,
                      child: CircularProgressIndicator(
                        color: context.colors.textPrimary,
                        strokeWidth: 2,
                      ),
                    )
                  : Icon(
                      Icons.refresh_rounded,
                      color: context.colors.textPrimary,
                      size: context.sizes.iconMd,
                    ),
            ),
        ],
      ),
      body: _isLoading
          ? Center(
              child: CircularProgressIndicator(
                color: context.colors.brandRuby,
                strokeWidth: context.spacing.xxs,
              ),
            )
          : songs.isEmpty
          ? Center(
              child: Padding(
                padding: EdgeInsets.all(context.spacing.xl),
                child: Text(
                  'Play a few songs to populate ${widget.item.title}.',
                  textAlign: TextAlign.center,
                  style: context.typography.bodyMedium.copyWith(
                    color: context.colors.textSecondary,
                  ),
                ),
              ),
            )
          : CustomScrollView(
              controller: _scrollController,
              physics: const BouncingScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.spacing.md,
                    ),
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
                          child: AnimatedSwitcher(
                            duration: const Duration(milliseconds: 240),
                            child: heroImage.isNotEmpty
                                ? Image.network(
                                    heroImage,
                                    key: ValueKey<String>(heroImage),
                                    fit: BoxFit.cover,
                                    filterQuality: FilterQuality.high,
                                    errorBuilder: (_, _, _) =>
                                        (trackFallbackHero.isNotEmpty &&
                                            trackFallbackHero != heroImage)
                                        ? Image.network(
                                            trackFallbackHero,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, _, _) =>
                                                _buildFallbackHero(context),
                                          )
                                        : _buildFallbackHero(context),
                                  )
                                : _buildFallbackHero(context),
                          ),
                        ),
                        SizedBox(height: context.spacing.md),
                        Text(
                          widget.item.title,
                          textAlign: TextAlign.center,
                          style: context.typography.headlineMedium.copyWith(
                            color: context.colors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        SizedBox(height: context.spacing.xs),
                        Text(
                          '${widget.item.subtitle} • ${songs.length} ${songs.length == 1 ? 'Track' : 'Tracks'}',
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
                                  style: context.typography.titleMedium
                                      .copyWith(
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
                                  style: context.typography.titleMedium
                                      .copyWith(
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
                        SizedBox(height: context.spacing.sm),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              DilSeNotification.show(
                                context,
                                message:
                                    'Starting ${widget.item.title} Radio...',
                              );
                              context
                                  .read<AudioPlayerViewModel>()
                                  .startRadioFromSeeds(
                                    songs.take(3).toList(),
                                    label: '${widget.item.title} Radio',
                                  );
                            },
                            icon: Icon(
                              Icons.radio_rounded,
                              color: context.colors.textPrimary,
                              size: context.sizes.iconSm,
                            ),
                            label: Text(
                              'Start Radio',
                              style: context.typography.titleMedium.copyWith(
                                color: context.colors.textPrimary,
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            style: OutlinedButton.styleFrom(
                              backgroundColor: context.colors.cardDarkSurface,
                              foregroundColor: context.colors.textPrimary,
                              side: BorderSide(
                                color: context.colors.solidMatteBorder,
                                width: context.sizes.borderThin,
                              ),
                              padding: EdgeInsets.symmetric(
                                vertical: context.spacing.xs + 2,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: context.radius.asBorderRadiusFull,
                              ),
                            ),
                          ),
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
                    bottom:
                        (widget.onLoadMore != null ||
                            widget.onRefreshMix != null)
                        ? context.spacing.md
                        : context.sizes.miniPlayerHeight + context.spacing.xl,
                  ),
                  sliver: SliverList.builder(
                    itemCount: songs.length,
                    itemBuilder: (context, index) {
                      final song = songs[index];
                      final isActive = song.id == activeId;
                      return SwipeToPlayNextTile(
                        tileKey: ValueKey('col_${song.id}_$index'),
                        song: song,
                        child: InkWell(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            context.read<AudioPlayerViewModel>().playFromQueue(
                              songs,
                              initialIndex: index,
                            );
                          },
                          borderRadius: context.radius.asBorderRadiusMd,
                          child: Padding(
                            padding: EdgeInsets.symmetric(
                              horizontal: context.spacing.xs,
                              vertical: context.spacing.sm,
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: context.sizes.avatarSm,
                                  child: isActive
                                      ? Icon(
                                          Icons.volume_up_rounded,
                                          color: context.colors.textPrimary,
                                          size: context.sizes.iconSm,
                                        )
                                      : Text(
                                          '${index + 1}'.padLeft(2, '0'),
                                          textAlign: TextAlign.center,
                                          style: context.typography.captionMuted
                                              .copyWith(
                                                color: context
                                                    .colors
                                                    .textSecondary,
                                                fontWeight: FontWeight.w500,
                                              ),
                                        ),
                                ),
                                SizedBox(width: context.spacing.xs),
                                ClipRRect(
                                  borderRadius: context.radius.asBorderRadiusSm,
                                  child: Container(
                                    width: context.sizes.thumbnailMd,
                                    height: context.sizes.thumbnailMd,
                                    color: context.colors.cardDarkSurface,
                                    child: song.thumbnailUrl.isNotEmpty
                                        ? Image.network(
                                            song.thumbnailUrl,
                                            fit: BoxFit.cover,
                                            errorBuilder: (_, _, _) => Icon(
                                              widget.fallbackIcon,
                                              color:
                                                  context.colors.textSecondary,
                                              size: context.sizes.iconSm,
                                            ),
                                          )
                                        : Icon(
                                            widget.fallbackIcon,
                                            color: context.colors.textSecondary,
                                            size: context.sizes.iconSm,
                                          ),
                                  ),
                                ),
                                SizedBox(width: context.spacing.sm),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        song.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: context.typography.titleMedium
                                            .copyWith(
                                              color: context.colors.textPrimary,
                                              fontWeight: isActive
                                                  ? FontWeight.w800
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
                                              color:
                                                  context.colors.textSecondary,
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
                        ),
                      );
                    },
                  ),
                ),
                if (widget.onLoadMore != null || widget.onRefreshMix != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        context.spacing.md,
                        context.spacing.xs,
                        context.spacing.md,
                        context.sizes.miniPlayerHeight + context.spacing.xl,
                      ),
                      child: Column(
                        children: [
                          if (_noMoreNewTracks)
                            Padding(
                              padding: EdgeInsets.only(
                                bottom: context.spacing.sm,
                              ),
                              child: Text(
                                'All fresh rotations in this batch are loaded. Tap Refresh Mix for a brand new blend.',
                                textAlign: TextAlign.center,
                                style: context.typography.captionMuted.copyWith(
                                  color: context.colors.textSecondary,
                                ),
                              ),
                            ),
                          Row(
                            children: [
                              if (widget.onLoadMore != null)
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: _isLoadingMore || _isRefreshing
                                        ? null
                                        : _handleLoadMore,
                                    icon: _isLoadingMore
                                        ? SizedBox(
                                            width: context.sizes.iconSm,
                                            height: context.sizes.iconSm,
                                            child: CircularProgressIndicator(
                                              color: context.colors.textPrimary,
                                              strokeWidth: 2,
                                            ),
                                          )
                                        : Icon(
                                            Icons.add_circle_outline_rounded,
                                            color: context.colors.textPrimary,
                                            size: context.sizes.iconSm,
                                          ),
                                    label: Text(
                                      _isLoadingMore
                                          ? 'Loading...'
                                          : 'Load Next 35 Tracks',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.typography.titleMedium
                                          .copyWith(
                                            color: context.colors.textPrimary,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                          ),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor:
                                          context.colors.cardDarkSurface,
                                      foregroundColor:
                                          context.colors.textPrimary,
                                      side: BorderSide(
                                        color: context.colors.solidMatteBorder,
                                        width: context.sizes.borderThin,
                                      ),
                                      padding: EdgeInsets.symmetric(
                                        vertical: context.spacing.sm,
                                        horizontal: context.spacing.sm,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius:
                                            context.radius.asBorderRadiusFull,
                                      ),
                                    ),
                                  ),
                                ),
                              if (widget.onLoadMore != null &&
                                  widget.onRefreshMix != null)
                                SizedBox(width: context.spacing.sm),
                              if (widget.onRefreshMix != null)
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: _isRefreshing || _isLoadingMore
                                        ? null
                                        : _handleRefreshMix,
                                    icon: Icon(
                                      Icons.autorenew_rounded,
                                      color: context.colors.textPrimary,
                                      size: context.sizes.iconSm,
                                    ),
                                    label: Text(
                                      _isRefreshing
                                          ? 'Refreshing...'
                                          : 'Refresh Mix',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: context.typography.titleMedium
                                          .copyWith(
                                            color: context.colors.textPrimary,
                                            fontWeight: FontWeight.w600,
                                            fontSize: 13,
                                          ),
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      backgroundColor:
                                          context.colors.cardDarkSurface,
                                      foregroundColor:
                                          context.colors.textPrimary,
                                      side: BorderSide(
                                        color: context.colors.solidMatteBorder,
                                        width: context.sizes.borderThin,
                                      ),
                                      padding: EdgeInsets.symmetric(
                                        vertical: context.spacing.sm,
                                        horizontal: context.spacing.sm,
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
                        ],
                      ),
                    ),
                  ),
              ],
            ),
    );
  }

  Widget _buildFallbackHero(BuildContext context) {
    return Center(
      child: Icon(
        widget.fallbackIcon,
        color: context.colors.textPrimary,
        size: context.sizes.avatarLg,
      ),
    );
  }
}
