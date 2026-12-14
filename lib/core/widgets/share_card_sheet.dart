import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../extensions/context_extensions.dart';
import 'dilse_logo.dart';
import 'dilse_notification.dart';

/// Matte Obsidian share sheet supporting both Track Attribution cards and
/// Multi-Line Lyric Quote cards with clipboard copy + native PNG snapshot export.
class ShareCardModal extends StatefulWidget {
  final String title;
  final String artist;
  final String album;
  final String artworkUrl;
  final String trackId;
  final List<String> quoteLines;

  const ShareCardModal({
    super.key,
    required this.title,
    required this.artist,
    this.album = '',
    this.artworkUrl = '',
    this.trackId = '',
    this.quoteLines = const [],
  });

  static Future<void> show(
    BuildContext context, {
    required String title,
    required String artist,
    String album = '',
    String artworkUrl = '',
    String trackId = '',
    List<String> quoteLines = const [],
  }) {
    HapticFeedback.lightImpact();
    return showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => ShareCardModal(
        title: title,
        artist: artist,
        album: album,
        artworkUrl: artworkUrl,
        trackId: trackId,
        quoteLines: quoteLines,
      ),
    );
  }

  @override
  State<ShareCardModal> createState() => _ShareCardModalState();
}

class _ShareCardModalState extends State<ShareCardModal> {
  final GlobalKey _cardBoundaryKey = GlobalKey();
  bool _isSavingPng = false;

  String get _formattedShareText {
    final buffer = StringBuffer();
    if (widget.quoteLines.isNotEmpty) {
      buffer.writeln('"${widget.quoteLines.join('\n')}"');
      buffer.writeln();
    }
    buffer.write('${widget.title} — ${widget.artist}');
    if (widget.album.trim().isNotEmpty &&
        widget.album.trim().toLowerCase() != 'dilse') {
      buffer.write(' (${widget.album.trim()})');
    }
    if (widget.trackId.trim().isNotEmpty) {
      buffer.write('\ndilse://track/${widget.trackId.trim()}');
    }
    return buffer.toString();
  }

  Future<void> _copyText(BuildContext context) async {
    HapticFeedback.mediumImpact();
    await Clipboard.setData(ClipboardData(text: _formattedShareText));
    if (!context.mounted) return;
    Navigator.of(context).pop();
    DilSeNotification.success(
      context,
      widget.quoteLines.isNotEmpty ? 'Lyric Quote Copied' : 'Track Link Copied',
      subtitle: '${widget.title} • ${widget.artist}',
    );
  }

