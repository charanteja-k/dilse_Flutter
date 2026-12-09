import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/extensions/context_extensions.dart';
import '../viewmodels/audio_player_viewmodel.dart';

/// Dual-mode monochrome track scrubber supporting:
/// - [ScrubberStyle.applePill]: Minimalist expanding capsule track (Apple Music / iOS style)
/// - [ScrubberStyle.waveform]: Deterministic 48-bar acoustic peaks
/// Strictly adheres to AGENTS.md Invariants 2, 3, and 4 (tokenized Dark & Light monochrome parity).
class WaveformScrubber extends StatefulWidget {
  final Duration position;
  final Duration duration;
  final String songId;
  final ScrubberStyle style;
  final ValueChanged<Duration> onSeek;
  final bool showTimestamps;
  final double? height;
  final bool isLiveRadio;

  const WaveformScrubber({
    super.key,
    required this.position,
    required this.duration,
    required this.songId,
    required this.onSeek,
    this.style = ScrubberStyle.applePill,
    this.showTimestamps = true,
    this.height,
    this.isLiveRadio = false,
  });

  @override
  State<WaveformScrubber> createState() => _WaveformScrubberState();
}

class _WaveformScrubberState extends State<WaveformScrubber> {
  double? _dragProgress;
  bool _isDragging = false;
  bool _showRemainingCountdown = true;
  late List<double> _waveformHeights;

  @override
  void initState() {
    super.initState();
    _generateWaveform();
  }

