import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../../data/models/artist_model.dart';
import '../../../data/models/taste_profile_model.dart';
import '../../../data/repositories/audio_repository.dart';
import '../../../data/repositories/home_catalog_repository.dart';
import '../../home/viewmodels/home_viewmodel.dart';

enum TasteAffinity { neutral, liked, loved, hidden }

/// ViewModel orchestrating the 4-step login Taste Onboarding experience:
/// 1) City & Music Languages, 2) Blended Genres (tap / double-tap / long-press),
/// 3) Blended Artists with diligent live 500x500 portraits + "More Artists",
/// and 4) Quick Vibe calibration.
class TasteOnboardingViewModel extends ChangeNotifier {
  final HomeCatalogRepository? homeCatalogRepository;
  final AudioRepository? audioRepository;

  int _currentStep = 0;
  static const int totalSteps = 4;

  String? _selectedCityId;
  final List<String> _selectedLanguages = [];
  final Map<String, TasteAffinity> _genreAffinity = {};
  final Map<String, TasteAffinity> _artistAffinity = {};
  final Set<String> _selectedVibes = {};

  final Map<String, String> _portraitCache = {};
  final Set<String> _resolvedPortraitNames = {};
  int _artistVisibleCount = 16;
  bool _isLoadingArtists = false;
  bool _isSaving = false;
  bool _isDisposed = false;

  TasteOnboardingViewModel({
    this.homeCatalogRepository,
    this.audioRepository,
    String? initialCityId,
    List<String> initialLanguages = const [],
  }) {
    _selectedCityId = initialCityId;
    for (final lang in initialLanguages) {
      final clean = lang.trim().toLowerCase();
      if (clean.isNotEmpty && !_selectedLanguages.contains(clean)) {
        _selectedLanguages.add(clean);
      }
    }
    if (_selectedLanguages.isEmpty) {
      _selectedLanguages.addAll(const ['telugu', 'hindi']);
    }
  }

  int get currentStep => _currentStep;
  String? get selectedCityId => _selectedCityId;
  List<String> get selectedLanguages => List.unmodifiable(_selectedLanguages);
  bool get isLoadingArtists => _isLoadingArtists;
  bool get isSaving => _isSaving;
  Set<String> get selectedVibes => Set.unmodifiable(_selectedVibes);

  List<TasteGenreOption> get visibleGenres => TasteCatalog.genres
      .where((g) => _genreAffinity[g.id] != TasteAffinity.hidden)
      .toList(growable: false);

  TasteAffinity affinityForGenre(String id) =>
      _genreAffinity[id] ?? TasteAffinity.neutral;

  TasteAffinity affinityForArtist(String name) =>
      _artistAffinity[name] ?? TasteAffinity.neutral;

  String portraitUrlFor(String artistName) => _portraitCache[artistName] ?? '';

  /// Ranked artist seeds ordered by language & genre relevance for the user's selections.
  List<TasteArtistSeed> get rankedArtistPool {
    final activeLangs = _selectedLanguages.toSet();
    final lovedG = _genreAffinity.entries
        .where((e) => e.value == TasteAffinity.loved)
        .map((e) => e.key)
        .toSet();
    final likedG = _genreAffinity.entries
        .where((e) => e.value == TasteAffinity.liked)
        .map((e) => e.key)
        .toSet();

    final scored = TasteCatalog.artists.map((artist) {
      var score = 0;
      for (final lang in artist.languages) {
        if (_selectedLanguages.isNotEmpty && lang == _selectedLanguages.first) {
          score += 6;
        } else if (activeLangs.contains(lang)) {
          score += 3;
        }
      }
      for (final g in artist.genreIds) {
        if (lovedG.contains(g)) score += 4;
        if (likedG.contains(g)) score += 2;
      }
      // Prioritize artists already selected so they never jump out of view
      final st = _artistAffinity[artist.name];
      if (st == TasteAffinity.loved) score += 10;
      if (st == TasteAffinity.liked) score += 8;
      return (artist: artist, score: score);
    }).toList()..sort((a, b) => b.score.compareTo(a.score));

    return scored.map((e) => e.artist).toList(growable: false);
  }