  Future<void> _saveCardPng(BuildContext context) async {
    if (kIsWeb) {
      await _copyText(context);
      return;
    }
    if (_isSavingPng) return;
    setState(() => _isSavingPng = true);
    try {
      final renderObj = _cardBoundaryKey.currentContext?.findRenderObject();
      if (renderObj is! RenderRepaintBoundary) {
        await _copyText(context);
        return;
      }
      final image = await renderObj.toImage(pixelRatio: 3.0);
      final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (byteData == null) return;

      final dir = await getApplicationDocumentsDirectory();
      final cardsDir = Directory('${dir.path}/dilse_cards');
      if (!await cardsDir.exists()) {
        await cardsDir.create(recursive: true);
      }
      final safeTitle = widget.title
          .replaceAll(RegExp(r'[^a-zA-Z0-9_-]+'), '_')
          .replaceAll(RegExp(r'^_+|_+$'), '');
      final stamp = DateTime.now().millisecondsSinceEpoch;
      final prefix = widget.quoteLines.isNotEmpty ? 'quote' : 'track';
      final file = File(
        '${cardsDir.path}/${prefix}_${safeTitle.isEmpty ? 'dilse' : safeTitle}_$stamp.png',
      );
      await file.writeAsBytes(byteData.buffer.asUint8List(), flush: true);
      await Clipboard.setData(ClipboardData(text: _formattedShareText));

      if (!context.mounted) return;
      Navigator.of(context).pop();
      DilSeNotification.success(
        context,
        'Card Saved & Copied',
        subtitle: file.path,
      );
    } catch (_) {
      if (context.mounted) {
        setState(() => _isSavingPng = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final spacing = context.spacing;
    final radius = context.radius;
    final sizes = context.sizes;
    final typography = context.typography;
    final isQuote = widget.quoteLines.isNotEmpty;

    return Container(
      margin: EdgeInsets.fromLTRB(spacing.sm, 0, spacing.sm, spacing.md),
      padding: EdgeInsets.all(spacing.md),
      decoration: BoxDecoration(
        color: colors.oledBackground,
        borderRadius: radius.asBorderRadiusSheet,
        border: Border.all(
          color: colors.solidMatteBorder,
          width: sizes.borderThin,
        ),
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: sizes.avatarMd,
              height: spacing.xs,
              decoration: BoxDecoration(
                color: colors.textSecondary.withAlpha(90),
                borderRadius: radius.asBorderRadiusFull,
              ),
            ),
            SizedBox(height: spacing.md),
            Text(
              isQuote ? 'Share Lyric Card' : 'Share Song',
              style: typography.titleLarge.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            SizedBox(height: spacing.md),
            RepaintBoundary(
              key: _cardBoundaryKey,
              child: Container(
                width: double.infinity,
                padding: EdgeInsets.all(spacing.lg),
                decoration: BoxDecoration(
                  color: colors.cardDarkSurface,
                  borderRadius: radius.asBorderRadiusLg,
                  border: Border.all(
                    color: colors.solidMatteBorder,
                    width: sizes.borderThin,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        ClipRRect(
                          borderRadius: radius.asBorderRadiusMd,
                          child: Container(
                            width: sizes.avatarMd,
                            height: sizes.avatarMd,
                            color: colors.oledBackground,
                            child: widget.artworkUrl.isNotEmpty
                                ? Image.network(
                                    widget.artworkUrl,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) => Icon(
                                      Icons.music_note_rounded,
                                      color: colors.textSecondary,
                                    ),
                                  )
                                : Icon(
                                    Icons.music_note_rounded,
                                    color: colors.textSecondary,
                                  ),
                          ),
                        ),
                        SizedBox(width: spacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: typography.titleLarge.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              SizedBox(height: spacing.xxs),
                              Text(
                                widget.artist,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: typography.bodyMedium.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    if (isQuote) ...[
                      SizedBox(height: spacing.md),
                      Container(
                        width: double.infinity,
                        padding: EdgeInsets.all(spacing.md),
                        decoration: BoxDecoration(
                          color: colors.oledBackground,
                          borderRadius: radius.asBorderRadiusMd,
                          border: Border.all(
                            color: colors.solidMatteBorder,
                            width: sizes.borderThin,
                          ),
                        ),
                        child: Text(
                          widget.quoteLines.join('\n'),
                          style: typography.titleMedium.copyWith(
                            color: colors.textPrimary,
                            fontWeight: FontWeight.w700,
                            height: 1.45,
                          ),
                        ),
                      ),
                    ],
                    SizedBox(height: spacing.md),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const DilSeLogo(size: 16),
                            SizedBox(width: spacing.xs),
                            Text(
                              'DILSE MUSIC',
                              style: typography.eyebrow.copyWith(
                                color: colors.textSecondary,
                                letterSpacing: 1.4,
                              ),
                            ),
                          ],
                        ),
                        if (widget.album.trim().isNotEmpty &&
                            widget.album.trim().toLowerCase() != 'dilse')
                          Flexible(
                            child: Text(
                              widget.album,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: typography.captionMuted,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            SizedBox(height: spacing.md),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: () => _copyText(context),
                    icon: Icon(
                      Icons.copy_rounded,
                      color: colors.oledBackground,
                      size: sizes.iconSm,
                    ),
                    label: Text(
                      isQuote ? 'Copy Quote' : 'Copy Link',
                      style: typography.titleMedium.copyWith(
                        color: colors.oledBackground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colors.textPrimary,
                      foregroundColor: colors.oledBackground,
                      elevation: 0,
                      padding: EdgeInsets.symmetric(vertical: spacing.sm),
                      shape: RoundedRectangleBorder(
                        borderRadius: radius.asBorderRadiusFull,
                      ),
                    ),
                  ),
                ),
                if (!kIsWeb) ...[
                  SizedBox(width: spacing.sm),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isSavingPng
                          ? null
                          : () => _saveCardPng(context),
                      icon: _isSavingPng
                          ? SizedBox(
                              width: sizes.iconSm,
                              height: sizes.iconSm,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: colors.textPrimary,
                              ),
                            )
                          : Icon(
                              Icons.image_outlined,
                              color: colors.textPrimary,
                              size: sizes.iconSm,
                            ),
                      label: Text(
                        _isSavingPng ? 'Saving...' : 'Save Card',
                        style: typography.titleMedium.copyWith(
                          color: colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(
                          color: colors.solidMatteBorder,
                          width: sizes.borderThin,
                        ),
                        padding: EdgeInsets.symmetric(vertical: spacing.sm),
                        shape: RoundedRectangleBorder(
                          borderRadius: radius.asBorderRadiusFull,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}
