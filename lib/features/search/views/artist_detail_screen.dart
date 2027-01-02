import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/extensions/context_extensions.dart';
import '../../../core/widgets/dilse_notification.dart';
import '../../../core/widgets/swipe_to_play_next_tile.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/artist_model.dart';
import '../../../data/models/song_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../artists/data/services/artist_image_resolver.dart';
import '../../audio_player/viewmodels/audio_player_viewmodel.dart';
import '../../audio_player/views/mini_player.dart';
import '../../audio_player/views/song_options_bottom_sheet.dart';
import '../viewmodels/artist_detail_viewmodel.dart';
import 'album_detail_screen.dart';

/// Deep Obsidian & Carbon Monochrome palette tokens enforced on Artist Profile
/// regardless of light/dark toggle so stark #FFFFFF leaks cannot occur.
const Color _kVoidCanvas = Color(0xFF050505);
const Color _kElevatedSurface = Color(0xFF121212);
const Color _kCardSurface = Color(0xFF161618);
const Color _kInactivePill = Color(0xFF141414);
const Color _kGlassBarBg = Color(0xFF141416);
const Color _kHairlineBorder = Color(0xFF262626);
const Color _kTextPrimary = Color(0xFFFFFFFF);
const Color _kTextSecondary = Color(0xFFA3A3A3);

/// Dedicated Artist Profile screen powered by the 3-tier artist catalog cascade,
/// paginated 30+ song slides, and DilSe's Deep Obsidian + subtle glass theme.
/// Strictly adheres to AGENTS.md Invariants 1-4.
class ArtistDetailScreen extends StatelessWidget {
  final ArtistModel artist;

  const ArtistDetailScreen({super.key, required this.artist});

  @override
  Widget build(BuildContext context) {
    ArtistImageResolver? resolver;
    try {
      resolver = context.read<ArtistImageResolver?>();
    } catch (_) {}

    return ChangeNotifierProvider(
      create: (ctx) => ArtistDetailViewModel(
        audioRepository: ctx.read<AudioRepository>(),
        artist: artist,
        artistImageResolver: resolver,
      ),
      child: const _ArtistDetailView(),
    );
  }
}

class _ArtistDetailView extends StatefulWidget {
  const _ArtistDetailView();

  @override
  State<_ArtistDetailView> createState() => _ArtistDetailViewState();
}

