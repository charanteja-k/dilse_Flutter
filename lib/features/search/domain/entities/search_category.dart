import 'package:flutter/material.dart';

/// Immutable curated editorial category for Search Browse discovery.
@immutable
class SearchCategory {
  final String id;
  final String title;
  final String subtitle;
  final String query;
  final int accentColorValue;
  final IconData icon;
  final String thumbnailUrl;

  const SearchCategory({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.query,
    required this.accentColorValue,
    required this.icon,
    this.thumbnailUrl = '',
  });

  Color get accentColor => Color(accentColorValue);

  SearchCategory copyWith({String? thumbnailUrl}) {
    return SearchCategory(
      id: id,
      title: title,
      subtitle: subtitle,
      query: query,
      accentColorValue: accentColorValue,
      icon: icon,
      thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
    );
  }

  /// 16 curated multi-language & mood categories adhering strictly to Rule #9
  /// Matte palette (no neon/AI purples).
  static const List<SearchCategory> curatedCategories = [
    SearchCategory(
      id: 'bollywood',
      title: 'Bollywood Hits',
      subtitle: 'Top Trending & Classics',
      query: 'Bollywood Top Hits 2026',
      accentColorValue: 0xFFE13300,
      icon: Icons.whatshot_rounded,
    ),
    SearchCategory(
      id: 'telugu',
      title: 'Telugu Beats',
      subtitle: 'Groove, Melodies & Mass',
      query: 'Telugu Top Songs',
      accentColorValue: 0xFFB06239,
      icon: Icons.music_note_rounded,
    ),
    SearchCategory(
      id: 'pop_global',
      title: 'Pop & Global',
      subtitle: 'Chartbusters & Hits',
      query: 'Global Pop Hits',
      accentColorValue: 0xFF27856A,
      icon: Icons.public_rounded,
    ),
    SearchCategory(
      id: 'punjabi',
      title: 'Punjabi Hits',
      subtitle: 'Bhangra, Dhol & Bass',
      query: 'Punjabi Top Hits',
      accentColorValue: 0xFF5B5F7A,
      icon: Icons.speaker_group_rounded,
    ),
    SearchCategory(
      id: 'lofi',
      title: 'Lo-Fi & Chill',
      subtitle: 'Focus, Relax & Study',
      query: 'Lofi Chill Beats',
      accentColorValue: 0xFF477D95,
      icon: Icons.bedtime_rounded,
    ),
    SearchCategory(
      id: 'workout',
      title: 'Workout Energy',
      subtitle: 'High BPM & Motivation',
      query: 'Workout Music Beats',
      accentColorValue: 0xFFE91429,
      icon: Icons.bolt_rounded,
    ),
    SearchCategory(
      id: 'romance',
      title: 'Romance & Love',
      subtitle: 'Soulful & Melodies',
      query: 'Romantic Hindi Songs',
      accentColorValue: 0xFF8C1932,
      icon: Icons.favorite_rounded,
    ),
    SearchCategory(
      id: 'hip_hop',
      title: 'Hip-Hop & Rap',
      subtitle: 'Bars, Trap & 808s',
      query: 'Hip Hop Hits',
      accentColorValue: 0xFFBA5D07,
      icon: Icons.mic_external_on_rounded,
    ),
    SearchCategory(
      id: 'party',
      title: 'Party & Dance',
      subtitle: 'Club Nights & EDM',
      query: 'Party Dance Club Hits',
      accentColorValue: 0xFFBD6B52,
      icon: Icons.celebration_rounded,
    ),
    SearchCategory(
      id: 'indie',
      title: 'Indie & Acoustic',
      subtitle: 'Raw, Unplugged & Vibe',
      query: 'Indian Indie Acoustic Songs',
      accentColorValue: 0xFF608108,
      icon: Icons.audiotrack_rounded,
    ),
    SearchCategory(
      id: 'tamil',
      title: 'Tamil Hits',
      subtitle: 'Kollywood & Folk Melodies',
      query: 'Tamil Top Hits',
      accentColorValue: 0xFFD16A1E,
      icon: Icons.music_note_rounded,
    ),
    SearchCategory(
      id: 'malayalam',
      title: 'Malayalam',
      subtitle: 'Soulful Melodies & Cinema',
      query: 'Malayalam Top Songs',
      accentColorValue: 0xFF186048,
      icon: Icons.nature_people_rounded,
    ),
    SearchCategory(
      id: 'devotional',
      title: 'Devotional',
      subtitle: 'Spiritual & Bhakti',
      query: 'Devotional Songs',
      accentColorValue: 0xFFA87452,
      icon: Icons.spa_rounded,
    ),
    SearchCategory(
      id: 'ghazals',
      title: 'Ghazals & Sufi',
      subtitle: 'Timeless Poetry',
      query: 'Ghazals Sufi Songs',
      accentColorValue: 0xFF50505A,
      icon: Icons.menu_book_rounded,
    ),
    SearchCategory(
      id: 'rock_metal',
      title: 'Rock & Metal',
      subtitle: 'Riffs & Anthems',
      query: 'Rock Metal Hits',
      accentColorValue: 0xFFB0283B,
      icon: Icons.electric_bolt_rounded,
    ),
    SearchCategory(
      id: 'sleep',
      title: 'Sleep & Relax',
      subtitle: 'Ambient & Calm',
      query: 'Sleep Ambient Relax',
      accentColorValue: 0xFF1E3264,
      icon: Icons.nightlight_round,
    ),
  ];
}