  @override
  void didUpdateWidget(covariant WaveformScrubber oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.songId != widget.songId) {
      _generateWaveform();
    }
  }

  void _generateWaveform() {
    final seed = widget.songId.hashCode;
    final random = math.Random(seed);
    const int count = 48;
    _waveformHeights = List.generate(count, (i) {
      final envelope = math.sin((i / count) * math.pi);
      final noise = 0.25 + (random.nextDouble() * 0.75);
      return (0.2 + (envelope * noise * 0.8)).clamp(0.18, 1.0);
    });
  }

  String _formatDuration(Duration? duration) {
    if (duration == null) return '0:00';
    final nonNegative = duration.isNegative ? Duration.zero : duration;
    final hours = nonNegative.inHours;
    final minutes = nonNegative.inMinutes.remainder(60);
    final seconds = (nonNegative.inSeconds.remainder(
      60,
    )).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
    }
    return '$minutes:$seconds';
  }

  void _handleSeek(double localDx, double width) {
    if (widget.duration.inMilliseconds <= 0 || width <= 0) return;
    final progress = (localDx / width).clamp(0.0, 1.0);
    setState(() {
      _dragProgress = progress;
    });
  }

  void _commitSeek() {
    if (_dragProgress != null && widget.duration.inMilliseconds > 0) {
      final seekMs = (_dragProgress! * widget.duration.inMilliseconds).round();
      widget.onSeek(Duration(milliseconds: seekMs));
      HapticFeedback.selectionClick();
    }
    setState(() {
      _isDragging = false;
      _dragProgress = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final totalMs = widget.duration.inMilliseconds;
    final bool hasValidDuration = totalMs > 0;
    final currentMs = widget.position.inMilliseconds;
    final liveProgress = hasValidDuration
        ? (currentMs / totalMs).clamp(0.0, 1.0)
        : 0.0;
    final activeProgress = hasValidDuration
        ? (_dragProgress ?? liveProgress)
        : 0.0;

    final displayPosition = _dragProgress != null && hasValidDuration
        ? Duration(milliseconds: (_dragProgress! * totalMs).round())
        : widget.position;
    final remaining = hasValidDuration && widget.duration > displayPosition
        ? widget.duration - displayPosition
        : Duration.zero;

    final activeColor = context.colors.textPrimary;
    final inactiveColor = context.colors.textSecondary.withAlpha(72);
    final hitHeight = widget.height ?? context.sizes.playerScrubberHeight;

    final scrubberTrack = LayoutBuilder(
      builder: (context, constraints) {
        final trackWidth = constraints.maxWidth;

        if (widget.isLiveRadio) {
          return IgnorePointer(
            child: SizedBox(
              height: hitHeight,
              width: trackWidth,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  _ApplePillBar(
                    width: trackWidth,
                    progress: activeProgress,
                    isDragging: false,
                    thinHeight: context.sizes.playerProgressTrackThin,
                    activeHeight: context.sizes.playerProgressTrackActive,
                    activeColor: activeColor,
                    inactiveColor: inactiveColor,
                    pillRadius: context.radius.asBorderRadiusFull,
                  ),
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.spacing.sm,
                      vertical: context.spacing.xxs,
                    ),
                    decoration: BoxDecoration(
                      color: context.colors.oledBackground,
                      borderRadius: context.radius.asBorderRadiusFull,
                      border: Border.all(
                        color: context.colors.solidMatteBorder,
                        width: context.sizes.borderThin,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: context.sizes.badgeDotSize,
                          height: context.sizes.badgeDotSize,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: context.colors.textPrimary,
                          ),
                        ),
                        SizedBox(width: context.spacing.xs),
                        Text(
                          'LIVE',
                          style: context.typography.eyebrow.copyWith(
                            color: context.colors.textPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: hasValidDuration
              ? (details) {
                  _isDragging = true;
                  _handleSeek(details.localPosition.dx, trackWidth);
                  HapticFeedback.lightImpact();
                }
              : null,
          onHorizontalDragUpdate: hasValidDuration
              ? (details) => _handleSeek(details.localPosition.dx, trackWidth)
              : null,
          onHorizontalDragEnd: hasValidDuration ? (_) => _commitSeek() : null,
          onHorizontalDragCancel: () {
            setState(() {
              _isDragging = false;
              _dragProgress = null;
            });
          },
          onTapDown: hasValidDuration
              ? (details) {
                  _handleSeek(details.localPosition.dx, trackWidth);
                  _commitSeek();
                }
              : null,
          child: SizedBox(
            height: hitHeight,
            width: trackWidth,
            child: widget.style == ScrubberStyle.applePill
                ? Center(
                    child: _ApplePillBar(
                      width: trackWidth,
                      progress: activeProgress,
                      isDragging: _isDragging,
                      thinHeight: context.sizes.playerProgressTrackThin,
                      activeHeight: context.sizes.playerProgressTrackActive,
                      activeColor: activeColor,
                      inactiveColor: inactiveColor,
                      pillRadius: context.radius.asBorderRadiusFull,
                    ),
                  )
                : Center(
                    child: CustomPaint(
                      size: Size(trackWidth, hitHeight * 0.88),
                      painter: _WaveformPainter(
                        waveform: _waveformHeights,
                        progress: activeProgress,
                        isDragging: _isDragging,
                        playedColor: activeColor,
                        unplayedColor: inactiveColor,
                      ),
                    ),
                  ),
          ),
        );
      },
    );

    if (!widget.showTimestamps) {
      return scrubberTrack;
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        scrubberTrack,
        SizedBox(height: context.spacing.xxs),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              _formatDuration(displayPosition),
              style: context.typography.captionMuted.copyWith(
                color: _isDragging
                    ? context.colors.textPrimary
                    : context.colors.textSecondary,
                fontWeight: _isDragging ? FontWeight.w700 : FontWeight.w500,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() {
                  _showRemainingCountdown = !_showRemainingCountdown;
                });
              },
              child: Text(
                hasValidDuration
                    ? (_showRemainingCountdown
                          ? '-${_formatDuration(remaining)}'
                          : _formatDuration(widget.duration))
                    : '--:--',
                style: context.typography.captionMuted.copyWith(
                  color: _isDragging
                      ? context.colors.textPrimary
                      : context.colors.textSecondary,
                  fontWeight: _isDragging ? FontWeight.w700 : FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _ApplePillBar extends StatelessWidget {
  final double width;
  final double progress;
  final bool isDragging;
  final double thinHeight;
  final double activeHeight;
  final Color activeColor;
  final Color inactiveColor;
  final BorderRadius pillRadius;

  const _ApplePillBar({
    required this.width,
    required this.progress,
    required this.isDragging,
    required this.thinHeight,
    required this.activeHeight,
    required this.activeColor,
    required this.inactiveColor,
    required this.pillRadius,
  });

  @override
  Widget build(BuildContext context) {
    final barHeight = isDragging ? activeHeight : thinHeight;
    final filledWidth = (width * progress).clamp(0.0, width);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 160),
      curve: Curves.easeOutCubic,
      width: width,
      height: barHeight,
      decoration: BoxDecoration(color: inactiveColor, borderRadius: pillRadius),
      child: Align(
        alignment: Alignment.centerLeft,
        child: Container(
          width: filledWidth,
          height: barHeight,
          decoration: BoxDecoration(
            color: activeColor,
            borderRadius: pillRadius,
          ),
        ),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  final List<double> waveform;
  final double progress;
  final bool isDragging;
  final Color playedColor;
  final Color unplayedColor;

  _WaveformPainter({
    required this.waveform,
    required this.progress,
    required this.isDragging,
    required this.playedColor,
    required this.unplayedColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (waveform.isEmpty) return;

    final barCount = waveform.length;
    const barSpacing = 2.4;
    final totalSpacing = (barCount - 1) * barSpacing;
    final barWidth = (size.width - totalSpacing) / barCount;
    final maxHeight = size.height * 0.84;

    final playedPaint = Paint()
      ..color = playedColor
      ..style = PaintingStyle.fill;

    final unplayedPaint = Paint()
      ..color = unplayedColor
      ..style = PaintingStyle.fill;

    for (int i = 0; i < barCount; i++) {
      final barX = i * (barWidth + barSpacing);
      final barHeight = (waveform[i] * maxHeight).clamp(4.0, maxHeight);
      final barY = (size.height - barHeight) / 2;

      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(barX, barY, barWidth, barHeight),
        Radius.circular(barWidth / 2),
      );

      final barProgress = (i + 0.5) / barCount;
      canvas.drawRRect(
        rect,
        barProgress <= progress ? playedPaint : unplayedPaint,
      );
    }

    if (isDragging) {
      final headX = (progress * size.width).clamp(0.0, size.width);
      canvas.drawCircle(
        Offset(headX, size.height / 2),
        5.0,
        Paint()..color = playedColor,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _WaveformPainter oldDelegate) {
    return oldDelegate.progress != progress ||
        oldDelegate.isDragging != isDragging ||
        oldDelegate.playedColor != playedColor ||
        oldDelegate.unplayedColor != unplayedColor;
  }
}
