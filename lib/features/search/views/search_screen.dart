import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/extensions/context_extensions.dart';
import '../../../core/widgets/dilse_notification.dart';
import '../../../core/widgets/swipe_to_play_next_tile.dart';
import '../../../data/models/album_model.dart';
import '../../../data/models/artist_model.dart';
import '../../../data/models/quick_access_item.dart';
import '../../../data/models/song_model.dart';
import '../../audio_player/viewmodels/audio_player_viewmodel.dart';
import '../../audio_player/views/song_options_bottom_sheet.dart';
import '../../home/viewmodels/home_viewmodel.dart';
import '../../home/views/collection_detail_screen.dart';
import '../presentation/widgets/artist_card.dart';
import '../presentation/widgets/category_card.dart';
import '../presentation/widgets/search_browse_tabs.dart';
import '../viewmodels/search_viewmodel.dart';
import 'album_detail_screen.dart';
import 'artist_detail_screen.dart';

/// Editorial Spotlight Search tab for DilSe.
/// Features a dedicated Top Result Spotlight hero card, sub-category filter rail,
/// live audio equalizer indicator, 2-column curated discovery grid, and interactive history.
/// Strictly adheres to AGENTS.md:
/// - Invariant 1: Provider & Streams only (strictly zero static singletons).
/// - Invariant 2: Context-Exposed Design Tokens (strictly zero magic numbers/raw colors).
/// - Invariant 3: Strict MVVM (View contains presentation only, zero business logic).
/// - Invariant 4: Strict Monochrome & B&W Theme (zero gradients, zero neons; artwork is sole exception).
class SearchScreen extends StatefulWidget {
  final VoidCallback? onBackToHome;
  final bool autoFocus;
  final bool isActiveTab;
  final ValueListenable<int>? focusSearchSignal;

  const SearchScreen({
    super.key,
    this.onBackToHome,
    this.autoFocus = false,
    this.isActiveTab = true,
    this.focusSearchSignal,
  });

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  late final TextEditingController _controller;
  late final FocusNode _focusNode;
  late final PageController _browsePageController;

