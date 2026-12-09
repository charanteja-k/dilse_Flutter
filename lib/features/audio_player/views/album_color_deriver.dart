import 'dart:async';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../../data/models/song_model.dart';

/// Represents an extracted 2-tone artwork palette for Apple-style atmospheric player backdrops.
class AlbumPalette {
  final Color primary;
  final Color secondary;
  final bool isExtracted;

  const AlbumPalette({
    required this.primary,
    required this.secondary,
    this.isExtracted = false,
  });

  /// Returns Dark Mode (deep atmospheric low-luminance) or Light Mode (airy pastel frost)
  /// backdrop colors tuned so monochrome white/black foreground typography stays crisp.
  ({Color top, Color middle, Color bottom}) resolveAdaptiveBackdrop({
    required Brightness brightness,
    required Color baseBackground,
    required Color baseSurface,
  }) {
    if (!isExtracted) {
      return (top: baseSurface, middle: baseBackground, bottom: baseBackground);
    }

    final pHsl = HSLColor.fromColor(primary);
    final sHsl = HSLColor.fromColor(secondary);

    if (brightness == Brightness.dark) {
      final deepTop = pHsl
          .withSaturation((pHsl.saturation * 0.85).clamp(0.18, 0.72))
          .withLightness(0.18)
          .toColor();
      final deepMid = sHsl
          .withSaturation((sHsl.saturation * 0.75).clamp(0.12, 0.58))
          .withLightness(0.10)
          .toColor();
      return (
        top: Color.alphaBlend(deepTop.withAlpha(220), baseBackground),
        middle: Color.alphaBlend(deepMid.withAlpha(185), baseBackground),
        bottom: baseBackground,
      );
    } else {
      // Apple Music Light Mode: subtle frosted tint at top melting cleanly into pure #FFFFFF
      final softTop = pHsl
          .withSaturation((pHsl.saturation * 0.65).clamp(0.12, 0.52))
          .withLightness(0.89)
          .toColor();
      final softMid = sHsl
          .withSaturation((sHsl.saturation * 0.50).clamp(0.08, 0.40))
          .withLightness(0.95)
          .toColor();
      return (
        top: Color.alphaBlend(softTop.withAlpha(190), baseBackground),
        middle: Color.alphaBlend(softMid.withAlpha(140), baseBackground),
        bottom: baseBackground,
      );
    }
  }
}

/// Asynchronous pixel-sampling artwork color extractor cached by thumbnail URL.
/// Extracts real dominant & secondary colors directly from album artwork (AGENTS.md Invariant 4 §3).
class AlbumColorDeriver {
  static final Map<String, AlbumPalette> _cache = {};

  static const AlbumPalette _neutralFallback = AlbumPalette(
    primary: Color(0xFF1A1A1E),
    secondary: Color(0xFF101012),
    isExtracted: false,
  );

  /// Synchronous cache lookup returning an instant neutral fallback until pixels decode.
  static AlbumPalette getCachedOrFallback(SongModel? song) {
    if (song == null || song.thumbnailUrl.trim().isEmpty) {
      return _neutralFallback;
    }
    return _cache[song.thumbnailUrl] ?? _neutralFallback;
  }

  /// Extracts real dominant and secondary tones from [song.thumbnailUrl] by downscaling
  /// to 16x16 in memory and bucketing pixel hues cleanly.
  static Future<AlbumPalette> extractFromArtwork(SongModel? song) async {
    if (song == null || song.thumbnailUrl.trim().isEmpty) {
      return _neutralFallback;
    }
    final url = song.thumbnailUrl.trim();
    if (_cache.containsKey(url)) {
      return _cache[url]!;
    }

    try {
      final provider = ResizeImage(NetworkImage(url), width: 16, height: 16);
      final uiImage = await _resolveUiImage(
        provider,
      ).timeout(const Duration(seconds: 4));
      final byteData = await uiImage.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      uiImage.dispose();

      if (byteData == null) return _neutralFallback;

      final bytes = byteData.buffer.asUint8List();
      final buckets = <int, _ColorBucket>{};

      for (int i = 0; i + 3 < bytes.length; i += 4) {
        final r = bytes[i];
        final g = bytes[i + 1];
        final b = bytes[i + 2];
        final a = bytes[i + 3];
        if (a < 180) continue;

        final color = Color.fromARGB(255, r, g, b);
        final hsl = HSLColor.fromColor(color);

        // Quantize RGB into 16x16x16 buckets while weighting colorful pixels higher
        final bucketKey = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
        final weight = (hsl.lightness > 0.08 && hsl.lightness < 0.92)
            ? (1.0 + (hsl.saturation * 2.5))
            : 0.25;

        final existing = buckets[bucketKey];
        if (existing == null) {
          buckets[bucketKey] = _ColorBucket(
            r.toDouble(),
            g.toDouble(),
            b.toDouble(),
            weight,
            1,
          );
        } else {
          existing.rSum += r;
          existing.gSum += g;
          existing.bSum += b;
          existing.weight += weight;
          existing.count++;
        }
      }

      if (buckets.isEmpty) return _neutralFallback;

      final sorted = buckets.values.toList()
        ..sort((a, b) => b.weight.compareTo(a.weight));

      final primary = sorted.first.averageColor;
      Color secondary = primary;
      final primaryHue = HSLColor.fromColor(primary).hue;

      for (final b in sorted.skip(1)) {
        final cand = b.averageColor;
        final hueDiff = (HSLColor.fromColor(cand).hue - primaryHue).abs();
        if (hueDiff > 22 && hueDiff < 338) {
          secondary = cand;
          break;
        }
      }
      if (secondary == primary && sorted.length > 1) {
        secondary = sorted[1].averageColor;
      }

      final palette = AlbumPalette(
        primary: primary,
        secondary: secondary,
        isExtracted: true,
      );
      _cache[url] = palette;
      return palette;
    } catch (_) {
      return _neutralFallback;
    }
  }

  static Future<ui.Image> _resolveUiImage(ImageProvider provider) {
    final completer = Completer<ui.Image>();
    final stream = provider.resolve(
      const ImageConfiguration(size: Size(16, 16)),
    );
    late ImageStreamListener listener;
    listener = ImageStreamListener(
      (ImageInfo info, bool _) {
        stream.removeListener(listener);
        if (!completer.isCompleted) {
          completer.complete(info.image);
        }
      },
      onError: (Object error, StackTrace? stackTrace) {
        stream.removeListener(listener);
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      },
    );
    stream.addListener(listener);
    return completer.future;
  }

  static void clearCache() {
    _cache.clear();
  }
}

class _ColorBucket {
  double rSum;
  double gSum;
  double bSum;
  double weight;
  int count;

  _ColorBucket(this.rSum, this.gSum, this.bSum, this.weight, this.count);

  Color get averageColor => Color.fromARGB(
    255,
    (rSum / count).round().clamp(0, 255),
    (gSum / count).round().clamp(0, 255),
    (bSum / count).round().clamp(0, 255),
  );
}
