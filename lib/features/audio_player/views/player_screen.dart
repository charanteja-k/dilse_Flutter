import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart' hide RepeatMode;
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/extensions/context_extensions.dart';
import '../../../core/widgets/dilse_notification.dart';
import '../../../data/models/song_model.dart';
import '../viewmodels/audio_player_viewmodel.dart';
import 'album_color_deriver.dart';
import 'animated_lyrics.dart';
import 'queue_bottom_sheet.dart';
import 'song_options_bottom_sheet.dart';
import 'vinyl_record_player.dart';
import 'waveform_scrubber.dart';

/// Full-screen Apple-minimalist monochrome music player with pixel-extracted
/// adaptive artwork backdrop, synchronized lyrics, dual-mode scrubber, and
/// balanced footer controls.
class PlayerScreen extends StatefulWidget {
  const PlayerScreen({super.key});

  @override
  State<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  late final PageController _pageController;
  int _activePageIndex = 0;
  bool _isUserDraggingPage = false;
  bool _isProgrammaticSync = false;
  int? _pendingSyncIndex;
  bool _showLyrics = false;

  int? _doubleTapSeekDirection;
  Timer? _doubleTapSeekTimer;
  int _doubleTapSeekCounter = 0;

  String? _lastExtractedThumbUrl;
  AlbumPalette? _extractedPalette;

  @override
  void initState() {
    super.initState();
    final player = context.read<AudioPlayerViewModel>();
    final initialPage = player.queue.isNotEmpty
        ? player.currentIndex.clamp(0, player.queue.length - 1)
        : 0;
    _activePageIndex = initialPage;
    _pageController = PageController(
      initialPage: initialPage,
      viewportFraction: 0.90,
    );
    _pageController.addListener(_onPageScrolled);
  }

  @override
  void dispose() {
    _doubleTapSeekTimer?.cancel();
    _pageController.removeListener(_onPageScrolled);
    _pageController.dispose();
    super.dispose();
  }

  void _onPageScrolled() {
    if (_pageController.hasClients &&
        _pageController.position.hasContentDimensions) {
      final page = (_pageController.page ?? _activePageIndex.toDouble())
          .round();
      if (page != _activePageIndex && page >= 0) {
        setState(() {
          _activePageIndex = page;
        });
      }
    }
  }