class _ArtistDetailViewState extends State<_ArtistDetailView> {
  final ScrollController _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _onSelectSlide(ArtistDetailViewModel vm, int index) {
    if (index == vm.currentSlideIndex) return;
    HapticFeedback.selectionClick();
    vm.setSlide(index);
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final vm = context.watch<ArtistDetailViewModel>();
    final artist = vm.artist;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      backgroundColor: _kVoidCanvas,
      bottomNavigationBar: const PersistentMiniPlayerDock(),
      appBar: AppBar(
        backgroundColor: _kVoidCanvas,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        leading: IconButton(
          icon: Icon(
            Icons.arrow_back_ios_new_rounded,
            color: _kTextPrimary,
            size: context.sizes.iconMd,
          ),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          artist.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: textTheme.titleMedium?.copyWith(
            color: _kTextPrimary,
            fontWeight: FontWeight.w700,
          ),
        ),
        centerTitle: true,
      ),
      body: vm.isLoading
          ? const Center(
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: _kTextPrimary,
              ),
            )
          : vm.errorMessage != null
          ? _buildErrorView(context, vm)
          : _buildContent(context, vm),
    );
  }

  Widget _buildErrorView(BuildContext context, ArtistDetailViewModel vm) {
    final textTheme = Theme.of(context).textTheme;
    return Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: context.spacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline_rounded,
              color: _kTextSecondary,
              size: context.sizes.avatarMd,
            ),
            SizedBox(height: context.spacing.md),
            Text(
              vm.errorMessage!,
              textAlign: TextAlign.center,
              style: textTheme.bodyMedium?.copyWith(color: _kTextSecondary),
            ),
            SizedBox(height: context.spacing.md),
            OutlinedButton(
              onPressed: () => vm.fetchArtistDetails(),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: _kHairlineBorder),
                foregroundColor: _kTextPrimary,
                backgroundColor: _kElevatedSurface,
                shape: RoundedRectangleBorder(
                  borderRadius: context.radius.asBorderRadiusCard,
                ),
                padding: EdgeInsets.symmetric(
                  horizontal: context.spacing.lg,
                  vertical: context.spacing.sm,
                ),
              ),
              child: Text(
                'Retry',
                style: textTheme.titleMedium?.copyWith(
                  color: _kTextPrimary,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContent(BuildContext context, ArtistDetailViewModel vm) {
    final artist = vm.artist;
    final topSongs = vm.topSongs;
    final topAlbums = vm.topAlbums;
    final slideTracks = vm.currentSlideTracks;
    final slideOffset = vm.currentSlideIndex * ArtistDetailViewModel.pageSize;
    final textTheme = Theme.of(context).textTheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final heroPx = (context.sizes.avatarLg * 2.2 * dpr).round().clamp(240, 640);

    return CustomScrollView(
      controller: _scrollController,
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                SizedBox(height: context.spacing.md),
                // Circular Avatar Hero
                Container(
                  width: context.sizes.avatarLg * 2.2,
                  height: context.sizes.avatarLg * 2.2,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: _kHairlineBorder, width: 1.5),
                    color: _kCardSurface,
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: artist.thumbnailUrl.isNotEmpty
                      ? Image.network(
                          artist.thumbnailUrl,
                          fit: BoxFit.cover,
                          filterQuality: FilterQuality.high,
                          cacheWidth: heroPx,
                          cacheHeight: heroPx,
                          errorBuilder: (_, _, _) =>
                              _buildPlaceholderAvatar(context),
                        )
                      : _buildPlaceholderAvatar(context),
                ),
                SizedBox(height: context.spacing.md),
                // Artist Name
                Text(
                  artist.name,
                  textAlign: TextAlign.center,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: textTheme.headlineMedium?.copyWith(
                    color: _kTextPrimary,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                SizedBox(height: context.spacing.xs),
                // Follower count / verified role
                Text(
                  vm.followerCount > 0
                      ? '${_formatFollowers(vm.followerCount)} Listeners'
                      : (artist.role.isNotEmpty ? artist.role : 'Artist'),
                  textAlign: TextAlign.center,
                  style: textTheme.bodySmall?.copyWith(color: _kTextSecondary),
                ),
                SizedBox(height: context.spacing.lg),
                // Action Buttons: Play Top Hits & Shuffle (full catalog)
                if (topSongs.isNotEmpty) ...[
                  Row(
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () =>
                              _playTopSongs(context, topSongs, shuffle: false),
                          icon: Icon(
                            Icons.play_arrow_rounded,
                            color: _kVoidCanvas,
                            size: context.sizes.iconMd,
                          ),
                          label: Text(
                            'Play All',
                            style: textTheme.titleMedium?.copyWith(
                              color: _kVoidCanvas,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: _kTextPrimary,
                            foregroundColor: _kVoidCanvas,
                            elevation: 0,
                            padding: EdgeInsets.symmetric(
                              vertical: context.spacing.sm,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: context.radius.asBorderRadiusFull,
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: context.spacing.sm),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () =>
                              _playTopSongs(context, topSongs, shuffle: true),
                          icon: Icon(
                            Icons.shuffle_rounded,
                            color: _kTextPrimary,
                            size: context.sizes.iconMd,
                          ),
                          label: Text(
                            'Shuffle',
                            style: textTheme.titleMedium?.copyWith(
                              color: _kTextPrimary,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: _kElevatedSurface,
                            side: const BorderSide(
                              color: _kHairlineBorder,
                              width: 1.0,
                            ),
                            elevation: 0,
                            padding: EdgeInsets.symmetric(
                              vertical: context.spacing.sm,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: context.radius.asBorderRadiusFull,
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
                          message: 'Starting ${artist.name} Radio...',
                        );
                        context
                            .read<AudioPlayerViewModel>()
                            .startRadioFromSeeds(
                              topSongs.take(3).toList(),
                              label: '${artist.name} Radio',
                            );
                      },
                      icon: Icon(
                        Icons.radio_rounded,
                        color: _kTextPrimary,
                        size: context.sizes.iconSm,
                      ),
                      label: Text(
                        'Start Radio',
                        style: textTheme.labelLarge?.copyWith(
                          color: _kTextPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        backgroundColor: _kCardSurface,
                        side: const BorderSide(
                          color: _kHairlineBorder,
                          width: 1.0,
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
                  SizedBox(height: context.spacing.md),
                ],
              ],
            ),
          ),
        ),
        // Sticky Translucent Carbon Glass Filter Header Bar
        SliverPersistentHeader(
          pinned: true,
          delegate: _StickyGlassFilterHeaderDelegate(
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
                child: Container(
                  decoration: BoxDecoration(
                    color: _kGlassBarBg.withValues(alpha: 0.82),
                    border: Border(
                      top: BorderSide(
                        color: Colors.white.withValues(alpha: 0.08),
                        width: 1.0,
                      ),
                      bottom: BorderSide(
                        color: Colors.white.withValues(alpha: 0.08),
                        width: 1.0,
                      ),
                    ),
                  ),
                  alignment: Alignment.centerLeft,
                  padding: EdgeInsets.symmetric(
                    horizontal: context.spacing.md,
                    vertical: context.spacing.xs,
                  ),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _buildFilterChip(
                          context,
                          label: 'All',
                          isSelected: vm.currentFilter == ArtistFilter.all,
                          onTap: () => vm.setFilter(ArtistFilter.all),
                        ),
                        SizedBox(width: context.spacing.xxs + 2),
                        _buildFilterChip(
                          context,
                          label: 'Top Tracks (${topSongs.length})',
                          isSelected:
                              vm.currentFilter == ArtistFilter.topTracks,
                          onTap: () => vm.setFilter(ArtistFilter.topTracks),
                        ),
                        SizedBox(width: context.spacing.xxs + 2),
                        _buildFilterChip(
                          context,
                          label: 'Albums & Singles (${topAlbums.length})',
                          isSelected: vm.currentFilter == ArtistFilter.albums,
                          onTap: () => vm.setFilter(ArtistFilter.albums),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        // Filter-specific views
        if (vm.currentFilter == ArtistFilter.all) ...[
          if (slideTracks.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  context.spacing.md,
                  context.spacing.md,
                  context.spacing.md,
                  context.spacing.xs,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Popular Tracks',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleLarge?.copyWith(
                          fontSize: 18,
                          color: _kTextPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    if (vm.totalSlides > 1) ...[
                      SizedBox(width: context.spacing.xs),
                      Text(
                        'Slide ${vm.currentSlideIndex + 1} of ${vm.totalSlides}',
                        style: textTheme.labelMedium?.copyWith(
                          color: _kTextSecondary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (vm.totalSlides > 1)
              SliverToBoxAdapter(child: _buildSlideSwitcherBar(context, vm)),
            SliverToBoxAdapter(
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 240),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                child: Padding(
                  key: ValueKey('all_slide_${vm.currentSlideIndex}'),
                  padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
                  child: Column(
                    children: List.generate(
                      slideTracks.length,
                      (index) => _buildSongTile(
                        context,
                        slideTracks[index],
                        slideOffset + index + 1,
                        topSongs,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (vm.totalSlides > 1)
              SliverToBoxAdapter(child: _buildSlideFooterNav(context, vm)),
          ],
          if (topAlbums.isNotEmpty) ...[
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(
                  left: context.spacing.md,
                  right: context.spacing.md,
                  top: context.spacing.lg,
                  bottom: context.spacing.xs,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Discography & Albums',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.titleLarge?.copyWith(
                          fontSize: 18,
                          color: _kTextPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => vm.setFilter(ArtistFilter.albums),
                      child: Text(
                        'See all',
                        style: textTheme.labelMedium?.copyWith(
                          color: _kTextPrimary,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  crossAxisSpacing: context.spacing.sm,
                  mainAxisSpacing: context.spacing.sm,
                  childAspectRatio: 0.76,
                ),
                delegate: SliverChildBuilderDelegate((context, index) {
                  final album = topAlbums[index];
                  return _buildAlbumGridCard(context, album);
                }, childCount: topAlbums.length > 6 ? 6 : topAlbums.length),
              ),
            ),
          ],
        ] else if (vm.currentFilter == ArtistFilter.topTracks) ...[
          if (vm.totalSlides > 1)
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.only(top: context.spacing.sm),
                child: _buildSlideSwitcherBar(context, vm),
              ),
            ),
          SliverToBoxAdapter(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: Padding(
                key: ValueKey('tracks_slide_${vm.currentSlideIndex}'),
                padding: EdgeInsets.fromLTRB(
                  context.spacing.md,
                  context.spacing.xs,
                  context.spacing.md,
                  0,
                ),
                child: Column(
                  children: List.generate(
                    slideTracks.length,
                    (index) => _buildSongTile(
                      context,
                      slideTracks[index],
                      slideOffset + index + 1,
                      topSongs,
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (vm.totalSlides > 1)
            SliverToBoxAdapter(child: _buildSlideFooterNav(context, vm)),
        ] else if (vm.currentFilter == ArtistFilter.albums) ...[
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              context.spacing.md,
              context.spacing.md,
              context.spacing.md,
              0,
            ),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 2,
                crossAxisSpacing: context.spacing.sm,
                mainAxisSpacing: context.spacing.sm,
                childAspectRatio: 0.76,
              ),
              delegate: SliverChildBuilderDelegate((context, index) {
                final album = topAlbums[index];
                return _buildAlbumGridCard(context, album);
              }, childCount: topAlbums.length),
            ),
          ),
        ],
        SliverToBoxAdapter(
          child: SizedBox(
            height:
                context.sizes.miniPlayerHeight +
                context.sizes.navDockHeight +
                context.spacing.xl,
          ),
        ),
      ],
    );
  }

  Widget _buildSlideFooterNav(BuildContext context, ArtistDetailViewModel vm) {
    final textTheme = Theme.of(context).textTheme;
    final hasPrev = vm.currentSlideIndex > 0;
    final hasNext = vm.currentSlideIndex < vm.totalSlides - 1;
    final nextRange = hasNext ? vm.slideRange(vm.currentSlideIndex + 1) : null;
    final prevRange = hasPrev ? vm.slideRange(vm.currentSlideIndex - 1) : null;

    return Padding(
      padding: EdgeInsets.fromLTRB(
        context.spacing.md,
        context.spacing.sm,
        context.spacing.md,
        context.spacing.xs,
      ),
      child: Row(
        children: [
          if (hasPrev && prevRange != null)
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _onSelectSlide(vm, vm.currentSlideIndex - 1),
                icon: const Icon(Icons.arrow_back_rounded, size: 16),
                label: Text(
                  'Page ${vm.currentSlideIndex} (${prevRange.start}–${prevRange.end})',
                  style: textTheme.labelMedium?.copyWith(
                    color: _kTextPrimary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: _kInactivePill,
                  foregroundColor: _kTextPrimary,
                  side: const BorderSide(color: _kHairlineBorder),
                  shape: RoundedRectangleBorder(
                    borderRadius: context.radius.asBorderRadiusFull,
                  ),
                ),
              ),
            ),
          if (hasPrev && hasNext) SizedBox(width: context.spacing.xs),
          if (hasNext && nextRange != null)
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => _onSelectSlide(vm, vm.currentSlideIndex + 1),
                icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                label: Text(
                  'Next Slide (${nextRange.start}–${nextRange.end})',
                  style: textTheme.labelMedium?.copyWith(
                    color: _kVoidCanvas,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: _kTextPrimary,
                  foregroundColor: _kVoidCanvas,
                  side: const BorderSide(color: _kTextPrimary),
                  shape: RoundedRectangleBorder(
                    borderRadius: context.radius.asBorderRadiusFull,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildSlideSwitcherBar(
    BuildContext context,
    ArtistDetailViewModel vm,
  ) {
    final textTheme = Theme.of(context).textTheme;
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        padding: EdgeInsets.symmetric(
          horizontal: context.spacing.md,
          vertical: context.spacing.xxs,
        ),
        itemCount: vm.totalSlides,
        separatorBuilder: (_, _) => SizedBox(width: context.spacing.xs),
        itemBuilder: (context, idx) {
          final range = vm.slideRange(idx);
          final isActive = idx == vm.currentSlideIndex;
          return GestureDetector(
            onTap: () => _onSelectSlide(vm, idx),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: EdgeInsets.symmetric(
                horizontal: context.spacing.md,
                vertical: context.spacing.xs,
              ),
              decoration: BoxDecoration(
                color: isActive ? _kTextPrimary : _kInactivePill,
                borderRadius: context.radius.asBorderRadiusFull,
                border: Border.all(
                  color: isActive ? _kTextPrimary : _kHairlineBorder,
                  width: 1.0,
                ),
              ),
              alignment: Alignment.center,
              child: Text(
                'Page ${idx + 1} (${range.start}–${range.end})',
                style: textTheme.labelMedium?.copyWith(
                  color: isActive ? _kVoidCanvas : _kTextSecondary,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPlaceholderAvatar(BuildContext context) {
    return Center(
      child: Icon(
        Icons.person_rounded,
        size: context.sizes.avatarLg,
        color: _kTextSecondary,
      ),
    );
  }

  Widget _buildFilterChip(
    BuildContext context, {
    required String label,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    final textTheme = Theme.of(context).textTheme;
    return InkWell(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      borderRadius: context.radius.asBorderRadiusFull,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: EdgeInsets.symmetric(
          horizontal: context.spacing.sm + 4,
          vertical: context.spacing.xs,
        ),
        decoration: BoxDecoration(
          color: isSelected ? _kTextPrimary : _kInactivePill,
          borderRadius: context.radius.asBorderRadiusFull,
          border: Border.all(
            color: isSelected ? _kTextPrimary : _kHairlineBorder,
            width: 1.0,
          ),
        ),
        child: Text(
          label,
          style: textTheme.labelMedium?.copyWith(
            color: isSelected ? _kVoidCanvas : _kTextSecondary,
            fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _buildSongTile(
    BuildContext context,
    SongModel song,
    int rank,
    List<SongModel> allTracks,
  ) {
    final textTheme = Theme.of(context).textTheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final thumbPx = (context.sizes.thumbnailMd * dpr).round().clamp(96, 256);

    return Builder(
      builder: (context) {
        final isCurrent = context.select<AudioPlayerViewModel, bool>(
          (vm) => vm.currentSong?.id == song.id,
        );

        return SwipeToPlayNextTile(
          tileKey: ValueKey('artist_${song.id}_$rank'),
          song: song,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () {
                HapticFeedback.lightImpact();
                context.read<AudioPlayerViewModel>().playFromQueue(
                  allTracks,
                  initialIndex: rank - 1,
                );
              },
              borderRadius: context.radius.asBorderRadiusMd,
              child: Container(
                padding: EdgeInsets.symmetric(
                  vertical: context.spacing.xs,
                  horizontal: context.spacing.xs,
                ),
                decoration: isCurrent
                    ? BoxDecoration(
                        color: _kCardSurface,
                        borderRadius: context.radius.asBorderRadiusMd,
                        border: Border.all(color: _kHairlineBorder, width: 1.0),
                      )
                    : null,
                child: Row(
                  children: [
                    // 1-based tabular track number or active wave icon
                    SizedBox(
                      width: 30,
                      child: isCurrent
                          ? Icon(
                              Icons.volume_up_rounded,
                              color: _kTextPrimary,
                              size: context.sizes.iconSm,
                            )
                          : Text(
                              '$rank',
                              textAlign: TextAlign.center,
                              style: textTheme.bodyMedium?.copyWith(
                                color: _kTextSecondary,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                    ),
                    SizedBox(width: context.spacing.xs),
                    // 500x500 Song Thumbnail with high filterQuality
                    ClipRRect(
                      borderRadius: context.radius.asBorderRadiusSm,
                      child: Container(
                        width: context.sizes.thumbnailMd,
                        height: context.sizes.thumbnailMd,
                        decoration: BoxDecoration(
                          color: _kCardSurface,
                          border: Border.all(
                            color: _kHairlineBorder,
                            width: 0.8,
                          ),
                        ),
                        child: song.thumbnailUrl.isNotEmpty
                            ? Image.network(
                                song.thumbnailUrl,
                                fit: BoxFit.cover,
                                filterQuality: FilterQuality.high,
                                cacheWidth: thumbPx,
                                cacheHeight: thumbPx,
                                errorBuilder: (_, _, _) => Icon(
                                  Icons.music_note_rounded,
                                  color: _kTextSecondary,
                                  size: context.sizes.iconSm,
                                ),
                              )
                            : Icon(
                                Icons.music_note_rounded,
                                color: _kTextSecondary,
                                size: context.sizes.iconSm,
                              ),
                      ),
                    ),
                    SizedBox(width: context.spacing.sm),
                    // Title & Album/Artist subtitle
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            song.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.titleMedium?.copyWith(
                              color: _kTextPrimary,
                              fontWeight: isCurrent
                                  ? FontWeight.w800
                                  : FontWeight.w600,
                            ),
                          ),
                          SizedBox(height: context.spacing.xxs),
                          Text(
                            song.album.isNotEmpty && song.album != 'DilSe'
                                ? '${song.album} • ${song.artist}'
                                : song.artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.bodySmall?.copyWith(
                              color: _kTextSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (song.duration > Duration.zero) ...[
                      Text(
                        _formatDuration(song.duration),
                        style: textTheme.bodySmall?.copyWith(
                          color: _kTextSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      SizedBox(width: context.spacing.xxs),
                    ],
                    // Unified 3-dot More menu
                    IconButton(
                      icon: Icon(
                        Icons.more_vert_rounded,
                        color: _kTextSecondary,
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
          ),
        );
      },
    );
  }

  Widget _buildAlbumGridCard(BuildContext context, AlbumModel album) {
    final textTheme = Theme.of(context).textTheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final artPx = (180 * dpr).round().clamp(200, 480);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () {
          HapticFeedback.lightImpact();
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => AlbumDetailScreen(album: album)),
          );
        },
        borderRadius: context.radius.asBorderRadiusCard,
        child: Container(
          padding: EdgeInsets.all(context.spacing.xs),
          decoration: BoxDecoration(
            color: _kCardSurface,
            borderRadius: context.radius.asBorderRadiusCard,
            border: Border.all(color: _kHairlineBorder, width: 1.0),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: context.radius.asBorderRadiusMd,
                  child: Container(
                    width: double.infinity,
                    color: _kElevatedSurface,
                    child: album.thumbnailUrl.isNotEmpty
                        ? Image.network(
                            album.thumbnailUrl,
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.high,
                            cacheWidth: artPx,
                            cacheHeight: artPx,
                            errorBuilder: (_, _, _) => Center(
                              child: Icon(
                                Icons.album_rounded,
                                color: _kTextSecondary,
                                size: context.sizes.iconLg,
                              ),
                            ),
                          )
                        : Center(
                            child: Icon(
                              Icons.album_rounded,
                              color: _kTextSecondary,
                              size: context.sizes.iconLg,
                            ),
                          ),
                  ),
                ),
              ),
              SizedBox(height: context.spacing.xs),
              Text(
                album.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.titleMedium?.copyWith(
                  color: _kTextPrimary,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: context.spacing.xxs),
              Text(
                album.year.isNotEmpty
                    ? album.year
                    : (album.artist.isNotEmpty ? album.artist : 'Album'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall?.copyWith(color: _kTextSecondary),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _playTopSongs(
    BuildContext context,
    List<SongModel> songs, {
    required bool shuffle,
  }) {
    HapticFeedback.mediumImpact();
    final playerVm = context.read<AudioPlayerViewModel>();
    final queue = List<SongModel>.from(songs);
    if (shuffle) {
      queue.shuffle();
    }
    playerVm.playFromQueue(queue, initialIndex: 0);
  }

  String _formatFollowers(int count) {
    if (count >= 1000000) {
      final m = (count / 1000000).toStringAsFixed(1);
      return '${m.endsWith('.0') ? m.substring(0, m.length - 2) : m}M';
    } else if (count >= 1000) {
      final k = (count / 1000).toStringAsFixed(1);
      return '${k.endsWith('.0') ? k.substring(0, k.length - 2) : k}K';
    }
    return count.toString();
  }

  String _formatDuration(Duration d) {
    final m = d.inMinutes;
    final s = d.inSeconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

class _StickyGlassFilterHeaderDelegate extends SliverPersistentHeaderDelegate {
  final Widget child;

  const _StickyGlassFilterHeaderDelegate({required this.child});

  @override
  double get minExtent => 54.0;

  @override
  double get maxExtent => 54.0;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) {
    return SizedBox.expand(child: child);
  }

  @override
  bool shouldRebuild(covariant _StickyGlassFilterHeaderDelegate oldDelegate) =>
      true;
}