  List<TasteArtistSeed> get visibleArtists =>
      rankedArtistPool.take(_artistVisibleCount).toList(growable: false);

  bool get hasMoreArtists => _artistVisibleCount < rankedArtistPool.length;

  int get totalSelectedSignals {
    final gCount = _genreAffinity.values
        .where((v) => v == TasteAffinity.liked || v == TasteAffinity.loved)
        .length;
    final aCount = _artistAffinity.values
        .where((v) => v == TasteAffinity.liked || v == TasteAffinity.loved)
        .length;
    return _selectedLanguages.length + gCount + aCount + _selectedVibes.length;
  }

  bool get canAdvanceCurrentStep {
    switch (_currentStep) {
      case 0:
        return _selectedLanguages.isNotEmpty;
      case 1:
        return _genreAffinity.values.any(
          (v) => v == TasteAffinity.liked || v == TasteAffinity.loved,
        );
      case 2:
        return _artistAffinity.values.any(
          (v) => v == TasteAffinity.liked || v == TasteAffinity.loved,
        );
      default:
        return true;
    }
  }

  void selectCity(MusicCityOption city) {
    _selectedCityId = city.id;
    _selectedLanguages
      ..clear()
      ..addAll(city.languages);
    _safeNotify();
    unawaited(resolveVisibleArtistPortraits());
  }

  void toggleLanguage(String languageId) {
    final clean = languageId.trim().toLowerCase();
    if (clean.isEmpty) return;
    if (_selectedLanguages.contains(clean)) {
      if (_selectedLanguages.length > 1) {
        _selectedLanguages.remove(clean);
      }
    } else {
      _selectedLanguages.add(clean);
    }
    _safeNotify();
    unawaited(resolveVisibleArtistPortraits());
  }

  void tapGenre(String genreId) {
    final current = affinityForGenre(genreId);
    if (current == TasteAffinity.neutral || current == TasteAffinity.hidden) {
      _genreAffinity[genreId] = TasteAffinity.liked;
    } else if (current == TasteAffinity.liked) {
      _genreAffinity[genreId] = TasteAffinity.loved;
    } else {
      _genreAffinity[genreId] = TasteAffinity.neutral;
    }
    _safeNotify();
  }

  void loveGenre(String genreId) {
    final current = affinityForGenre(genreId);
    _genreAffinity[genreId] = current == TasteAffinity.loved
        ? TasteAffinity.neutral
        : TasteAffinity.loved;
    _safeNotify();
  }

  void hideGenre(String genreId) {
    _genreAffinity[genreId] = TasteAffinity.hidden;
    _safeNotify();
  }

  void tapArtist(String artistName) {
    final current = affinityForArtist(artistName);
    if (current == TasteAffinity.neutral) {
      _artistAffinity[artistName] = TasteAffinity.liked;
    } else if (current == TasteAffinity.liked) {
      _artistAffinity[artistName] = TasteAffinity.loved;
    } else {
      _artistAffinity[artistName] = TasteAffinity.neutral;
    }
    _safeNotify();
  }

  void loveArtist(String artistName) {
    final current = affinityForArtist(artistName);
    _artistAffinity[artistName] = current == TasteAffinity.loved
        ? TasteAffinity.neutral
        : TasteAffinity.loved;
    _safeNotify();
  }

  void toggleVibe(String vibeId) {
    if (_selectedVibes.contains(vibeId)) {
      _selectedVibes.remove(vibeId);
    } else {
      _selectedVibes.add(vibeId);
    }
    _safeNotify();
  }