  void _triggerDoubleTapSeek(int direction) {
    final playerVm = context.read<AudioPlayerViewModel>();
    if (playerVm.isLiveRadioMode) return;
    HapticFeedback.lightImpact();
    playerVm.seekRelative(Duration(seconds: direction * 10));
    _doubleTapSeekTimer?.cancel();
    setState(() {
      _doubleTapSeekCounter = _doubleTapSeekDirection == direction
          ? _doubleTapSeekCounter + 1
          : 1;
      _doubleTapSeekDirection = direction;
    });
    _doubleTapSeekTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) {
        setState(() {
          _doubleTapSeekDirection = null;
          _doubleTapSeekCounter = 0;
        });
      }
    });
  }

  void _syncCarouselWithPlayer(int currentIndex) {
    if (_isUserDraggingPage || _pendingSyncIndex == currentIndex) return;
    final currentPage =
        (_pageController.hasClients &&
            _pageController.position.hasContentDimensions)
        ? (_pageController.page?.round() ?? _activePageIndex)
        : _activePageIndex;
    if (currentPage == currentIndex) return;

    _pendingSyncIndex = currentIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final target = _pendingSyncIndex;
      _pendingSyncIndex = null;
      if (!mounted ||
          target == null ||
          !_pageController.hasClients ||
          !_pageController.position.hasContentDimensions ||
          _isUserDraggingPage) {
        return;
      }
      final latestPage = _pageController.page?.round() ?? _activePageIndex;
      if (latestPage == target) return;

      _isProgrammaticSync = true;
      try {
        // Jump directly when multiple tracks advanced in the background so intermediate
        // tracks do not flash or fire onPageChanged skips; slide smoothly for 1-track steps.
        if (_showLyrics || (latestPage - target).abs() > 1) {
          _pageController.jumpToPage(target);
        } else {
          await _pageController.animateToPage(
            target,
            duration: const Duration(milliseconds: 380),
            curve: Curves.easeOutCubic,
          );
        }
      } finally {
        _isProgrammaticSync = false;
      }
    });
  }

  void _ensureArtworkPaletteExtracted(SongModel song) {
    if (_lastExtractedThumbUrl == song.thumbnailUrl) return;
    _lastExtractedThumbUrl = song.thumbnailUrl;
    _extractedPalette = AlbumColorDeriver.getCachedOrFallback(song);
    if (song.thumbnailUrl.isEmpty) return;

    AlbumColorDeriver.extractFromArtwork(song).then((palette) {
      if (!mounted || _lastExtractedThumbUrl != song.thumbnailUrl) return;
      if (_extractedPalette != palette) {
        setState(() {
          _extractedPalette = palette;
        });
      }
    });
  }

  String _queueModeLabel(QueueMode mode) {
    switch (mode) {
      case QueueMode.mix6040:
        return '60 / 40';
      case QueueMode.aiQueue:
        return 'AI Queue';
      case QueueMode.singleLanguage:
        return 'Single Language';
    }
  }

  IconData _queueModeIcon(QueueMode mode) {
    switch (mode) {
      case QueueMode.mix6040:
        return Icons.tune_rounded;
      case QueueMode.aiQueue:
        return Icons.auto_awesome_rounded;
      case QueueMode.singleLanguage:
        return Icons.translate_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Select only structural playback state (never raw position ticks) so steady
    // playback does not rebuild artwork, PageView, or palette gradients 5x/sec.
    context.select<
      AudioPlayerViewModel,
      ({
        String? songId,
        int index,
        int queueLen,
        bool isPlaying,
        bool isBuffering,
        ArtworkStyle artworkStyle,
        ScrubberStyle scrubberStyle,
        bool isLiveRadio,
        RepeatMode repeatMode,
        bool isShuffled,
        int likedCount,
        bool isLoadingLyrics,
        int? lyricsLen,
        QueueMode queueMode,
      })
    >(
      (vm) => (
        songId: vm.currentSong?.id,
        index: vm.currentIndex,
        queueLen: vm.queue.length,
        isPlaying: vm.isPlaying,
        isBuffering: vm.isBuffering,
        artworkStyle: vm.artworkStyle,
        scrubberStyle: vm.scrubberStyle,
        isLiveRadio: vm.isLiveRadioMode,
        repeatMode: vm.repeatMode,
        isShuffled: vm.isShuffled,
        likedCount: vm.likedSongIds.length,
        isLoadingLyrics: vm.isLoadingLyrics,
        lyricsLen: (vm.currentLyricsSynced ?? vm.currentLyricsPlain)?.length,
        queueMode: vm.queueMode,
      ),
    );
    final player = context.read<AudioPlayerViewModel>();
    final currentSong = player.currentSong;
    final queue = player.queue.isNotEmpty
        ? player.queue
        : (currentSong != null ? [currentSong] : <SongModel>[]);

    if (currentSong == null || queue.isEmpty) {
      return Scaffold(
        backgroundColor: context.colors.oledBackground,
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.music_off_rounded,
                color: context.colors.textSecondary,
                size: context.sizes.iconLg,
              ),
              SizedBox(height: context.spacing.sm),
              Text(
                'No active song playing',
                style: context.typography.titleLarge,
              ),
              SizedBox(height: context.spacing.md),
              TextButton(
                onPressed: () => Navigator.of(context).maybePop(),
                child: Text('Return', style: context.typography.bodyLarge),
              ),
            ],
          ),
        ),
      );
    }

    _syncCarouselWithPlayer(player.currentIndex);

    final activeIndex = _activePageIndex.clamp(0, queue.length - 1);
    final shownSong = queue[activeIndex];
    final isLiked = player.isLiked(shownSong.id);

    _ensureArtworkPaletteExtracted(shownSong);
    final palette =
        _extractedPalette ?? AlbumColorDeriver.getCachedOrFallback(shownSong);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final backdrop = palette.resolveAdaptiveBackdrop(
      brightness: Theme.of(context).brightness,
      baseBackground: context.colors.oledBackground,
      baseSurface: context.colors.cardDarkSurface,
    );

    return Scaffold(
      backgroundColor: context.colors.oledBackground,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onVerticalDragEnd: (details) {
          if (details.primaryVelocity == null) return;
          if (details.primaryVelocity! < -300) {
            QueueBottomSheet.show(context);
          } else if (details.primaryVelocity! > 300) {
            Navigator.of(context).maybePop();
          }
        },
        child: Stack(
          children: [
            // 1. Apple-Style Song Color Backdrop
            Positioned.fill(
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 500),
                curve: Curves.easeOutCubic,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [backdrop.top, backdrop.middle, backdrop.bottom],
                    stops: const [0.0, 0.48, 1.0],
                  ),
                ),
              ),
            ),

            // 2. Main Player Foreground Content
            SafeArea(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: context.spacing.xs),
                child: Column(
                  children: [
                    // Minimalist Top Header: Collapse Chevron + Queue Mode Pill + More
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.spacing.sm,
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          IconButton(
                            icon: Icon(
                              Icons.keyboard_arrow_down_rounded,
                              color: context.colors.textPrimary,
                              size: context.sizes.iconLg,
                            ),
                            tooltip: 'Minimize Player',
                            onPressed: () {
                              HapticFeedback.lightImpact();
                              Navigator.of(context).maybePop();
                            },
                          ),
                          _BorderlessScaleButton(
                            scaleDown: 0.94,
                            onTap: () {
                              HapticFeedback.lightImpact();
                              QueueBottomSheet.show(context);
                            },
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: context.spacing.sm,
                                vertical: context.spacing.xs,
                              ),
                              decoration: BoxDecoration(
                                color: context.colors.floatingDockSurface
                                    .withAlpha(isDark ? 190 : 210),
                                borderRadius: context.radius.asBorderRadiusFull,
                                border: Border.all(
                                  color: context.colors.solidMatteBorder,
                                  width: context.sizes.borderThin,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _queueModeIcon(player.queueMode),
                                    color: context.colors.textPrimary,
                                    size: context.sizes.iconSm,
                                  ),
                                  SizedBox(width: context.spacing.xs),
                                  Text(
                                    '${_queueModeLabel(player.queueMode)} • ${queue.length}',
                                    style: context.typography.captionMuted
                                        .copyWith(
                                          color: context.colors.textPrimary,
                                          fontWeight: FontWeight.w600,
                                        ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.more_horiz_rounded,
                              color: context.colors.textPrimary,
                              size: context.sizes.iconMd,
                            ),
                            tooltip: 'Track Options',
                            onPressed: () => SongOptionsBottomSheet.show(
                              context,
                              shownSong,
                              sheetContext: SongOptionsContext.player,
                            ),
                          ),
                        ],
                      ),
                    ),

                    SizedBox(height: context.spacing.sm),

                    // Central Centerpiece: Album Artwork Carousel & Synced Lyrics Overlay
                    Expanded(
                      flex: 10,
                      child: Align(
                        alignment: Alignment.center,
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            final carouselSize = math.min(
                              constraints.maxWidth * 0.84,
                              constraints.maxHeight * 0.94,
                            );

                            return Stack(
                              alignment: Alignment.center,
                              children: [
                                // Layer 1: Swipeable Artwork Carousel
                                IgnorePointer(
                                  ignoring: _showLyrics,
                                  child: AnimatedOpacity(
                                    duration: const Duration(milliseconds: 250),
                                    opacity: _showLyrics ? 0.0 : 1.0,
                                    child: NotificationListener<ScrollNotification>(
                                      onNotification: (notification) {
                                        if (notification
                                            is ScrollStartNotification) {
                                          if (notification.dragDetails !=
                                              null) {
                                            _isProgrammaticSync = false;
                                            _isUserDraggingPage = true;
                                          }
                                        } else if (notification
                                            is ScrollEndNotification) {
                                          _isUserDraggingPage = false;
                                        }
                                        return false;
                                      },
                                      child: PageView.builder(
                                        controller: _pageController,
                                        itemCount: queue.length,
                                        onPageChanged: (index) {
                                          if (_activePageIndex != index) {
                                            setState(() {
                                              _activePageIndex = index;
                                            });
                                          }
                                          if (_isUserDraggingPage &&
                                              !_isProgrammaticSync &&
                                              index != player.currentIndex) {
                                            HapticFeedback.selectionClick();
                                            context
                                                .read<AudioPlayerViewModel>()
                                                .skipToIndex(index);
                                          }
                                        },
                                        physics: player.isLiveRadioMode
                                            ? const NeverScrollableScrollPhysics()
                                            : const BouncingScrollPhysics(),
                                        itemBuilder: (context, index) {
                                          final track = queue[index];
                                          final isCurrent =
                                              index == player.currentIndex;

                                          return AnimatedBuilder(
                                            animation: _pageController,
                                            builder: (context, child) {
                                              double page = player.currentIndex
                                                  .toDouble();
                                              if (_pageController.hasClients &&
                                                  _pageController
                                                      .position
                                                      .hasContentDimensions) {
                                                page =
                                                    _pageController.page ??
                                                    player.currentIndex
                                                        .toDouble();
                                              }
                                              final diff = (page - index).abs();
                                              final scale =
                                                  (1.0 - (diff * 0.14)).clamp(
                                                    0.86,
                                                    1.0,
                                                  );
                                              final opacity =
                                                  (1.0 - (diff * 0.45)).clamp(
                                                    0.45,
                                                    1.0,
                                                  );

                                              return Transform.scale(
                                                scale: scale,
                                                child: Opacity(
                                                  opacity: opacity,
                                                  child: child,
                                                ),
                                              );
                                            },
                                            child: Center(
                                              child: GestureDetector(
                                                behavior:
                                                    HitTestBehavior.opaque,
                                                onDoubleTapDown: isCurrent
                                                    ? (details) {
                                                        if (details
                                                                .localPosition
                                                                .dx <
                                                            carouselSize / 2) {
                                                          _triggerDoubleTapSeek(
                                                            -1,
                                                          );
                                                        } else {
                                                          _triggerDoubleTapSeek(
                                                            1,
                                                          );
                                                        }
                                                      }
                                                    : null,
                                                child: AnimatedScale(
                                                  scale:
                                                      (isCurrent &&
                                                          !player.isPlaying)
                                                      ? 0.94
                                                      : 1.0,
                                                  duration: const Duration(
                                                    milliseconds: 350,
                                                  ),
                                                  curve: Curves.easeOutCubic,
                                                  child: Stack(
                                                    alignment: Alignment.center,
                                                    children: [
                                                      player.artworkStyle ==
                                                              ArtworkStyle.vinyl
                                                          ? VinylRecordPlayer(
                                                              key: ValueKey(
                                                                'vinyl_${track.id}',
                                                              ),
                                                              imageUrl: track
                                                                  .thumbnailUrl,
                                                              isPlaying:
                                                                  isCurrent &&
                                                                  player
                                                                      .isPlaying,
                                                              dominantColor: context
                                                                  .colors
                                                                  .cardDarkSurface,
                                                              vibrantColor: context
                                                                  .colors
                                                                  .textPrimary,
                                                              size:
                                                                  carouselSize *
                                                                  0.94,
                                                            )
                                                          : Container(
                                                              width:
                                                                  carouselSize,
                                                              height:
                                                                  carouselSize,
                                                              decoration: BoxDecoration(
                                                                borderRadius:
                                                                    BorderRadius.circular(
                                                                      context
                                                                          .sizes
                                                                          .playerArtworkRadius,
                                                                    ),
                                                                border: Border.all(
                                                                  color: context
                                                                      .colors
                                                                      .solidMatteBorder,
                                                                  width: context
                                                                      .sizes
                                                                      .borderThin,
                                                                ),
                                                                boxShadow: [
                                                                  BoxShadow(
                                                                    color: context
                                                                        .colors
                                                                        .oledBackground
                                                                        .withAlpha(
                                                                          isDark
                                                                              ? 110
                                                                              : 32,
                                                                        ),
                                                                    blurRadius:
                                                                        context
                                                                            .spacing
                                                                            .xl,
                                                                    offset: Offset(
                                                                      0,
                                                                      context
                                                                          .spacing
                                                                          .md,
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                              child: ClipRRect(
                                                                borderRadius:
                                                                    BorderRadius.circular(
                                                                      context
                                                                          .sizes
                                                                          .playerArtworkRadius,
                                                                    ),
                                                                child:
                                                                    track
                                                                        .thumbnailUrl
                                                                        .isNotEmpty
                                                                    ? Image.network(
                                                                        track
                                                                            .thumbnailUrl,
                                                                        fit: BoxFit
                                                                            .cover,
                                                                        cacheWidth:
                                                                            800,
                                                                        cacheHeight:
                                                                            800,
                                                                        errorBuilder:
                                                                            (
                                                                              context,
                                                                              error,
                                                                              stackTrace,
                                                                            ) => _buildArtworkFallback(
                                                                              context,
                                                                            ),
                                                                      )
                                                                    : _buildArtworkFallback(
                                                                        context,
                                                                      ),
                                                              ),
                                                            ),

                                                      // Option 1: Floating Monochrome Capsule Seek Pill
                                                      if (isCurrent &&
                                                          _doubleTapSeekDirection !=
                                                              null)
                                                        Positioned.fill(
                                                          child: IgnorePointer(
                                                            child: Padding(
                                                              padding:
                                                                  EdgeInsets.symmetric(
                                                                    horizontal:
                                                                        context
                                                                            .spacing
                                                                            .lg,
                                                                  ),
                                                              child: Align(
                                                                alignment:
                                                                    _doubleTapSeekDirection ==
                                                                        -1
                                                                    ? Alignment
                                                                          .centerLeft
                                                                    : Alignment
                                                                          .centerRight,
                                                                child: TweenAnimationBuilder<double>(
                                                                  key: ValueKey(
                                                                    '${_doubleTapSeekDirection}_$_doubleTapSeekCounter',
                                                                  ),
                                                                  tween: Tween(
                                                                    begin: 0.86,
                                                                    end: 1.0,
                                                                  ),
                                                                  duration:
                                                                      const Duration(
                                                                        milliseconds:
                                                                            180,
                                                                      ),
                                                                  curve: Curves
                                                                      .easeOutBack,
                                                                  builder:
                                                                      (
                                                                        context,
                                                                        scale,
                                                                        child,
                                                                      ) => Transform.scale(
                                                                        scale:
                                                                            scale,
                                                                        child:
                                                                            child,
                                                                      ),
                                                                  child: Container(
                                                                    padding: EdgeInsets.symmetric(
                                                                      horizontal:
                                                                          context
                                                                              .spacing
                                                                              .md,
                                                                      vertical: context
                                                                          .spacing
                                                                          .sm,
                                                                    ),
                                                                    decoration: BoxDecoration(
                                                                      color: context
                                                                          .colors
                                                                          .cardDarkSurface
                                                                          .withAlpha(
                                                                            235,
                                                                          ),
                                                                      borderRadius: context
                                                                          .radius
                                                                          .asBorderRadiusFull,
                                                                      border: Border.all(
                                                                        color: context
                                                                            .colors
                                                                            .solidMatteBorder,
                                                                        width: context
                                                                            .sizes
                                                                            .borderThin,
                                                                      ),
                                                                    ),
                                                                    child: Row(
                                                                      mainAxisSize:
                                                                          MainAxisSize
                                                                              .min,
                                                                      children: [
                                                                        if (_doubleTapSeekDirection ==
                                                                            -1) ...[
                                                                          Icon(
                                                                            Icons.replay_10_rounded,
                                                                            color:
                                                                                context.colors.textPrimary,
                                                                            size:
                                                                                context.sizes.iconMd,
                                                                          ),
                                                                          SizedBox(
                                                                            width:
                                                                                context.spacing.xs,
                                                                          ),
                                                                          Text(
                                                                            '-${_doubleTapSeekCounter * 10}s',
                                                                            style: context.typography.titleMedium.copyWith(
                                                                              color: context.colors.textPrimary,
                                                                              fontWeight: FontWeight.w700,
                                                                            ),
                                                                          ),
                                                                        ] else ...[
                                                                          Text(
                                                                            '+${_doubleTapSeekCounter * 10}s',
                                                                            style: context.typography.titleMedium.copyWith(
                                                                              color: context.colors.textPrimary,
                                                                              fontWeight: FontWeight.w700,
                                                                            ),
                                                                          ),
                                                                          SizedBox(
                                                                            width:
                                                                                context.spacing.xs,
                                                                          ),
                                                                          Icon(
                                                                            Icons.forward_10_rounded,
                                                                            color:
                                                                                context.colors.textPrimary,
                                                                            size:
                                                                                context.sizes.iconMd,
                                                                          ),
                                                                        ],
                                                                      ],
                                                                    ),
                                                                  ),
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ),
                                ),

                                // Layer 2: Parallel Synced Lyrics Overlay
                                IgnorePointer(
                                  ignoring: !_showLyrics,
                                  child: AnimatedOpacity(
                                    duration: const Duration(milliseconds: 250),
                                    opacity: _showLyrics ? 1.0 : 0.0,
                                    child: Container(
                                      width: double.infinity,
                                      height: constraints.maxHeight,
                                      padding: EdgeInsets.symmetric(
                                        horizontal: context.spacing.md,
                                        vertical: context.spacing.sm,
                                      ),
                                      decoration: BoxDecoration(
                                        color: context.colors.oledBackground
                                            .withAlpha(72),
                                        borderRadius: context
                                            .radius
                                            .asBorderRadiusArtwork,
                                      ),
                                      child: player.isLoadingLyrics
                                          ? Center(
                                              child: CircularProgressIndicator(
                                                color:
                                                    context.colors.textPrimary,
                                                strokeWidth:
                                                    context.spacing.xxs,
                                              ),
                                            )
                                          : AnimatedLyrics(
                                              key: ValueKey(
                                                'lyrics_${shownSong.id}',
                                              ),
                                              rawLyrics:
                                                  player.currentLyricsSynced ??
                                                  player.currentLyricsPlain ??
                                                  '',
                                              songTitle: shownSong.title,
                                              songArtist: shownSong.artist,
                                              songAlbum: shownSong.album,
                                              songArtworkUrl:
                                                  shownSong.thumbnailUrl,
                                              songId: shownSong.id,
                                              positionStream:
                                                  player.positionStream,
                                              initialPosition: player.position,
                                              vibrantColor:
                                                  context.colors.textPrimary,
                                              onSeek: (target) {
                                                context
                                                    .read<
                                                      AudioPlayerViewModel
                                                    >()
                                                    .seek(target);
                                              },
                                            ),
                                    ),
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ),

                    SizedBox(height: context.spacing.md),

                    // Clean Apple Metadata Row: Title + Artist Left, Like + Circular Matte More Right
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.spacing.lg,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  shownSong.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.typography.playerTitle,
                                ),
                                SizedBox(height: context.spacing.xxs),
                                Text(
                                  shownSong.artist,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: context.typography.playerSubtitle,
                                ),
                              ],
                            ),
                          ),
                          SizedBox(width: context.spacing.sm),
                          _BorderlessScaleButton(
                            onTap: () {
                              HapticFeedback.lightImpact();
                              context.read<AudioPlayerViewModel>().toggleLike(
                                shownSong,
                              );
                              DilSeNotification.heart(
                                context,
                                isLiked
                                    ? 'Removed from Liked Songs'
                                    : 'Added to Liked Songs',
                                subtitle: shownSong.title,
                              );
                            },
                            child: SizedBox(
                              width: context.sizes.playerControlPillSize,
                              height: context.sizes.playerControlPillSize,
                              child: Center(
                                child: Icon(
                                  isLiked
                                      ? Icons.favorite_rounded
                                      : Icons.favorite_border_rounded,
                                  color: isLiked
                                      ? context.colors.textPrimary
                                      : context.colors.textSecondary,
                                  size: context.sizes.iconMd,
                                ),
                              ),
                            ),
                          ),
                          SizedBox(width: context.spacing.xs),
                          _BorderlessScaleButton(
                            onTap: () {
                              HapticFeedback.lightImpact();
                              SongOptionsBottomSheet.show(
                                context,
                                shownSong,
                                sheetContext: SongOptionsContext.player,
                              );
                            },
                            child: Container(
                              width: context.sizes.playerControlPillSize,
                              height: context.sizes.playerControlPillSize,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: context.colors.cardDarkSurface.withAlpha(
                                  200,
                                ),
                                border: Border.all(
                                  color: context.colors.solidMatteBorder,
                                  width: context.sizes.borderThin,
                                ),
                              ),
                              child: Center(
                                child: Icon(
                                  Icons.more_horiz_rounded,
                                  color: context.colors.textPrimary,
                                  size: context.sizes.iconSm,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),

                    SizedBox(height: context.spacing.sm),

                    // Dual-Mode Scrubber (Apple Expanding Pill or Monochrome Waveform)
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.spacing.lg,
                      ),
                      child: _IsolatedPlayerScrubber(shownSong: shownSong),
                    ),

                    SizedBox(height: context.spacing.sm),

                    // Primary Transport Controls: Tactile Monochrome Prev / Play-Pause / Next
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.spacing.lg,
                        vertical: context.spacing.xs,
                      ),
                      child: Row(
                        children: [
                          const Spacer(flex: 2),
                          _BorderlessScaleButton(
                            scaleDown: 0.88,
                            onTap: player.isLiveRadioMode
                                ? () {}
                                : () {
                                    HapticFeedback.mediumImpact();
                                    context
                                        .read<AudioPlayerViewModel>()
                                        .skipPrevious();
                                  },
                            child: SizedBox(
                              width: context.sizes.playerHeroPlaySize,
                              height: context.sizes.playerHeroPlaySize,
                              child: Center(
                                child: Icon(
                                  Icons.skip_previous_rounded,
                                  color: player.isLiveRadioMode
                                      ? context.colors.textSecondary.withAlpha(
                                          90,
                                        )
                                      : context.colors.textPrimary,
                                  size: context.sizes.playerSkipIconSize,
                                ),
                              ),
                            ),
                          ),
                          const Spacer(flex: 1),
                          _BorderlessScaleButton(
                            scaleDown: 0.90,
                            onTap: () {
                              HapticFeedback.mediumImpact();
                              context
                                  .read<AudioPlayerViewModel>()
                                  .togglePlayPause();
                            },
                            child: SizedBox(
                              width: context.sizes.playerHeroPlaySize,
                              height: context.sizes.playerHeroPlaySize,
                              child: player.isBuffering
                                  ? Center(
                                      child: SizedBox(
                                        width: context.sizes.iconLg,
                                        height: context.sizes.iconLg,
                                        child: CircularProgressIndicator(
                                          valueColor:
                                              AlwaysStoppedAnimation<Color>(
                                                context.colors.textPrimary,
                                              ),
                                          strokeWidth: context.spacing.xxs,
                                        ),
                                      ),
                                    )
                                  : Center(
                                      child: AnimatedSwitcher(
                                        duration: const Duration(
                                          milliseconds: 200,
                                        ),
                                        transitionBuilder: (child, animation) =>
                                            ScaleTransition(
                                              scale: animation,
                                              child: FadeTransition(
                                                opacity: animation,
                                                child: child,
                                              ),
                                            ),
                                        child: Icon(
                                          player.isPlaying
                                              ? Icons.pause_rounded
                                              : Icons.play_arrow_rounded,
                                          key: ValueKey<bool>(player.isPlaying),
                                          color: context.colors.textPrimary,
                                          size: context
                                              .sizes
                                              .playerHeroPlayIconSize,
                                        ),
                                      ),
                                    ),
                            ),
                          ),
                          const Spacer(flex: 1),
                          _BorderlessScaleButton(
                            scaleDown: 0.88,
                            onTap: player.isLiveRadioMode
                                ? () {}
                                : () {
                                    HapticFeedback.mediumImpact();
                                    context
                                        .read<AudioPlayerViewModel>()
                                        .skipNext();
                                  },
                            child: SizedBox(
                              width: context.sizes.playerHeroPlaySize,
                              height: context.sizes.playerHeroPlaySize,
                              child: Center(
                                child: Icon(
                                  Icons.skip_next_rounded,
                                  color: player.isLiveRadioMode
                                      ? context.colors.textSecondary.withAlpha(
                                          90,
                                        )
                                      : context.colors.textPrimary,
                                  size: context.sizes.playerSkipIconSize,
                                ),
                              ),
                            ),
                          ),
                          const Spacer(flex: 2),
                        ],
                      ),
                    ),

                    SizedBox(height: context.spacing.xs),

                    // Balanced 4-Icon Monochrome Footer Dock: Lyrics · Shuffle · Repeat · Queue
                    Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: context.spacing.lg,
                        vertical: context.spacing.xxs,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: _FooterDockButton(
                              icon: _showLyrics
                                  ? Icons.lyrics_rounded
                                  : Icons.lyrics_outlined,
                              label: 'Lyrics',
                              isActive: _showLyrics,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() {
                                  _showLyrics = !_showLyrics;
                                });
                                if (_showLyrics) {
                                  context
                                      .read<AudioPlayerViewModel>()
                                      .fetchLyricsForCurrentSong();
                                }
                              },
                            ),
                          ),
                          Expanded(
                            child: _FooterDockButton(
                              icon: Icons.shuffle_rounded,
                              label: 'Shuffle',
                              isActive: player.isShuffled,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                context
                                    .read<AudioPlayerViewModel>()
                                    .toggleShuffle();
                              },
                            ),
                          ),
                          Expanded(
                            child: _FooterDockButton(
                              icon: player.repeatMode == RepeatMode.one
                                  ? Icons.repeat_one_rounded
                                  : Icons.repeat_rounded,
                              label: player.repeatMode == RepeatMode.one
                                  ? 'Repeat 1'
                                  : 'Repeat',
                              isActive: player.repeatMode != RepeatMode.off,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                context
                                    .read<AudioPlayerViewModel>()
                                    .toggleRepeatMode();
                              },
                            ),
                          ),
                          Expanded(
                            child: _FooterDockButton(
                              icon: Icons.queue_music_rounded,
                              label: 'Queue',
                              isActive: false,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                QueueBottomSheet.show(context);
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildArtworkFallback(BuildContext context) {
    return Container(
      color: context.colors.cardDarkSurface,
      child: Center(
        child: Icon(
          Icons.music_note_rounded,
          color: context.colors.textSecondary,
          size: context.sizes.playerHeroPlayIconSize,
        ),
      ),
    );
  }
}

class _IsolatedPlayerScrubber extends StatelessWidget {
  final SongModel shownSong;

  const _IsolatedPlayerScrubber({required this.shownSong});

  @override
  Widget build(BuildContext context) {
    final slice = context
        .select<
          AudioPlayerViewModel,
          ({Duration pos, Duration dur, ScrubberStyle style, bool isLiveRadio})
        >(
          (vm) => (
            pos: vm.position,
            dur: vm.duration,
            style: vm.scrubberStyle,
            isLiveRadio: vm.isLiveRadioMode,
          ),
        );

    return WaveformScrubber(
      position: slice.pos,
      duration: slice.dur > Duration.zero ? slice.dur : shownSong.duration,
      songId: shownSong.id,
      style: slice.style,
      isLiveRadio: slice.isLiveRadio,
      onSeek: (newPos) {
        context.read<AudioPlayerViewModel>().seek(newPos);
      },
    );
  }
}

class _FooterDockButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isActive;
  final VoidCallback onTap;

  const _FooterDockButton({
    required this.icon,
    required this.label,
    required this.isActive,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final activeColor = isActive
        ? context.colors.textPrimary
        : context.colors.textSecondary;

    return Center(
      child: _BorderlessScaleButton(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: EdgeInsets.symmetric(
            horizontal: context.spacing.sm,
            vertical: context.spacing.xs,
          ),
          decoration: isActive
              ? BoxDecoration(
                  color: context.colors.textPrimary.withAlpha(24),
                  borderRadius: context.radius.asBorderRadiusLg,
                  border: Border.all(
                    color: context.colors.solidMatteBorder,
                    width: context.sizes.borderThin,
                  ),
                )
              : null,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: activeColor, size: context.sizes.iconMd),
              SizedBox(height: context.spacing.xxs),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.typography.captionMuted.copyWith(
                  color: activeColor,
                  fontWeight: isActive ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Borderless interactive scale button providing fluid haptic tap feedback.
class _BorderlessScaleButton extends StatefulWidget {
  final Widget child;
  final VoidCallback onTap;
  final double scaleDown;

  const _BorderlessScaleButton({
    required this.child,
    required this.onTap,
    this.scaleDown = 0.88,
  });

  @override
  State<_BorderlessScaleButton> createState() => _BorderlessScaleButtonState();
}

class _BorderlessScaleButtonState extends State<_BorderlessScaleButton> {
  bool _isDown = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _isDown = true),
      onTapUp: (_) => setState(() => _isDown = false),
      onTapCancel: () => setState(() => _isDown = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _isDown ? widget.scaleDown : 1.0,
        duration: const Duration(milliseconds: 140),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}
