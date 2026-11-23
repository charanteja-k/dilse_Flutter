import 'dart:math' as math;

class EqualizerBandConfig {
  final int index;
  final int centerFrequencyHz;
  final double gainDb; // Range: -12.0 to +12.0 dB

  const EqualizerBandConfig({
    required this.index,
    required this.centerFrequencyHz,
    required this.gainDb,
  });

  EqualizerBandConfig copyWith({double? gainDb}) {
    return EqualizerBandConfig(
      index: index,
      centerFrequencyHz: centerFrequencyHz,
      gainDb: gainDb ?? this.gainDb,
    );
  }
}

class AudiophileDspService {
  static const double safetyMarginDb = 1.5; // -1.5 dBFS intersample protection
  static const double maxBoostAllowedDb = 12.0;
  static const double maxCutAllowedDb = -15.0;

  /// Default 5-band audiophile profile
  static List<EqualizerBandConfig> get defaultBands => const [
    EqualizerBandConfig(
      index: 0,
      centerFrequencyHz: 60,
      gainDb: 0.0,
    ), // Sub-bass
    EqualizerBandConfig(
      index: 1,
      centerFrequencyHz: 230,
      gainDb: 0.0,
    ), // Bass / Warmth
    EqualizerBandConfig(
      index: 2,
      centerFrequencyHz: 910,
      gainDb: 0.0,
    ), // Midrange
    EqualizerBandConfig(
      index: 3,
      centerFrequencyHz: 3600,
      gainDb: 0.0,
    ), // Presence
    EqualizerBandConfig(
      index: 4,
      centerFrequencyHz: 14000,
      gainDb: 0.0,
    ), // Treble / Air
  ];

  /// Computes the required digital preamp reduction to prevent intersample clipping.
  ///
  /// Formula: PreampGain = -(max(0, maxBandBoost)) - 1.5 dBFS
  double calculatePreampHeadroomDb(List<EqualizerBandConfig> bands) {
    if (bands.isEmpty) return 0.0;

    double maxGain = 0.0;
    for (final band in bands) {
      if (band.gainDb > maxGain) {
        maxGain = band.gainDb;
      }
    }

    if (maxGain <= 0.0) {
      return 0.0; // No boost applied; 0 dB attenuation needed
    }

    // Apply negative compensation equal to peak boost + 1.5 dB safety factor
    return -(maxGain + safetyMarginDb);
  }

  /// Normalizes band gains into millibels (mB) required by native Android Equalizer
  Map<int, int> computeNativeBandMillibels(
    List<EqualizerBandConfig> bands, {
    required int nativeMinMillibels, // usually -1500 mB
    required int nativeMaxMillibels, // usually +1500 mB
  }) {
    final Map<int, int> result = {};

    for (final band in bands) {
      // Clamp to safety boundaries
      final clampedDb = band.gainDb.clamp(maxCutAllowedDb, maxBoostAllowedDb);
      // Convert dB to millibels (1 dB = 100 mB)
      final rawMb = (clampedDb * 100.0).round();
      final clampedMb = rawMb.clamp(nativeMinMillibels, nativeMaxMillibels);
      result[band.index] = clampedMb;
    }

    return result;
  }

  /// Calculates logarithmic audio volume curve: y = (10^(x) - 1) / 9
  double calculateLogarithmicVolume(double linearSliderValue) {
    final clamped = linearSliderValue.clamp(0.0, 1.0);
    if (clamped == 0.0) return 0.0;
    return (math.pow(10, clamped) - 1.0) / 9.0;
  }
}