  Future<void> loadMoreArtists() async {
    if (!hasMoreArtists) return;
    _artistVisibleCount = (_artistVisibleCount + 12).clamp(
      0,
      rankedArtistPool.length,
    );
    _safeNotify();
    await resolveVisibleArtistPortraits();
  }

  /// Resolves hi-res 500x500 portraits for visible artists via [HomeCatalogRepository]
  /// (falling back to [AudioRepository.searchArtists]) without blocking UI interaction.
  Future<void> resolveVisibleArtistPortraits() async {
    final pending = visibleArtists
        .map((a) => a.name)
        .where((n) => !_resolvedPortraitNames.contains(n))
        .toList();
    if (pending.isEmpty) return;

    _resolvedPortraitNames.addAll(pending);
    _isLoadingArtists = true;
    _safeNotify();

    try {
      if (homeCatalogRepository != null) {
        final profiles = await homeCatalogRepository!
            .fetchArtistProfiles(pending, limit: pending.length)
            .catchError((_) => const <ArtistModel>[]);
        for (final p in profiles) {
          final url = HomeViewModel.upgradeThumbnailUrl(p.thumbnailUrl);
          if (url.isNotEmpty) {
            // Match back carefully to requested artist name
            final matchName = pending.firstWhere(
              (seed) =>
                  p.name.toLowerCase().contains(seed.toLowerCase()) ||
                  seed.toLowerCase().contains(p.name.toLowerCase()),
              orElse: () => p.name,
            );
            _portraitCache[matchName] = url;
          }
        }
      }

      if (audioRepository != null) {
        final missing = pending
            .where((n) => (_portraitCache[n] ?? '').isEmpty)
            .toList();
        if (missing.isNotEmpty) {
          final results = await Future.wait(
            missing.map(
              (name) => audioRepository!
                  .searchArtists(name, limit: 1)
                  .catchError((_) => const <ArtistModel>[]),
            ),
          );
          for (var i = 0; i < missing.length; i++) {
            final list = results[i];
            if (list.isNotEmpty) {
              final url = HomeViewModel.upgradeThumbnailUrl(
                list.first.thumbnailUrl,
              );
              if (url.isNotEmpty) {
                _portraitCache[missing[i]] = url;
              }
            }
          }
        }
      }
    } finally {
      _isLoadingArtists = false;
      _safeNotify();
    }
  }

  void nextStep() {
    if (_currentStep < totalSteps - 1) {
      _currentStep++;
      _safeNotify();
      if (_currentStep == 2) {
        unawaited(resolveVisibleArtistPortraits());
      }
    }
  }

  void previousStep() {
    if (_currentStep > 0) {
      _currentStep--;
      _safeNotify();
    }
  }

  void setSaving(bool value) {
    _isSaving = value;
    _safeNotify();
  }

  TasteProfile buildProfile() {
    return TasteProfile(
      cityId: _selectedCityId,
      languages: List<String>.from(_selectedLanguages),
      lovedGenres: _genreAffinity.entries
          .where((e) => e.value == TasteAffinity.loved)
          .map((e) => e.key)
          .toList(),
      likedGenres: _genreAffinity.entries
          .where((e) => e.value == TasteAffinity.liked)
          .map((e) => e.key)
          .toList(),
      dislikedGenres: _genreAffinity.entries
          .where((e) => e.value == TasteAffinity.hidden)
          .map((e) => e.key)
          .toList(),
      lovedArtists: _artistAffinity.entries
          .where((e) => e.value == TasteAffinity.loved)
          .map((e) => e.key)
          .toList(),
      likedArtists: _artistAffinity.entries
          .where((e) => e.value == TasteAffinity.liked)
          .map((e) => e.key)
          .toList(),
      preferredVibes: _selectedVibes.toList(),
      completedAtMs: DateTime.now().millisecondsSinceEpoch,
    );
  }

  void _safeNotify() {
    if (!_isDisposed) notifyListeners();
  }

  @override
  void dispose() {
    _isDisposed = true;
    super.dispose();
  }
}
