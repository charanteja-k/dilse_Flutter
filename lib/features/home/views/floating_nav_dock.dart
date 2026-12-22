import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../downloads/viewmodels/downloads_viewmodel.dart';

/// Accessible, Fitts's-Law & Jakob's-Law compliant bottom navigation dock:
/// - Universal everyday labels (`Home`, `Search`, `Library`, `Offline`)
///   visible at rest alongside standard streaming glyphs (10-to-70 usability)
/// - Full equal-width thumb touch targets (`Expanded` cells inside a centered
///   max-440px Matte Obsidian capsule) with zero MiniPlayer label collision
/// - Smooth `AnimatedPositioned` sliding monochrome active indicator + haptic tap
/// - Built-in `Semantics(label, selected, button)` on every destination
/// - Narrow `context.select` Emerald download dot on `Offline` while downloading
/// - Horizontal swipe between adjacent tabs and re-tap callback for scroll-to-top
class FloatingNavDock extends StatefulWidget {
  final int selectedIndex;
  final ValueChanged<int> onTabSelected;
  final ValueChanged<int>? onTabReselected;
  final ValueChanged<int>? onTabLongPressed;

  const FloatingNavDock({
    super.key,
    required this.selectedIndex,
    required this.onTabSelected,
    this.onTabReselected,
    this.onTabLongPressed,
  });

  @override
  State<FloatingNavDock> createState() => _FloatingNavDockState();
}

class _FloatingNavDockState extends State<FloatingNavDock> {
  int? _pressedIndex;

  static const List<_NavTabItem> _tabs = [
    _NavTabItem(
      icon: Icons.home_outlined,
      activeIcon: Icons.home_rounded,
      label: 'Home',
    ),
    _NavTabItem(
      icon: Icons.search_rounded,
      activeIcon: Icons.search_rounded,
      label: 'Search',
    ),
    _NavTabItem(
      icon: Icons.library_music_outlined,
      activeIcon: Icons.library_music_rounded,
      label: 'Library',
    ),
    _NavTabItem(
      icon: Icons.download_for_offline_outlined,
      activeIcon: Icons.download_for_offline_rounded,
      label: 'Offline',
    ),
  ];

  void _handleTap(int index) {
    HapticFeedback.lightImpact();
    if (index == widget.selectedIndex) {
      widget.onTabReselected?.call(index);
      return;
    }
    widget.onTabSelected(index);
  }

  void _handleHorizontalDrag(DragEndDetails details) {
    final v = details.primaryVelocity ?? 0;
    if (v.abs() < 220) return;
    final current = widget.selectedIndex.clamp(0, _tabs.length - 1);
    final next = v < 0 ? current + 1 : current - 1;
    if (next >= 0 && next < _tabs.length && next != current) {
      HapticFeedback.selectionClick();
      widget.onTabSelected(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final spacing = context.spacing;
    final radius = context.radius;
    final sizes = context.sizes;
    final typography = context.typography;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeIndex = widget.selectedIndex.clamp(0, _tabs.length - 1);

    final hasActiveDownloads = context.select<DownloadsViewModel?, bool>(
      (vm) => vm?.hasActiveDownloads ?? false,
    );

    final activePillFill = isDark
        ? Colors.white.withValues(alpha: 0.11)
        : Colors.black.withValues(alpha: 0.08);
    final dockHeight = sizes.navDockHeight + 4.0;

    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsets.fromLTRB(spacing.sm, 0, spacing.sm, spacing.xs),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onHorizontalDragEnd: _handleHorizontalDrag,
              child: Container(
                height: dockHeight,
                padding: EdgeInsets.all(spacing.xxs),
                decoration: BoxDecoration(
                  color: colors.floatingDockSurface,
                  borderRadius: radius.asBorderRadiusDock,
                  border: Border.all(
                    color: colors.solidMatteBorder,
                    width: sizes.borderThin,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: colors.oledBackground.withAlpha(180),
                      blurRadius: spacing.md,
                      offset: Offset(0, spacing.xs),
                    ),
                  ],
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final slotWidth = constraints.maxWidth / _tabs.length;

                    return Stack(
                      children: [
                        // Smooth sliding active capsule
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 240),
                          curve: Curves.easeOutCubic,
                          left: activeIndex * slotWidth,
                          top: 0,
                          bottom: 0,
                          width: slotWidth,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: activePillFill,
                              borderRadius: BorderRadius.circular(24),
                              border: Border.all(
                                color: colors.solidMatteBorder.withValues(
                                  alpha: 0.75,
                                ),
                                width: sizes.borderThin,
                              ),
                            ),
                          ),
                        ),

                        // Full-slot equal-width touch targets (Fitts's Law)
                        Row(
                          children: List.generate(_tabs.length, (index) {
                            final tab = _tabs[index];
                            final isSelected = index == activeIndex;
                            final isPressed = _pressedIndex == index;
                            final showDownloadBadge =
                                index == 3 && hasActiveDownloads;

                            final itemColor = isSelected
                                ? colors.textPrimary
                                : colors.textSecondary;

                            return Expanded(
                              child: Semantics(
                                label: '${tab.label} tab',
                                selected: isSelected,
                                button: true,
                                excludeSemantics: true,
                                child: GestureDetector(
                                  behavior: HitTestBehavior.opaque,
                                  onTapDown: (_) =>
                                      setState(() => _pressedIndex = index),
                                  onTapUp: (_) =>
                                      setState(() => _pressedIndex = null),
                                  onTapCancel: () =>
                                      setState(() => _pressedIndex = null),
                                  onTap: () => _handleTap(index),
                                  onLongPress: widget.onTabLongPressed == null
                                      ? null
                                      : () {
                                          HapticFeedback.mediumImpact();
                                          widget.onTabLongPressed!(index);
                                        },
                                  child: AnimatedScale(
                                    scale: isPressed ? 0.94 : 1.0,
                                    duration: const Duration(milliseconds: 120),
                                    curve: Curves.easeOutCubic,
                                    child: SizedBox.expand(
                                      child: Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Stack(
                                            clipBehavior: Clip.none,
                                            children: [
                                              Icon(
                                                isSelected
                                                    ? tab.activeIcon
                                                    : tab.icon,
                                                size: 22.0,
                                                color: itemColor,
                                              ),
                                              if (showDownloadBadge)
                                                Positioned(
                                                  right: -4,
                                                  top: -2,
                                                  child: Container(
                                                    width: 7,
                                                    height: 7,
                                                    decoration: BoxDecoration(
                                                      color:
                                                          colors.successEmerald,
                                                      shape: BoxShape.circle,
                                                      border: Border.all(
                                                        color: colors
                                                            .floatingDockSurface,
                                                        width: 1.2,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            tab.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: typography.captionMuted
                                                .copyWith(
                                                  fontSize: 10.5,
                                                  height: 1.1,
                                                  color: itemColor,
                                                  fontWeight: isSelected
                                                      ? FontWeight.w700
                                                      : FontWeight.w500,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NavTabItem {
  final IconData icon;
  final IconData activeIcon;
  final String label;

  const _NavTabItem({
    required this.icon,
    required this.activeIcon,
    required this.label,
  });
}
