import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/widgets/dilse_notification.dart';
import '../../../data/models/song_model.dart';
import '../../downloads/viewmodels/downloads_viewmodel.dart';
import '../../library/viewmodels/library_viewmodel.dart';
import '../../search/views/album_detail_screen.dart';
import '../../search/views/artist_detail_screen.dart';
import '../viewmodels/audio_player_viewmodel.dart';
import '../viewmodels/song_actions_viewmodel.dart';

/// Identifies which screen triggered the contextual More options sheet so the
/// exact requested set of actions is shown without clutter.
enum SongOptionsContext {
  /// Now-Playing screen: Add to Playlist, Visit Album, Visit Artist, Download.
  player,

  /// Search results, Home carousels, and Library/Detail tracklists:
  /// Play, Play Next, Add to Queue, Add to Playlist, Visit Album, Visit Artist, Download.
  browse,

  /// Queue row: Play Next, Add to Playlist, Visit Album, Visit Artist, Download, Remove from Queue.
  queue,
}

enum _SheetStep { actions, addToPlaylist, pickArtist }

/// Apple-minimalist monochrome track action sheet with smooth animated transitions
/// between primary track actions, inline playlist creation/selection, and multi-artist picker.
/// Strictly adheres to AGENTS.md Invariants 1-4.
class SongOptionsBottomSheet extends StatefulWidget {
  final SongModel song;
  final SongOptionsContext sheetContext;
  final int? queueIndex;

  const SongOptionsBottomSheet({
    super.key,
    required this.song,
    this.sheetContext = SongOptionsContext.browse,
    this.queueIndex,
  });

  static Future<void> show(
    BuildContext context,
    SongModel song, {
    SongOptionsContext sheetContext = SongOptionsContext.browse,
    int? queueIndex,
  }) {
    HapticFeedback.lightImpact();
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      sheetAnimationStyle: const AnimationStyle(
        duration: Duration(milliseconds: 280),
        reverseDuration: Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      ),
      builder: (_) => SongOptionsBottomSheet(
        song: song,
        sheetContext: sheetContext,
        queueIndex: queueIndex,
      ),
    );
  }

  @override
  State<SongOptionsBottomSheet> createState() => _SongOptionsBottomSheetState();
}

class _SongOptionsBottomSheetState extends State<SongOptionsBottomSheet> {
  _SheetStep _step = _SheetStep.actions;
  bool _showNewPlaylistInput = false;
  bool _isCreatingPlaylist = false;
  late final TextEditingController _playlistNameController;

  @override
  void initState() {
    super.initState();
    _playlistNameController = TextEditingController();
  }

  @override
  void dispose() {
    _playlistNameController.dispose();
    super.dispose();
  }