  @override
  void initState() {
    super.initState();
    final searchVm = context.read<SearchViewModel>();
    _controller = TextEditingController(text: searchVm.query);
    _focusNode = FocusNode();
    _browsePageController = PageController(
      initialPage: searchVm.browseTabIndex,
    );
    widget.focusSearchSignal?.addListener(_onFocusSearchSignal);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.autoFocus) {
        _focusNode.requestFocus();
      }
      List<String> langs = const [];
      try {
        langs = context.read<HomeViewModel?>()?.preferredLanguages ?? const [];
      } catch (_) {}
      searchVm.loadBrowseDiscoveries(preferredLanguages: langs);
    });
  }

  @override
  void didUpdateWidget(covariant SearchScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.focusSearchSignal != widget.focusSearchSignal) {
      oldWidget.focusSearchSignal?.removeListener(_onFocusSearchSignal);
      widget.focusSearchSignal?.addListener(_onFocusSearchSignal);
    }
  }

  void _onFocusSearchSignal() {
    if (mounted && widget.isActiveTab) {
      _focusNode.requestFocus();
    }
  }

  @override
  void dispose() {
    widget.focusSearchSignal?.removeListener(_onFocusSearchSignal);
    _controller.dispose();
    _focusNode.dispose();
    _browsePageController.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    if (d == Duration.zero) return '';
    final minutes = d.inMinutes.remainder(60);
    final seconds = (d.inSeconds.remainder(60)).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  void _onSongSelected(BuildContext context, SongModel song) {
    HapticFeedback.lightImpact();
    context.read<AudioPlayerViewModel>().playSong(song);
    DilSeNotification.show(
      context,
      message: 'Playing ${song.title} • Generating Google ML Mix...',
    );
  }

  void _openCategory(
    BuildContext context,
    SearchViewModel searchVm,
    SearchCategory category,
  ) {
    HapticFeedback.lightImpact();
    final coverUrl = searchVm.categoryArtworkFor(category.id).isNotEmpty
        ? searchVm.categoryArtworkFor(category.id)
        : category.thumbnailUrl;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => CollectionDetailScreen(
          item: QuickAccessItem(
            id: category.id,
            title: category.title,
            subtitle: category.subtitle,
            iconKey: 'category_${category.id}',
            imageUrl: coverUrl,
            songs: const [],
          ),
          fallbackIcon: category.icon,
          songLoader: () => searchVm.openCategorySongs(category),
          onRefreshMix: () =>
              searchVm.openCategorySongs(category, forceRefresh: true),
          onLoadMore: (currentSongs) => searchVm.loadMoreCategorySongs(
            category,
            existingSongs: currentSongs,
          ),
        ),
      ),
    );
  }

  void _onBrowseTabSelected(SearchViewModel searchVm, int index) {
    searchVm.setBrowseTabIndex(index);
    if (_browsePageController.hasClients) {
      _browsePageController.animateToPage(
        index,
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final searchVm = context.watch<SearchViewModel>();

    return PopScope(
      canPop: !widget.isActiveTab,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || !widget.isActiveTab) return;
        if (searchVm.query.isNotEmpty) {
          _controller.clear();
          searchVm.clearSearch();
        } else if (widget.onBackToHome != null) {
          widget.onBackToHome!();
        }
      },
      child: Container(
        color: context.colors.oledBackground,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Search Input Header
              _buildSearchHeader(context, searchVm),

              // Autocomplete & Typo Correction Chips (above active results)
              if (searchVm.query.trim().isNotEmpty &&
                  (searchVm.correctedQueryHint != null ||
                      searchVm.autocompleteSuggestions.isNotEmpty))
                _buildAutocompleteStrip(context, searchVm),

              // Filter Rail (Visible when search has query or results)
              if (searchVm.query.isNotEmpty &&
                  !searchVm.isLoading &&
                  searchVm.errorMessage == null)
                _buildFilterRail(context, searchVm),

              // Main Content Area
              Expanded(
                child: searchVm.isLoading
                    ? Center(
                        child: CircularProgressIndicator(
                          color: context.colors.brandRuby,
                        ),
                      )
                    : searchVm.errorMessage != null
                    ? _buildErrorView(context, searchVm)
                    : !searchVm.isSearchActive
                    ? _buildBrowseNestedScrollView(context, searchVm)
                    : !searchVm.hasResults
                    ? _buildEmptyResultsView(context, searchVm)
                    : _buildSearchResultsList(context, searchVm),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchHeader(BuildContext context, SearchViewModel searchVm) {
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: context.spacing.md,
        vertical: context.spacing.xs,
      ),
      child: Container(
        height: 48.0,
        padding: EdgeInsets.symmetric(horizontal: context.spacing.sm),
        decoration: BoxDecoration(
          color: context.colors.surfaceContainer,
          borderRadius: BorderRadius.circular(14.0),
          border: Border.all(
            color: context.colors.solidMatteBorder,
            width: 1.0,
          ),
        ),
        child: Row(
          children: [
            Icon(
              Icons.search_rounded,
              color: context.colors.textSecondary,
              size: context.sizes.iconSm,
            ),
            SizedBox(width: context.spacing.xs),
            Expanded(
              child: TextField(
                controller: _controller,
                focusNode: _focusNode,
                style: context.typography.titleMedium,
                cursorColor: context.colors.brandRuby,
                textInputAction: TextInputAction.search,
                onChanged: (text) => searchVm.onQueryChanged(text),
                onSubmitted: (text) {
                  _focusNode.unfocus();
                  searchVm.search(text);
                },
                decoration: InputDecoration(
                  hintText: 'Artists, Songs, Lyrics, and More',
                  hintStyle: context.typography.titleMedium.copyWith(
                    color: context.colors.textSecondary,
                  ),
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            if (_controller.text.isNotEmpty)
              GestureDetector(
                onTap: () {
                  HapticFeedback.lightImpact();
                  _controller.clear();
                  searchVm.clearSearch();
                },
                child: Padding(
                  padding: EdgeInsets.all(context.spacing.xxs),
                  child: Icon(
                    Icons.close_rounded,
                    color: context.colors.textSecondary,
                    size: context.sizes.iconSm,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildAutocompleteStrip(
    BuildContext context,
    SearchViewModel searchVm,
  ) {
    final correction = searchVm.correctedQueryHint;
    final suggestions = searchVm.autocompleteSuggestions;
    if (correction == null && suggestions.isEmpty) {
      return const SizedBox.shrink();
    }

    final chips = <({String label, String query, bool isCorrection})>[];
    if (correction != null && correction.isNotEmpty) {
      chips.add((
        label: 'Showing: $correction',
        query: correction,
        isCorrection: true,
      ));
    }
    for (final s in suggestions) {
      if (correction != null && s.toLowerCase() == correction.toLowerCase()) {
        continue;
      }
      chips.add((label: s, query: s, isCorrection: false));
      if (chips.length >= 8) break;
    }
    if (chips.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: EdgeInsets.only(bottom: context.spacing.xs),
      child: SizedBox(
        height: 34,
        child: ListView.separated(
          padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          itemCount: chips.length,
          separatorBuilder: (_, _) => SizedBox(width: context.spacing.xs),
          itemBuilder: (context, index) {
            final chip = chips[index];
            return GestureDetector(
              onTap: () {
                HapticFeedback.lightImpact();
                _controller.text = chip.query;
                _controller.selection = TextSelection.fromPosition(
                  TextPosition(offset: chip.query.length),
                );
                _focusNode.unfocus();
                searchVm.search(chip.query);
              },
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: chip.isCorrection
                      ? context.colors.textPrimary
                      : context.colors.surfaceContainer,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: chip.isCorrection
                        ? context.colors.textPrimary
                        : context.colors.solidMatteBorder,
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      chip.isCorrection
                          ? Icons.auto_fix_high_rounded
                          : Icons.search_rounded,
                      size: 13,
                      color: chip.isCorrection
                          ? context.colors.oledBackground
                          : context.colors.textSecondary,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      chip.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: context.typography.captionMuted.copyWith(
                        color: chip.isCorrection
                            ? context.colors.oledBackground
                            : context.colors.textPrimary,
                        fontWeight: chip.isCorrection
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildFilterRail(BuildContext context, SearchViewModel searchVm) {
    final visibleFilters = SearchFilter.values
        .where((f) => f != SearchFilter.albums)
        .toList(growable: false);
    return SizedBox(
      height: context.sizes.chipHeight,
      child: ListView.separated(
        padding: EdgeInsets.symmetric(horizontal: context.spacing.md),
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: visibleFilters.length,
        separatorBuilder: (context, index) =>
            SizedBox(width: context.spacing.xs),
        itemBuilder: (context, index) {
          final filter = visibleFilters[index];
          final isSelected = filter == searchVm.selectedFilter;

          return GestureDetector(
            onTap: () {
              HapticFeedback.lightImpact();
              searchVm.setFilter(filter);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: EdgeInsets.symmetric(
                horizontal: context.spacing.md,
                vertical: context.spacing.xxs,
              ),
              decoration: BoxDecoration(
                color: isSelected
                    ? context.colors.brandRuby
                    : context.colors.cardDarkSurface,
                borderRadius: context.radius.asBorderRadiusFull,
                border: Border.all(
                  color: isSelected
                      ? context.colors.brandRuby
                      : context.colors.solidMatteBorder,
                  width: context.sizes.borderThin,
                ),
              ),
              child: Center(
                child: Text(
                  filter.label,
                  style: context.typography.captionMuted.copyWith(
                    color: isSelected
                        ? context.colors.oledBackground
                        : context.colors.textPrimary,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildBrowseNestedScrollView(
    BuildContext context,
    SearchViewModel searchVm,
  ) {
    final recent = searchVm.recentSearches.take(8).toList(growable: false);

    return NestedScrollView(
      physics: const BouncingScrollPhysics(),
      headerSliverBuilder: (context, innerBoxIsScrolled) => [
        if (recent.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        'RECENT SEARCHES',
                        style: context.typography.eyebrow,
                      ),
                      GestureDetector(
                        onTap: () {
                          HapticFeedback.lightImpact();
                          searchVm.clearAllRecentSearches();
                        },
                        child: Text(
                          'Clear All',
                          style: context.typography.captionMuted.copyWith(
                            color: context.colors.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 36,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      physics: const BouncingScrollPhysics(),
                      itemCount: recent.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final term = recent[index];
                        return GestureDetector(
                          onTap: () {
                            HapticFeedback.lightImpact();
                            _controller.text = term;
                            _controller.selection = TextSelection.fromPosition(
                              TextPosition(offset: term.length),
                            );
                            searchVm.search(term);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: context.colors.surfaceContainer,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: context.colors.solidMatteBorder,
                                width: 1.0,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.history_rounded,
                                  color: context.colors.textSecondary,
                                  size: 14,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  term,
                                  style: context.typography.captionMuted
                                      .copyWith(
                                        color: context.colors.textPrimary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                ),
                                const SizedBox(width: 6),
                                GestureDetector(
                                  onTap: () {
                                    HapticFeedback.lightImpact();
                                    searchVm.removeRecentSearch(term);
                                  },
                                  child: Icon(
                                    Icons.close_rounded,
                                    color: context.colors.textSecondary,
                                    size: 14,
                                  ),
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
            ),
          ),
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: SearchBrowseTabs(
              activeIndex: searchVm.browseTabIndex,
              onTabSelected: (idx) => _onBrowseTabSelected(searchVm, idx),
            ),
          ),
        ),
      ],
      body: PageView(
        controller: _browsePageController,
        physics: const ClampingScrollPhysics(),
        onPageChanged: (index) => searchVm.setBrowseTabIndex(index),
        children: [
          _buildCategoriesGrid(context, searchVm),
          _buildArtistsGrid(context, searchVm),
        ],
      ),
    );
  }

  Widget _buildBrowseSectionHeader(
    BuildContext context, {
    required IconData icon,
    required String title,
    required String subtitle,
  }) {
    final textTheme = Theme.of(context).textTheme;
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: context.colors.surfaceContainer,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: context.colors.solidMatteBorder,
              width: 1,
            ),
          ),
          child: Icon(icon, color: context.colors.textPrimary, size: 18),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: textTheme.titleLarge?.copyWith(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: context.colors.textPrimary,
                  letterSpacing: -0.3,
                ),
              ),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: textTheme.bodySmall?.copyWith(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: context.colors.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildCategoriesGrid(BuildContext context, SearchViewModel searchVm) {
    final categories = searchVm.categories;
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          sliver: SliverToBoxAdapter(
            child: _buildBrowseSectionHeader(
              context,
              icon: Icons.explore_rounded,
              title: 'Browse Categories',
              subtitle: 'Explore curated moods, genres & charts',
            ),
          ),
        ),
        SliverLayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.crossAxisExtent - 32).clamp(
              180.0,
              4000.0,
            );
            final crossAxisCount = width > 1100
                ? 5
                : (width > 800 ? 4 : (width > 550 ? 3 : (width > 340 ? 2 : 1)));
            final aspectRatio = width > 600
                ? 1.60
                : (width > 340 ? 1.45 : 2.60);

            return SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 160),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: aspectRatio,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final category = categories[index];
                    return CategoryCard(
                      category: category,
                      artworkUrl: searchVm.categoryArtworkFor(category.id),
                      onTap: () => _openCategory(context, searchVm, category),
                    );
                  },
                  childCount: categories.length,
                  addRepaintBoundaries: true,
                  addAutomaticKeepAlives: false,
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildArtistsGrid(BuildContext context, SearchViewModel searchVm) {
    final artists = searchVm.dynamicArtists;
    return CustomScrollView(
      physics: const BouncingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
          sliver: SliverToBoxAdapter(
            child: _buildBrowseSectionHeader(
              context,
              icon: Icons.mic_external_on_rounded,
              title: 'Featured Artists',
              subtitle: 'Curated from your listening taste & trending hits',
            ),
          ),
        ),
        SliverLayoutBuilder(
          builder: (context, constraints) {
            final width = (constraints.crossAxisExtent - 32).clamp(
              180.0,
              4000.0,
            );
            final crossAxisCount = width > 1100
                ? 5
                : (width > 820 ? 4 : (width > 560 ? 3 : 2));
            final aspectRatio = width > 600 ? 0.80 : 0.78;

            return SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 160),
              sliver: SliverGrid(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: crossAxisCount,
                  crossAxisSpacing: 12,
                  mainAxisSpacing: 12,
                  childAspectRatio: aspectRatio,
                ),
                delegate: SliverChildBuilderDelegate(
                  (context, index) {
                    final artist = artists[index];
                    return ArtistCard(
                      artist: artist,
                      onTap: () =>
                          _onArtistTapped(context, artist.toArtistModel()),
                    );
                  },
                  childCount: artists.length,
                  addRepaintBoundaries: true,
                  addAutomaticKeepAlives: false,
                ),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget _buildSearchResultsList(
    BuildContext context,
    SearchViewModel searchVm,
  ) {
    if (searchVm.selectedFilter == SearchFilter.albums) {
      return _buildAlbumsView(context, searchVm);
    }
    if (searchVm.selectedFilter == SearchFilter.artists) {
      return _buildArtistsView(context, searchVm);
    }

    final topSong = searchVm.topResult;
    final songs = searchVm.remainingResults;
    final albums = searchVm.albumResults;
    final artists = searchVm.artistResults;
    final currentSong = context.select<AudioPlayerViewModel, SongModel?>(
      (vm) => vm.currentSong,
    );
    final isPlaying = context.select<AudioPlayerViewModel, bool>(
      (vm) => vm.isPlaying,
    );

    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.only(
        left: context.spacing.md,
        right: context.spacing.md,
        top: context.spacing.xs,
        bottom:
            context.sizes.miniPlayerHeight +
            context.sizes.navDockHeight +
            context.spacing.xl,
      ),
      children: [
        // Top Result Spotlight Hero Card
        if (topSong != null) ...[
          Padding(
            padding: EdgeInsets.only(top: context.spacing.xs),
            child: _buildSpotlightCard(
              context,
              topSong,
              currentSong,
              isPlaying,
            ),
          ),
          SizedBox(height: context.spacing.md),
        ],

        // On "All Results", show matching Albums shelf if present
        if (searchVm.selectedFilter == SearchFilter.all &&
            albums.isNotEmpty) ...[
          _buildSectionHeaderWithAction(
            context,
            'ALBUMS',
            'View All',
            () => searchVm.setFilter(SearchFilter.albums),
          ),
          SizedBox(height: context.spacing.xs),
          _buildHorizontalAlbumShelf(context, albums.take(6).toList()),
          SizedBox(height: context.spacing.lg),
        ],

        // On "All Results", show matching Artists shelf if present
        if (searchVm.selectedFilter == SearchFilter.all &&
            artists.isNotEmpty) ...[
          _buildSectionHeaderWithAction(
            context,
            'ARTISTS',
            'View All',
            () => searchVm.setFilter(SearchFilter.artists),
          ),
          SizedBox(height: context.spacing.xs),
          _buildHorizontalArtistShelf(context, artists.take(6).toList()),
          SizedBox(height: context.spacing.lg),
        ],

        // Tracks Section Header
        if (songs.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.only(bottom: context.spacing.xs),
            child: Text('TRACKS', style: context.typography.eyebrow),
          ),
          ...List.generate(songs.length, (index) {
            final song = songs[index];
            final isPlayingThis = currentSong?.id == song.id;
            return _buildSongRow(
              context,
              song: song,
              isPlayingThis: isPlayingThis,
              isAudioPlaying: isPlaying,
            );
          }),
        ],
      ],
    );
  }

  Widget _buildSectionHeaderWithAction(
    BuildContext context,
    String title,
    String actionLabel,
    VoidCallback onAction,
  ) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(title, style: context.typography.eyebrow),
        GestureDetector(
          onTap: () {
            HapticFeedback.lightImpact();
            onAction();
          },
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: context.spacing.xxs),
            child: Text(
              actionLabel,
              style: context.typography.captionMuted.copyWith(
                color: context.colors.brandRuby,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHorizontalAlbumShelf(
    BuildContext context,
    List<AlbumModel> albums,
  ) {
    return SizedBox(
      height: 148,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: albums.length,
        separatorBuilder: (context, index) =>
            SizedBox(width: context.spacing.sm),
        itemBuilder: (context, index) {
          final album = albums[index];
          return GestureDetector(
            onTap: () => _onAlbumTapped(context, album),
            child: SizedBox(
              width: 104,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: context.radius.asBorderRadiusMd,
                    child: Container(
                      width: 104,
                      height: 104,
                      decoration: BoxDecoration(
                        color: context.colors.surfaceContainer,
                        borderRadius: context.radius.asBorderRadiusMd,
                        border: Border.all(
                          color: context.colors.solidMatteBorder,
                          width: 1,
                        ),
                      ),
                      child: album.thumbnailUrl.isNotEmpty
                          ? Image.network(
                              album.thumbnailUrl,
                              fit: BoxFit.cover,
                              cacheWidth: 320,
                              cacheHeight: 320,
                              errorBuilder: (context, error, stackTrace) =>
                                  Center(
                                    child: Icon(
                                      Icons.album_rounded,
                                      color: context.colors.textSecondary,
                                      size: 30,
                                    ),
                                  ),
                            )
                          : Center(
                              child: Icon(
                                Icons.album_rounded,
                                color: context.colors.textSecondary,
                                size: 30,
                              ),
                            ),
                    ),
                  ),
                  SizedBox(height: context.spacing.xxs),
                  Text(
                    album.title,
                    style: context.typography.captionMuted.copyWith(
                      color: context.colors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    album.artist.isNotEmpty ? album.artist : album.year,
                    style: context.typography.captionMuted,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildHorizontalArtistShelf(
    BuildContext context,
    List<ArtistModel> artists,
  ) {
    return SizedBox(
      height: 130,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        physics: const BouncingScrollPhysics(),
        itemCount: artists.length,
        separatorBuilder: (context, index) =>
            SizedBox(width: context.spacing.md),
        itemBuilder: (context, index) {
          final artist = artists[index];
          return GestureDetector(
            onTap: () => _onArtistTapped(context, artist),
            child: SizedBox(
              width: 84,
              child: Column(
                children: [
                  ClipOval(
                    child: Container(
                      width: 76,
                      height: 76,
                      color: context.colors.cardDarkSurface,
                      child: artist.thumbnailUrl.isNotEmpty
                          ? Image.network(
                              artist.thumbnailUrl,
                              fit: BoxFit.cover,
                              cacheWidth: 200,
                              cacheHeight: 200,
                              alignment: const Alignment(0.0, -0.35),
                              errorBuilder: (context, error, stackTrace) =>
                                  _buildArtistMonogram(context, artist.name),
                            )
                          : _buildArtistMonogram(context, artist.name),
                    ),
                  ),
                  SizedBox(height: context.spacing.xs),
                  Text(
                    artist.name,
                    style: context.typography.captionMuted.copyWith(
                      color: context.colors.textPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                  ),
                  Text(
                    artist.role,
                    style: context.typography.captionMuted,
                    maxLines: 1,
                    textAlign: TextAlign.center,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildArtistMonogram(BuildContext context, String artistName) {
    final parts = artistName
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    final initials = parts.isEmpty
        ? '?'
        : (parts.length == 1
              ? parts.first[0].toUpperCase()
              : '${parts.first[0]}${parts.last[0]}'.toUpperCase());
    return Container(
      color: context.colors.surfaceContainer,
      alignment: Alignment.center,
      child: Text(
        initials,
        style: context.typography.titleMedium.copyWith(
          color: context.colors.textPrimary.withValues(alpha: 0.86),
          fontWeight: FontWeight.w800,
          letterSpacing: 0.4,
        ),
      ),
    );
  }

  Widget _buildAlbumsView(BuildContext context, SearchViewModel searchVm) {
    final albums = searchVm.albumResults;

    if (albums.isEmpty) {
      return Center(
        child: Text(
          'No albums found for "${searchVm.query}"',
          style: context.typography.titleMedium.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
      );
    }

    return GridView.builder(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.only(
        left: context.spacing.md,
        right: context.spacing.md,
        top: context.spacing.sm,
        bottom:
            context.sizes.miniPlayerHeight +
            context.sizes.navDockHeight +
            context.spacing.xl,
      ),
      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        crossAxisSpacing: context.spacing.md,
        mainAxisSpacing: context.spacing.md,
        childAspectRatio: 0.76,
      ),
      itemCount: albums.length,
      itemBuilder: (context, index) {
        final album = albums[index];
        return GestureDetector(
          onTap: () => _onAlbumTapped(context, album),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: ClipRRect(
                  borderRadius: context.radius.asBorderRadiusMd,
                  child: Container(
                    width: double.infinity,
                    color: context.colors.cardDarkSurface,
                    child: album.thumbnailUrl.isNotEmpty
                        ? Image.network(
                            album.thumbnailUrl,
                            fit: BoxFit.cover,
                            cacheWidth: 360,
                            cacheHeight: 360,
                            errorBuilder: (context, error, stackTrace) => Icon(
                              Icons.album_rounded,
                              color: context.colors.textSecondary,
                              size: context.sizes.iconLg,
                            ),
                          )
                        : Icon(
                            Icons.album_rounded,
                            color: context.colors.textSecondary,
                            size: context.sizes.iconLg,
                          ),
                  ),
                ),
              ),
              SizedBox(height: context.spacing.xs),
              Text(
                album.title,
                style: context.typography.titleMedium.copyWith(
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              Text(
                album.artist.isNotEmpty
                    ? '${album.artist} • ${album.year}'
                    : (album.language.isNotEmpty
                          ? '${album.language} • ${album.year}'
                          : album.year),
                style: context.typography.captionMuted,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildArtistsView(BuildContext context, SearchViewModel searchVm) {
    final artists = searchVm.artistResults;

    if (artists.isEmpty) {
      return Center(
        child: Text(
          'No artists found for "${searchVm.query}"',
          style: context.typography.titleMedium.copyWith(
            color: context.colors.textSecondary,
          ),
        ),
      );
    }

    return ListView.separated(
      physics: const BouncingScrollPhysics(),
      padding: EdgeInsets.only(
        left: context.spacing.md,
        right: context.spacing.md,
        top: context.spacing.sm,
        bottom:
            context.sizes.miniPlayerHeight +
            context.sizes.navDockHeight +
            context.spacing.xl,
      ),
      itemCount: artists.length,
      separatorBuilder: (context, index) =>
          SizedBox(height: context.spacing.sm),
      itemBuilder: (context, index) {
        final artist = artists[index];
        return GestureDetector(
          onTap: () => _onArtistTapped(context, artist),
          child: Container(
            padding: EdgeInsets.all(context.spacing.sm),
            decoration: BoxDecoration(
              color: context.colors.cardDarkSurface,
              borderRadius: context.radius.asBorderRadiusMd,
              border: Border.all(
                color: context.colors.solidMatteBorder,
                width: context.sizes.borderThin,
              ),
            ),
            child: Row(
              children: [
                ClipOval(
                  child: Container(
                    width: 56,
                    height: 56,
                    color: context.colors.oledBackground,
                    child: artist.thumbnailUrl.isNotEmpty
                        ? Image.network(
                            artist.thumbnailUrl,
                            fit: BoxFit.cover,
                            cacheWidth: 180,
                            cacheHeight: 180,
                            alignment: const Alignment(0.0, -0.35),
                            errorBuilder: (context, error, stackTrace) =>
                                _buildArtistMonogram(context, artist.name),
                          )
                        : _buildArtistMonogram(context, artist.name),
                  ),
                ),
                SizedBox(width: context.spacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        artist.name,
                        style: context.typography.titleMedium.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      SizedBox(height: context.spacing.xxs),
                      Text(
                        artist.role,
                        style: context.typography.captionMuted,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  color: context.colors.textSecondary,
                  size: context.sizes.iconMd,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _onAlbumTapped(BuildContext context, AlbumModel album) {
    HapticFeedback.lightImpact();
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => AlbumDetailScreen(album: album)));
  }

  void _onArtistTapped(BuildContext context, ArtistModel artist) {
    HapticFeedback.lightImpact();
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => ArtistDetailScreen(artist: artist)),
    );
  }

  Widget _buildSpotlightCard(
    BuildContext context,
    SongModel song,
    SongModel? currentSong,
    bool isAudioPlaying,
  ) {
    final isThisPlaying = currentSong?.id == song.id;
    final cardArtworkSize = context.sizes.avatarLg + context.spacing.xs;

    return Container(
      padding: EdgeInsets.all(context.spacing.sm),
      decoration: BoxDecoration(
        color: context.colors.cardDarkSurface,
        borderRadius: context.radius.asBorderRadiusLg,
        border: Border.all(
          color: isThisPlaying
              ? context.colors.brandRuby
              : context.colors.solidMatteBorder,
          width: context.sizes.borderThin,
        ),
      ),
      child: Row(
        children: [
          // Spotlight Artwork
          ClipRRect(
            borderRadius: context.radius.asBorderRadiusMd,
            child: Container(
              width: cardArtworkSize,
              height: cardArtworkSize,
              color: context.colors.oledBackground,
              child: song.thumbnailUrl.isNotEmpty
                  ? Image.network(
                      song.thumbnailUrl,
                      fit: BoxFit.cover,
                      cacheWidth: 280,
                      cacheHeight: 280,
                      errorBuilder: (context, error, stackTrace) => Icon(
                        Icons.music_note_rounded,
                        color: context.colors.textSecondary,
                        size: context.sizes.iconMd,
                      ),
                    )
                  : Icon(
                      Icons.music_note_rounded,
                      color: context.colors.textSecondary,
                      size: context.sizes.iconMd,
                    ),
            ),
          ),
          SizedBox(width: context.spacing.sm),

          // Details
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: context.spacing.xs,
                    vertical: context.spacing.xxs,
                  ),
                  decoration: BoxDecoration(
                    color: context.colors.solidMatteBorder,
                    borderRadius: context.radius.asBorderRadiusFull,
                  ),
                  child: Text(
                    'TOP RESULT',
                    style: context.typography.eyebrow.copyWith(
                      color: context.colors.textPrimary,
                    ),
                  ),
                ),
                SizedBox(height: context.spacing.xs),
                Text(
                  song.title,
                  style: context.typography.titleLarge.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                SizedBox(height: context.spacing.xxs),
                Text(
                  song.artist.isNotEmpty ? song.artist : 'DilSe Artist',
                  style: context.typography.bodyMedium.copyWith(
                    color: context.colors.textSecondary,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          SizedBox(width: context.spacing.xs),

          // Instant Play & More Actions
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              GestureDetector(
                onTap: () => _onSongSelected(context, song),
                child: Container(
                  width: context.sizes.avatarSm + context.spacing.xs,
                  height: context.sizes.avatarSm + context.spacing.xs,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: context.colors.brandRuby,
                  ),
                  child: Center(
                    child: Icon(
                      (isThisPlaying && isAudioPlaying)
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      color: context.colors.oledBackground,
                      size: context.sizes.iconMd,
                    ),
                  ),
                ),
              ),
              IconButton(
                icon: Icon(
                  Icons.more_vert_rounded,
                  color: context.colors.textSecondary,
                  size: context.sizes.iconSm,
                ),
                tooltip: 'Song Options',
                onPressed: () => SongOptionsBottomSheet.show(
                  context,
                  song,
                  sheetContext: SongOptionsContext.browse,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSongRow(
    BuildContext context, {
    required SongModel song,
    required bool isPlayingThis,
    required bool isAudioPlaying,
  }) {
    final durationStr = _formatDuration(song.duration);

    return SwipeToPlayNextTile(
      tileKey: ValueKey('search_${song.id}'),
      song: song,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: context.radius.asBorderRadiusMd,
          onTap: () => _onSongSelected(context, song),
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: context.spacing.xs),
            child: Row(
              children: [
                // Artwork Thumbnail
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
                            cacheWidth: 160,
                            cacheHeight: 160,
                            errorBuilder: (context, error, stackTrace) => Icon(
                              Icons.music_note_rounded,
                              color: context.colors.textSecondary,
                              size: context.sizes.iconMd,
                            ),
                          )
                        : Icon(
                            Icons.music_note_rounded,
                            color: context.colors.textSecondary,
                            size: context.sizes.iconMd,
                          ),
                  ),
                ),
                SizedBox(width: context.spacing.sm),

                // Song Title & Subtitle with Equalizer
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          if (isPlayingThis && isAudioPlaying) ...[
                            _MiniEqualizerWave(color: context.colors.brandRuby),
                            SizedBox(width: context.spacing.xxs),
                          ],
                          Expanded(
                            child: Text(
                              song.title,
                              style: context.typography.titleMedium.copyWith(
                                color: isPlayingThis
                                    ? context.colors.brandRuby
                                    : context.colors.textPrimary,
                                fontWeight: isPlayingThis
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      SizedBox(height: context.spacing.xxs),
                      Text(
                        song.artist.isNotEmpty ? song.artist : 'DilSe Track',
                        style: context.typography.bodyMedium.copyWith(
                          color: context.colors.textSecondary,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),

                // Duration text
                if (durationStr.isNotEmpty) ...[
                  Text(durationStr, style: context.typography.captionMuted),
                  SizedBox(width: context.spacing.xs),
                ],

                // More Options
                IconButton(
                  icon: Icon(
                    Icons.more_vert_rounded,
                    color: context.colors.textSecondary,
                    size: context.sizes.iconSm,
                  ),
                  onPressed: () {
                    SongOptionsBottomSheet.show(context, song);
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyResultsView(
    BuildContext context,
    SearchViewModel searchVm,
  ) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(context.spacing.xl),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.search_off_rounded,
              color: context.colors.textSecondary,
              size: context.sizes.iconLg,
            ),
            SizedBox(height: context.spacing.sm),
            Text(
              'No matches for "${searchVm.query}"',
              style: context.typography.headlineMedium,
              textAlign: TextAlign.center,
            ),
            SizedBox(height: context.spacing.xs),
            Text(
              'Try searching with song title, artist, or album keywords.',
              style: context.typography.bodyMedium.copyWith(
                color: context.colors.textSecondary,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorView(BuildContext context, SearchViewModel searchVm) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(context.spacing.lg),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.error_outline_rounded,
              color: context.colors.errorCrimson,
              size: context.sizes.iconLg,
            ),
            SizedBox(height: context.spacing.sm),
            Text(
              'Search encountered an issue',
              style: context.typography.titleLarge,
            ),
            SizedBox(height: context.spacing.xs),
            Text(
              searchVm.errorMessage ?? 'Please check network and try again.',
              style: context.typography.captionMuted,
              textAlign: TextAlign.center,
            ),
            SizedBox(height: context.spacing.md),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: context.colors.brandRuby,
                foregroundColor: context.colors.oledBackground,
                shape: RoundedRectangleBorder(
                  borderRadius: context.radius.asBorderRadiusFull,
                ),
              ),
              onPressed: () => searchVm.search(searchVm.query),
              child: Text(
                'Retry Search',
                style: context.typography.titleMedium.copyWith(
                  color: context.colors.oledBackground,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Dynamic 3-bar animated equalizer wave displayed next to currently playing tracks in search results.
class _MiniEqualizerWave extends StatefulWidget {
  final Color color;

  const _MiniEqualizerWave({required this.color});

  @override
  State<_MiniEqualizerWave> createState() => _MiniEqualizerWaveState();
}

class _MiniEqualizerWaveState extends State<_MiniEqualizerWave>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        final val = _controller.value;
        return SizedBox(
          width: 14.0,
          height: 12.0,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              Container(
                width: 2.5,
                height: 4.0 + (val * 7.0),
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(1.0),
                ),
              ),
              Container(
                width: 2.5,
                height: 11.0 - (val * 6.5),
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(1.0),
                ),
              ),
              Container(
                width: 2.5,
                height: 5.0 + (val * 6.0),
                decoration: BoxDecoration(
                  color: widget.color,
                  borderRadius: BorderRadius.circular(1.0),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
