import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// 3-Box sliding segmented switcher (`Categories`, `Albums`, `Artists`) synced
/// bidirectionally with the Search browse `PageView`.
/// Strictly adheres to Rule #9 Matte Obsidian + Solid Ruby (#FA2D48) accents.
class SearchBrowseTabs extends StatelessWidget {
  final int activeIndex;
  final ValueChanged<int> onTabSelected;

  const SearchBrowseTabs({
    super.key,
    required this.activeIndex,
    required this.onTabSelected,
  });

  static const Color _kSurfaceCard = Color(0xFF181818);
  static const Color _kBrandRuby = Color(0xFFFA2D48);

  static const List<({IconData icon, String label})> _tabs = [
    (icon: Icons.grid_view_rounded, label: 'Categories'),
    (icon: Icons.album_rounded, label: 'Albums'),
    (icon: Icons.mic_external_on_rounded, label: 'Artists'),
  ];

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Container(
      height: 48.0,
      padding: const EdgeInsets.all(4.0),
      decoration: BoxDecoration(
        color: _kSurfaceCard,
        borderRadius: BorderRadius.circular(14.0),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.08),
          width: 1.0,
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
                    color: _kBrandRuby.withValues(alpha: 0.18),
                    borderRadius: BorderRadius.circular(10.0),
                    border: Border.all(
                      color: _kBrandRuby.withValues(alpha: 0.65),
                      width: 1.0,
                    ),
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
                                    ? Colors.white
                                    : Colors.white.withValues(alpha: 0.56),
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
                                      ? Colors.white
                                      : Colors.white.withValues(alpha: 0.62),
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