  String _formatDuration(Duration d) {
    if (d <= Duration.zero) return '';
    final minutes = d.inMinutes.remainder(60);
    final seconds = (d.inSeconds.remainder(60)).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  Future<void> _handleVisitAlbum(BuildContext context) async {
    final actionsVm = context.read<SongActionsViewModel?>();
    if (actionsVm == null) return;
    final navigator = Navigator.of(context);
    final album = await actionsVm.resolveAlbumForSong(widget.song);
    if (!context.mounted) return;
    if (album == null) {
      DilSeNotification.info(
        context,
        'Album not found',
        subtitle: widget.song.album,
      );
      return;
    }
    navigator.pop();
    navigator.push(
      MaterialPageRoute(builder: (_) => AlbumDetailScreen(album: album)),
    );
  }

  Future<void> _handleVisitArtistName(
    BuildContext context,
    String artistName,
  ) async {
    final actionsVm = context.read<SongActionsViewModel?>();
    if (actionsVm == null) return;
    final navigator = Navigator.of(context);
    final artist = await actionsVm.resolveArtistByName(artistName);
    if (!context.mounted) return;
    if (artist == null) {
      DilSeNotification.info(
        context,
        'Artist profile unavailable',
        subtitle: artistName,
      );
      return;
    }
    navigator.pop();
    navigator.push(
      MaterialPageRoute(builder: (_) => ArtistDetailScreen(artist: artist)),
    );
  }

  Future<void> _handleDownload(BuildContext context) async {
    final downloadsVm = context.read<DownloadsViewModel?>();
    if (downloadsVm == null) return;
    final result = await downloadsVm.downloadSong(widget.song);
    if (!context.mounted) return;
    if (result.success) {
      DilSeNotification.success(context, result.message);
    } else {
      DilSeNotification.info(context, result.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final spacing = context.spacing;
    final radius = context.radius;
    final sizes = context.sizes;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        padding: EdgeInsets.only(top: spacing.sm, bottom: spacing.xl),
        decoration: BoxDecoration(
          color: colors.oledBackground,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(radius.sheet),
          ),
          border: Border.all(
            color: colors.solidMatteBorder,
            width: sizes.borderThin,
          ),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: SafeArea(
            top: false,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Drag handle pill
                  Container(
                    width: sizes.avatarMd,
                    height: spacing.xs,
                    decoration: BoxDecoration(
                      color: colors.textSecondary.withAlpha(90),
                      borderRadius: radius.asBorderRadiusFull,
                    ),
                  ),
                  SizedBox(height: spacing.md),

                  // Track Header
                  _buildHeader(context),
                  SizedBox(height: spacing.sm),
                  Divider(
                    color: colors.solidMatteBorder,
                    height: sizes.borderThin,
                  ),

                  // Smooth animated sub-sheet step switcher
                  AnimatedSize(
                    duration: const Duration(milliseconds: 240),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 220),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, anim) {
                        return FadeTransition(
                          opacity: anim,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: const Offset(0, 0.06),
                              end: Offset.zero,
                            ).animate(anim),
                            child: child,
                          ),
                        );
                      },
                      child: _buildStepBody(context),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final song = widget.song;
    final colors = context.colors;
    final spacing = context.spacing;
    final sizes = context.sizes;
    final typography = context.typography;
    final durStr = _formatDuration(song.duration);
    final albumSub = durStr.isNotEmpty ? '${song.album} • $durStr' : song.album;

    return Padding(
      padding: EdgeInsets.symmetric(horizontal: spacing.md),
      child: Row(
        children: [
          ClipRRect(
            borderRadius: context.radius.asBorderRadiusMd,
            child: Container(
              width: sizes.avatarMd + spacing.sm,
              height: sizes.avatarMd + spacing.sm,
              color: colors.cardDarkSurface,
              child: song.thumbnailUrl.isNotEmpty
                  ? Image.network(
                      song.thumbnailUrl,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => Icon(
                        Icons.music_note_rounded,
                        color: colors.textSecondary,
                        size: sizes.iconMd,
                      ),
                    )
                  : Icon(
                      Icons.music_note_rounded,
                      color: colors.textSecondary,
                      size: sizes.iconMd,
                    ),
            ),
          ),
          SizedBox(width: spacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  song.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: typography.titleLarge,
                ),
                SizedBox(height: spacing.xxs),
                Text(
                  song.artist,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: typography.bodyMedium,
                ),
                if (albumSub.trim().isNotEmpty) ...[
                  SizedBox(height: spacing.xxs),
                  Text(
                    albumSub,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.captionMuted,
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepBody(BuildContext context) {
    switch (_step) {
      case _SheetStep.actions:
        return _buildActionsList(context);
      case _SheetStep.addToPlaylist:
        return _buildPlaylistPicker(context);
      case _SheetStep.pickArtist:
        return _buildArtistPicker(context);
    }
  }

  Widget _buildActionsList(BuildContext context) {
    final player = context.watch<AudioPlayerViewModel?>();
    final downloadsVm = context.watch<DownloadsViewModel?>();
    final actionsVm = context.watch<SongActionsViewModel?>();

    final song = widget.song;
    final ctx = widget.sheetContext;
    final showAlbum =
        actionsVm?.hasAlbumTarget(song) ??
        (song.album.trim().isNotEmpty &&
            song.album.trim().toLowerCase() != 'dilse' &&
            song.album.trim().toLowerCase() != 'dilse vault');
    final artists =
        actionsVm?.extractArtistNames(song) ??
        (song.artist.trim().isNotEmpty ? [song.artist.trim()] : const []);
    final isDownloaded = downloadsVm?.isSongDownloaded(song) ?? false;
    final isDownloading = downloadsVm?.isDownloading(song.id) ?? false;
    final isResolvingAlbum = actionsVm?.isResolvingAlbum ?? false;
    final isResolvingArtist = actionsVm?.isResolvingArtist ?? false;

    final isLiveRadio = player?.isLiveRadioMode ?? false;
    final isCurrentQueueRow =
        widget.queueIndex != null &&
        player != null &&
        widget.queueIndex == player.currentIndex;

    return Column(
      key: const ValueKey('sheet_actions'),
      mainAxisSize: MainAxisSize.min,
      children: [
        if (ctx == SongOptionsContext.browse)
          _ActionRow(
            icon: Icons.play_arrow_rounded,
            label: 'Play',
            onTap: () {
              HapticFeedback.lightImpact();
              Navigator.of(context).pop();
              player?.playSong(song);
            },
          ),
        if ((ctx == SongOptionsContext.browse ||
                (ctx == SongOptionsContext.queue && !isCurrentQueueRow)) &&
            !isLiveRadio)
          _ActionRow(
            icon: Icons.playlist_play_rounded,
            label: 'Play Next',
            onTap: () async {
              HapticFeedback.lightImpact();
              final nav = Navigator.of(context);
              final ok = await player?.playNext(song) ?? false;
              if (!context.mounted) return;
              nav.pop();
              if (ok) {
                DilSeNotification.info(
                  context,
                  'Playing next',
                  subtitle: song.title,
                );
              }
            },
          ),
        if (ctx == SongOptionsContext.browse && !isLiveRadio)
          _ActionRow(
            icon: Icons.queue_music_rounded,
            label: 'Add to Queue',
            onTap: () async {
              HapticFeedback.lightImpact();
              final nav = Navigator.of(context);
              final ok = await player?.addToQueue(song) ?? false;
              if (!context.mounted) return;
              nav.pop();
              if (ok) {
                DilSeNotification.info(
                  context,
                  'Added to queue',
                  subtitle: song.title,
                );
              }
            },
          ),
        _ActionRow(
          icon: Icons.playlist_add_rounded,
          label: 'Add to Playlist',
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: context.colors.textSecondary,
            size: context.sizes.iconSm,
          ),
          onTap: () {
            HapticFeedback.lightImpact();
            setState(() {
              _step = _SheetStep.addToPlaylist;
              _showNewPlaylistInput = false;
            });
          },
        ),
        if (showAlbum)
          _ActionRow(
            icon: Icons.album_rounded,
            label: 'Visit Album',
            subtitle: song.album,
            isBusy: isResolvingAlbum,
            onTap: isResolvingAlbum
                ? null
                : () {
                    HapticFeedback.lightImpact();
                    _handleVisitAlbum(context);
                  },
          ),
        if (artists.length == 1)
          _ActionRow(
            icon: Icons.person_rounded,
            label: 'Visit Artist',
            subtitle: artists.first,
            isBusy: isResolvingArtist,
            onTap: isResolvingArtist
                ? null
                : () {
                    HapticFeedback.lightImpact();
                    _handleVisitArtistName(context, artists.first);
                  },
          )
        else if (artists.length > 1)
          Padding(
            padding: EdgeInsets.fromLTRB(
              context.spacing.md,
              context.spacing.xs,
              context.spacing.md,
              context.spacing.sm,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.person_rounded,
                      color: context.colors.textPrimary,
                      size: context.sizes.iconMd,
                    ),
                    SizedBox(width: context.spacing.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Visit Artist',
                            style: context.typography.titleMedium.copyWith(
                              color: context.colors.textPrimary,
                            ),
                          ),
                          Text(
                            'Tap any artist for their solo discography',
                            style: context.typography.captionMuted,
                          ),
                        ],
                      ),
                    ),
                    if (isResolvingArtist)
                      SizedBox(
                        width: context.sizes.iconSm,
                        height: context.sizes.iconSm,
                        child: CircularProgressIndicator(
                          strokeWidth: context.spacing.xxs,
                          color: context.colors.textPrimary,
                        ),
                      ),
                  ],
                ),
                SizedBox(height: context.spacing.xs),
                Padding(
                  padding: EdgeInsets.only(
                    left: context.sizes.iconMd + context.spacing.md,
                  ),
                  child: Wrap(
                    spacing: context.spacing.xs,
                    runSpacing: context.spacing.xs,
                    children: artists
                        .map(
                          (name) => GestureDetector(
                            onTap: isResolvingArtist
                                ? null
                                : () {
                                    HapticFeedback.lightImpact();
                                    _handleVisitArtistName(context, name);
                                  },
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: context.spacing.sm,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                color: context.colors.surfaceContainer,
                                borderRadius: context.radius.asBorderRadiusFull,
                                border: Border.all(
                                  color: context.colors.solidMatteBorder,
                                  width: 1,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.mic_external_on_rounded,
                                    size: 13,
                                    color: context.colors.textSecondary,
                                  ),
                                  const SizedBox(width: 5),
                                  Text(
                                    name,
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
                        )
                        .toList(),
                  ),
                ),
              ],
            ),
          ),
        _ActionRow(
          icon: isDownloaded
              ? Icons.download_done_rounded
              : Icons.download_rounded,
          label: isDownloading
              ? 'Downloading...'
              : (isDownloaded ? 'Downloaded Offline' : 'Download'),
          isBusy: isDownloading,
          onTap: isDownloading
              ? null
              : () {
                  HapticFeedback.lightImpact();
                  _handleDownload(context);
                },
        ),
        if (ctx == SongOptionsContext.queue &&
            widget.queueIndex != null &&
            !isLiveRadio)
          _ActionRow(
            icon: Icons.remove_circle_outline_rounded,
            label: 'Remove from Queue',
            isDestructive: true,
            onTap: () {
              HapticFeedback.lightImpact();
              player?.removeQueueTrack(widget.queueIndex!);
              Navigator.of(context).pop();
            },
          ),
      ],
    );
  }

  Widget _buildPlaylistPicker(BuildContext context) {
    final libraryVm = context.watch<LibraryViewModel?>();
    final playlists = libraryVm?.playlists ?? const [];
    final colors = context.colors;
    final spacing = context.spacing;
    final sizes = context.sizes;
    final radius = context.radius;
    final typography = context.typography;

    return Column(
      key: const ValueKey('sheet_playlists'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: spacing.sm,
            vertical: spacing.xs,
          ),
          child: Row(
            children: [
              IconButton(
                icon: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: colors.textPrimary,
                  size: sizes.iconSm,
                ),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  setState(() => _step = _SheetStep.actions);
                },
              ),
              Expanded(
                child: Text('Add to Playlist', style: typography.titleLarge),
              ),
              TextButton.icon(
                onPressed: () {
                  HapticFeedback.lightImpact();
                  setState(
                    () => _showNewPlaylistInput = !_showNewPlaylistInput,
                  );
                },
                icon: Icon(
                  _showNewPlaylistInput
                      ? Icons.close_rounded
                      : Icons.add_rounded,
                  color: colors.textPrimary,
                  size: sizes.iconSm,
                ),
                label: Text(
                  _showNewPlaylistInput ? 'Cancel' : 'New',
                  style: typography.titleMedium.copyWith(
                    color: colors.textPrimary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (_showNewPlaylistInput)
          Padding(
            padding: EdgeInsets.fromLTRB(
              spacing.md,
              spacing.xs,
              spacing.md,
              spacing.sm,
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _playlistNameController,
                    autofocus: true,
                    maxLength: 120,
                    buildCounter:
                        (
                          _, {
                          required currentLength,
                          required isFocused,
                          maxLength,
                        }) => null,
                    style: typography.bodyLarge.copyWith(
                      color: colors.textPrimary,
                    ),
                    decoration: InputDecoration(
                      hintText: 'Playlist name...',
                      hintStyle: typography.bodyMedium.copyWith(
                        color: colors.textSecondary,
                      ),
                      filled: true,
                      fillColor: colors.cardDarkSurface,
                      isDense: true,
                      contentPadding: EdgeInsets.symmetric(
                        horizontal: spacing.md,
                        vertical: spacing.sm,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: radius.asBorderRadiusMd,
                        borderSide: BorderSide(
                          color: colors.solidMatteBorder,
                          width: sizes.borderThin,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: radius.asBorderRadiusMd,
                        borderSide: BorderSide(
                          color: colors.solidMatteBorder,
                          width: sizes.borderThin,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: radius.asBorderRadiusMd,
                        borderSide: BorderSide(
                          color: colors.textPrimary,
                          width: sizes.borderThin,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(width: spacing.sm),
                ElevatedButton(
                  onPressed: _isCreatingPlaylist || libraryVm == null
                      ? null
                      : () async {
                          final name = _playlistNameController.text.trim();
                          if (name.isEmpty) return;
                          setState(() => _isCreatingPlaylist = true);
                          final created = await libraryVm
                              .createPlaylistWithSongs(name, [widget.song]);
                          if (!context.mounted) return;
                          setState(() => _isCreatingPlaylist = false);
                          if (created != null) {
                            Navigator.of(context).pop();
                            DilSeNotification.success(
                              context,
                              'Added to ${created.title}',
                              subtitle: widget.song.title,
                            );
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: colors.textPrimary,
                    foregroundColor: colors.oledBackground,
                    elevation: 0,
                    padding: EdgeInsets.symmetric(
                      horizontal: spacing.md,
                      vertical: spacing.sm,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: radius.asBorderRadiusMd,
                    ),
                  ),
                  child: Text(
                    'Create',
                    style: typography.titleMedium.copyWith(
                      color: colors.oledBackground,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (playlists.isEmpty && !_showNewPlaylistInput)
          Padding(
            padding: spacing.insetsLg,
            child: Text(
              'No playlists yet — tap "+ New" above to create one.',
              style: typography.bodyMedium,
              textAlign: TextAlign.center,
            ),
          )
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: sizes.heroCardHeight * 1.45),
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: playlists.length,
              itemBuilder: (context, idx) {
                final pl = playlists[idx];
                final alreadyIn = pl.songs.any((s) => s.id == widget.song.id);
                return ListTile(
                  leading: Icon(
                    alreadyIn
                        ? Icons.check_circle_rounded
                        : Icons.queue_music_rounded,
                    color: alreadyIn
                        ? colors.textPrimary
                        : colors.textSecondary,
                    size: sizes.iconMd,
                  ),
                  title: Text(pl.title, style: typography.titleMedium),
                  subtitle: Text(
                    '${pl.songs.length} tracks',
                    style: typography.captionMuted,
                  ),
                  onTap: libraryVm == null
                      ? null
                      : () async {
                          HapticFeedback.lightImpact();
                          await libraryVm.addSongToPlaylist(pl.id, widget.song);
                          if (!context.mounted) return;
                          Navigator.of(context).pop();
                          DilSeNotification.success(
                            context,
                            alreadyIn
                                ? 'Already in ${pl.title}'
                                : 'Added to ${pl.title}',
                            subtitle: widget.song.title,
                          );
                        },
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildArtistPicker(BuildContext context) {
    final actionsVm = context.watch<SongActionsViewModel?>();
    final artists = actionsVm?.extractArtistNames(widget.song) ?? const [];
    final isResolving = actionsVm?.isResolvingArtist ?? false;

    return Column(
      key: const ValueKey('sheet_artists'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: context.spacing.sm,
            vertical: context.spacing.xs,
          ),
          child: Row(
            children: [
              IconButton(
                icon: Icon(
                  Icons.arrow_back_ios_new_rounded,
                  color: context.colors.textPrimary,
                  size: context.sizes.iconSm,
                ),
                onPressed: () {
                  HapticFeedback.lightImpact();
                  setState(() => _step = _SheetStep.actions);
                },
              ),
              Expanded(
                child: Text(
                  'Choose Artist',
                  style: context.typography.titleLarge,
                ),
              ),
            ],
          ),
        ),
        ...artists.map(
          (name) => _ActionRow(
            icon: Icons.person_rounded,
            label: name,
            isBusy: isResolving,
            onTap: isResolving
                ? null
                : () {
                    HapticFeedback.lightImpact();
                    _handleVisitArtistName(context, name);
                  },
          ),
        ),
      ],
    );
  }
}

class _ActionRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String? subtitle;
  final Widget? trailing;
  final bool isBusy;
  final bool isDestructive;
  final VoidCallback? onTap;

  const _ActionRow({
    required this.icon,
    required this.label,
    this.subtitle,
    this.trailing,
    this.isBusy = false,
    this.isDestructive = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final tint = isDestructive ? colors.errorCrimson : colors.textPrimary;

    return ListTile(
      leading: isBusy
          ? SizedBox(
              width: context.sizes.iconMd,
              height: context.sizes.iconMd,
              child: CircularProgressIndicator(
                strokeWidth: context.spacing.xxs,
                color: colors.textPrimary,
              ),
            )
          : Icon(icon, color: tint, size: context.sizes.iconMd),
      title: Text(
        label,
        style: context.typography.titleMedium.copyWith(color: tint),
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.typography.captionMuted,
            )
          : null,
      trailing: trailing,
      onTap: onTap,
    );
  }
}
