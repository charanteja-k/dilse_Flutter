import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_colors.dart';

/// 2-Box sliding segmented switcher (`Categories`, `Artists`) synced
/// bidirectionally with the Search browse `PageView`.
/// Strictly adheres to DilSe Pure Monochrome Light/Dark tokens (`AppColors`).
class SearchBrowseTabs extends StatelessWidget {
  final int activeIndex;
  final ValueChanged<int> onTabSelected;

  const SearchBrowseTabs({
    super.key,
    required this.activeIndex,
    required this.onTabSelected,
  });

  static const List<({IconData icon, String label})> _tabs = [
    (icon: Icons.grid_view_rounded, label: 'Categories'),
    (icon: Icons.mic_external_on_rounded, label: 'Artists'),
  ];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final colors =
        theme.extension<AppColors>() ??
        (isDark ? AppColors.dark : AppColors.light);
    final textTheme = theme.textTheme;
    final activePillSurface = isDark
        ? colors.cardDarkSurface
        : colors.oledBackground;
    final activePillBorder = isDark
        ? colors.textPrimary.withValues(alpha: 0.34)
        : colors.solidMatteBorder;

    return Container(
      height: context.sizes.chipHeight + context.spacing.sm,
      padding: EdgeInsets.all(context.spacing.xxs),
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        borderRadius: context.radius.asBorderRadiusLg,
        border: Border.all(
          color: colors.solidMatteBorder,
          width: context.sizes.borderThin,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final boxWidth = constraints.maxWidth / _tabs.length;
          return Stack(
            children: [
              AnimatedPositioned(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                left: activeIndex.clamp(0, _tabs.length - 1) * boxWidth,
                top: 0,
                bottom: 0,
                width: boxWidth,
                child: Container(
                  decoration: BoxDecoration(
                    color: activePillSurface,
                    borderRadius: context.radius.asBorderRadiusMd,
                    border: Border.all(
                      color: activePillBorder,
                      width: context.sizes.borderThin,
                    ),
                    boxShadow: isDark
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.06),
                              blurRadius: 6.0,
                              offset: const Offset(0, 2),
                            ),
                          ],
                  ),
                ),
              ),
              Row(
                children: List.generate(_tabs.length, (index) {
                  final tab = _tabs[index];
                  final isSelected = index == activeIndex;
                  return Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        if (index == activeIndex) return;
                        HapticFeedback.selectionClick();
                        onTabSelected(index);
                      },
                      child: Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                tab.icon,
                                size: 15.0,
                                color: isSelected
                                    ? colors.textPrimary
                                    : colors.textSecondary,
                              ),
                              const SizedBox(width: 6.0),
                              Text(
                                tab.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: textTheme.labelMedium?.copyWith(
                                  fontSize: 12.5,
                                  fontWeight: isSelected
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: isSelected
                                      ? colors.textPrimary
                                      : colors.textSecondary,
                                ),
                              ),
                            ],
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
    );
  }
}
