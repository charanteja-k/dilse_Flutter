import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../data/models/song_model.dart';

class PlaylistEnrichmentTray extends StatefulWidget {
  final String playlistId;
  final Function(dynamic song) onAddTrack;
  final Future<List<dynamic>> Function(String query) onSearch;

  const PlaylistEnrichmentTray({
    super.key,
    required this.playlistId,
    required this.onAddTrack,
    required this.onSearch,
  });

  @override
  State<PlaylistEnrichmentTray> createState() => _PlaylistEnrichmentTrayState();
}

class _PlaylistEnrichmentTrayState extends State<PlaylistEnrichmentTray> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounceTimer;
  List<dynamic> _searchResults = [];
  bool _isLoading = false;
  final Set<String> _addedSongIds = {};

  void _onSearchChanged(String query) {
    _debounceTimer?.cancel();
    if (query.trim().isEmpty) {
      setState(() {
        _searchResults = [];
        _isLoading = false;
      });
      return;
    }

    _debounceTimer = Timer(const Duration(milliseconds: 300), () async {
      setState(() => _isLoading = true);
      try {
        final results = await widget.onSearch(query.trim());
        if (mounted) {
          setState(() {
            _searchResults = results;
            _isLoading = false;
          });
        }
      } catch (_) {
        if (mounted) setState(() => _isLoading = false);
      }
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _debounceTimer?.cancel();
    super.dispose();
  }

  String _getSongId(dynamic song) {
    if (song is SongModel) return song.id;
    try {
      return (song.id ?? song.title ?? '').toString();
    } catch (_) {
      return song.toString();
    }
  }

  String _getSongTitle(dynamic song) {
    if (song is SongModel) return song.title;
    try {
      return (song.title ?? 'Unknown Track').toString();
    } catch (_) {
      return 'Unknown Track';
    }
  }

  String _getSongArtist(dynamic song) {
    if (song is SongModel) return song.artist;
    try {
      return (song.artist ?? 'Unknown Artist').toString();
    } catch (_) {
      return 'Unknown Artist';
    }
  }

  String? _getSongImage(dynamic song) {
    if (song is SongModel) return song.thumbnailUrl;
    try {
      return song.image?.toString() ?? song.thumbnailUrl?.toString();
    } catch (_) {
      return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF161618),
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
        border: Border(top: BorderSide(color: Color(0xFF2E2E32), width: 1)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.playlist_add_rounded,
                color: Color(0xFF1DB954),
                size: 20,
              ),
              const SizedBox(width: 8),
              const Text(
                'Enrich Playlist',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 14,
                  letterSpacing: -0.2,
                ),
              ),
              const Spacer(),
              if (_isLoading)
                const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation(Color(0xFF94A3B8)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          // Matte Search Field
          TextField(
            controller: _searchController,
            onChanged: _onSearchChanged,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Search songs or artists to add directly...',
              hintStyle: const TextStyle(
                color: Color(0xFF71717A),
                fontSize: 13,
              ),
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: Color(0xFF71717A),
                size: 18,
              ),
              filled: true,
              fillColor: const Color(0xFF1F1F23),
              contentPadding: const EdgeInsets.symmetric(
                vertical: 8,
                horizontal: 12,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFF2E2E32)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFF2E2E32)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFF1DB954)),
              ),
            ),
          ),
          if (_searchResults.isNotEmpty) ...[
            const SizedBox(height: 10),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 220),
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: _searchResults.length,
                separatorBuilder: (_, _) =>
                    const Divider(color: Color(0xFF242428), height: 1),
                itemBuilder: (context, index) {
                  final song = _searchResults[index];
                  final songId = _getSongId(song);
                  final isAdded = _addedSongIds.contains(songId);
                  final imageUrl = _getSongImage(song);

                  return ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    leading: ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: Container(
                        width: 36,
                        height: 36,
                        color: const Color(0xFF27272A),
                        child: imageUrl != null && imageUrl.isNotEmpty
                            ? Image.network(imageUrl, fit: BoxFit.cover)
                            : const Icon(
                                Icons.music_note,
                                color: Colors.white54,
                                size: 18,
                              ),
                      ),
                    ),
                    title: Text(
                      _getSongTitle(song),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      _getSongArtist(song),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xFF94A3B8),
                        fontSize: 11,
                      ),
                    ),
                    trailing: IconButton(
                      icon: Icon(
                        isAdded
                            ? Icons.check_circle_rounded
                            : Icons.add_circle_outline_rounded,
                        color: isAdded
                            ? const Color(0xFF1DB954)
                            : Colors.white70,
                        size: 20,
                      ),
                      onPressed: isAdded
                          ? null
                          : () {
                              HapticFeedback.lightImpact();
                              setState(() => _addedSongIds.add(songId));
                              widget.onAddTrack(song);
                            },
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }
}
