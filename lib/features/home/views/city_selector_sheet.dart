import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import '../../../core/extensions/context_extensions.dart';
import '../../auth/viewmodels/auth_viewmodel.dart';
import '../../search/viewmodels/search_viewmodel.dart';
import '../viewmodels/home_viewmodel.dart';

/// Monochrome vector landmark emblem representing each music city as an
/// intuitive logo badge inside [CitySelectorGrid] and [HomeScreen].
class CityLandmarkLogo extends StatelessWidget {
  final String cityId;
  final double size;
  final bool isSelected;

  const CityLandmarkLogo({
    super.key,
    required this.cityId,
    this.size = 38.0,
    this.isSelected = false,
  });

  @override
  Widget build(BuildContext context) {
    final fg = isSelected
        ? context.colors.oledBackground
        : context.colors.textPrimary;
    final bg = isSelected
        ? context.colors.textPrimary
        : context.colors.oledBackground;

    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(size * 0.18),
      decoration: BoxDecoration(
        color: bg,
        shape: BoxShape.circle,
        border: Border.all(
          color: isSelected
              ? context.colors.textPrimary
              : context.colors.solidMatteBorder,
          width: context.sizes.borderThin,
        ),
      ),
      child: CustomPaint(
        painter: _CityLandmarkPainter(cityId: cityId, color: fg),
      ),
    );
  }
}

class _CityLandmarkPainter extends CustomPainter {
  final String cityId;
  final Color color;

  const _CityLandmarkPainter({required this.cityId, required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = (size.width * 0.08).clamp(1.3, 2.4)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;

    final w = size.width;
    final h = size.height;

    switch (cityId) {
      case 'hyderabad':
        // Charminar twin minarets + central arch silhouette
        canvas.drawLine(
          Offset(w * 0.12, h * 0.88),
          Offset(w * 0.88, h * 0.88),
          stroke,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.22, h * 0.42, w * 0.56, h * 0.46),
          stroke,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.18, h * 0.22, w * 0.12, h * 0.66),
          stroke,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.70, h * 0.22, w * 0.12, h * 0.66),
          stroke,
        );
        canvas.drawCircle(Offset(w * 0.24, h * 0.17), w * 0.055, fill);
        canvas.drawCircle(Offset(w * 0.76, h * 0.17), w * 0.055, fill);
        final arch = Path()
          ..moveTo(w * 0.40, h * 0.88)
          ..lineTo(w * 0.40, h * 0.64)
          ..arcToPoint(
            Offset(w * 0.60, h * 0.64),
            radius: Radius.circular(w * 0.10),
          )
          ..lineTo(w * 0.60, h * 0.88);
        canvas.drawPath(arch, stroke);
        break;
      case 'mumbai':
        // Gateway of India arch & flanking turrets
        canvas.drawLine(
          Offset(w * 0.10, h * 0.88),
          Offset(w * 0.90, h * 0.88),
          stroke,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.16, h * 0.36, w * 0.68, h * 0.52),
          stroke,
        );
        canvas.drawCircle(Offset(w * 0.50, h * 0.26), w * 0.10, stroke);
        canvas.drawLine(
          Offset(w * 0.22, h * 0.36),
          Offset(w * 0.22, h * 0.22),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.78, h * 0.36),
          Offset(w * 0.78, h * 0.22),
          stroke,
        );
        final mainArch = Path()
          ..moveTo(w * 0.37, h * 0.88)
          ..lineTo(w * 0.37, h * 0.58)
          ..arcToPoint(
            Offset(w * 0.63, h * 0.58),
            radius: Radius.circular(w * 0.13),
          )
          ..lineTo(w * 0.63, h * 0.88);
        canvas.drawPath(mainArch, stroke);
        break;
      case 'chennai':
        // Gopuram tiered temple tower
        canvas.drawLine(
          Offset(w * 0.14, h * 0.88),
          Offset(w * 0.86, h * 0.88),
          stroke,
        );
        final gopuram = Path()
          ..moveTo(w * 0.22, h * 0.88)
          ..lineTo(w * 0.38, h * 0.18)
          ..lineTo(w * 0.62, h * 0.18)
          ..lineTo(w * 0.78, h * 0.88)
          ..close();
        canvas.drawPath(gopuram, stroke);
        canvas.drawLine(
          Offset(w * 0.28, h * 0.66),
          Offset(w * 0.72, h * 0.66),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.33, h * 0.44),
          Offset(w * 0.67, h * 0.44),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.50, h * 0.18),
          Offset(w * 0.50, h * 0.10),
          stroke,
        );
        break;
      case 'bengaluru':
        // Vidhana Soudha pediment & central dome
        canvas.drawLine(
          Offset(w * 0.10, h * 0.88),
          Offset(w * 0.90, h * 0.88),
          stroke,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.16, h * 0.50, w * 0.68, h * 0.38),
          stroke,
        );
        final dome = Path()
          ..moveTo(w * 0.35, h * 0.50)
          ..arcToPoint(
            Offset(w * 0.65, h * 0.50),
            radius: Radius.circular(w * 0.16),
          );
        canvas.drawPath(dome, stroke);
        canvas.drawLine(
          Offset(w * 0.50, h * 0.34),
          Offset(w * 0.50, h * 0.18),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.32, h * 0.88),
          Offset(w * 0.32, h * 0.54),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.50, h * 0.88),
          Offset(w * 0.50, h * 0.54),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.68, h * 0.88),
          Offset(w * 0.68, h * 0.54),
          stroke,
        );
        break;
      case 'kochi':
        // Chinese fishing nets & Arabian Sea wave
        final net = Path()
          ..moveTo(w * 0.18, h * 0.72)
          ..lineTo(w * 0.48, h * 0.22)
          ..lineTo(w * 0.82, h * 0.48)
          ..moveTo(w * 0.48, h * 0.22)
          ..lineTo(w * 0.48, h * 0.72);
        canvas.drawPath(net, stroke);
        final wave = Path()
          ..moveTo(w * 0.12, h * 0.82)
          ..quadraticBezierTo(w * 0.31, h * 0.72, w * 0.50, h * 0.82)
          ..quadraticBezierTo(w * 0.69, h * 0.92, w * 0.88, h * 0.82);
        canvas.drawPath(wave, stroke);
        break;
      case 'chandigarh':
        // Open Hand Monument silhouette
        canvas.drawLine(
          Offset(w * 0.50, h * 0.88),
          Offset(w * 0.50, h * 0.56),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.34, h * 0.88),
          Offset(w * 0.66, h * 0.88),
          stroke,
        );
        final hand = Path()
          ..moveTo(w * 0.24, h * 0.48)
          ..quadraticBezierTo(w * 0.40, h * 0.60, w * 0.64, h * 0.52)
          ..lineTo(w * 0.82, h * 0.26)
          ..lineTo(w * 0.60, h * 0.34)
          ..lineTo(w * 0.50, h * 0.18)
          ..lineTo(w * 0.40, h * 0.36)
          ..close();
        canvas.drawPath(hand, stroke);
        break;
      case 'kolkata':
        // Howrah Bridge cantilever truss
        canvas.drawLine(
          Offset(w * 0.10, h * 0.78),
          Offset(w * 0.90, h * 0.78),
          stroke,
        );
        final bridge = Path()
          ..moveTo(w * 0.12, h * 0.78)
          ..lineTo(w * 0.28, h * 0.28)
          ..lineTo(w * 0.72, h * 0.28)
          ..lineTo(w * 0.88, h * 0.78);
        canvas.drawPath(bridge, stroke);
        canvas.drawLine(
          Offset(w * 0.28, h * 0.78),
          Offset(w * 0.28, h * 0.28),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.72, h * 0.78),
          Offset(w * 0.72, h * 0.28),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.28, h * 0.28),
          Offset(w * 0.50, h * 0.78),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.72, h * 0.28),
          Offset(w * 0.50, h * 0.78),
          stroke,
        );
        break;
      case 'delhi':
        // India Gate triumphal arch
        canvas.drawLine(
          Offset(w * 0.14, h * 0.88),
          Offset(w * 0.86, h * 0.88),
          stroke,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.22, h * 0.26, w * 0.56, h * 0.62),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.18, h * 0.26),
          Offset(w * 0.82, h * 0.26),
          stroke,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.34, h * 0.16, w * 0.32, h * 0.10),
          stroke,
        );
        final gateArch = Path()
          ..moveTo(w * 0.38, h * 0.88)
          ..lineTo(w * 0.38, h * 0.54)
          ..arcToPoint(
            Offset(w * 0.62, h * 0.54),
            radius: Radius.circular(w * 0.12),
          )
          ..lineTo(w * 0.62, h * 0.88);
        canvas.drawPath(gateArch, stroke);
        break;
      case 'london':
        // Clock tower silhouette (Big Ben) & bridge span
        canvas.drawLine(
          Offset(w * 0.14, h * 0.88),
          Offset(w * 0.86, h * 0.88),
          stroke,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.36, h * 0.30, w * 0.28, h * 0.58),
          stroke,
        );
        final spire = Path()
          ..moveTo(w * 0.36, h * 0.30)
          ..lineTo(w * 0.50, h * 0.12)
          ..lineTo(w * 0.64, h * 0.30);
        canvas.drawPath(spire, stroke);
        canvas.drawCircle(Offset(w * 0.50, h * 0.44), w * 0.08, stroke);
        break;
      case 'new_york':
        // Art Deco skyline spire
        canvas.drawLine(
          Offset(w * 0.14, h * 0.88),
          Offset(w * 0.86, h * 0.88),
          stroke,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.22, h * 0.54, w * 0.18, h * 0.34),
          stroke,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.40, h * 0.30, w * 0.20, h * 0.58),
          stroke,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.60, h * 0.46, w * 0.18, h * 0.42),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.50, h * 0.30),
          Offset(w * 0.50, h * 0.12),
          stroke,
        );
        break;
      case 'seoul':
        // Namsan tower beacon & mountain ridge
        canvas.drawLine(
          Offset(w * 0.14, h * 0.88),
          Offset(w * 0.86, h * 0.88),
          stroke,
        );
        canvas.drawLine(
          Offset(w * 0.50, h * 0.88),
          Offset(w * 0.50, h * 0.14),
          stroke,
        );
        canvas.drawRect(
          Rect.fromLTWH(w * 0.34, h * 0.34, w * 0.32, h * 0.16),
          stroke,
        );
        final roof = Path()
          ..moveTo(w * 0.20, h * 0.88)
          ..quadraticBezierTo(w * 0.50, h * 0.66, w * 0.80, h * 0.88);
        canvas.drawPath(roof, stroke);
        break;
      default:
        // Global meridian emblem
        final center = Offset(w * 0.50, h * 0.50);
        final r = w * 0.36;
        canvas.drawCircle(center, r, stroke);
        canvas.drawOval(
          Rect.fromCenter(center: center, width: w * 0.36, height: r * 2),
          stroke,
        );
        canvas.drawLine(
          Offset(center.dx - r, center.dy),
          Offset(center.dx + r, center.dy),
          stroke,
        );
        break;
    }
  }

  @override
  bool shouldRepaint(covariant _CityLandmarkPainter oldDelegate) =>
      oldDelegate.cityId != cityId || oldDelegate.color != color;
}

/// Reusable grid of clickable city buttons with landmark emblem logos.
class CitySelectorGrid extends StatelessWidget {
  final String activeCityId;
  final ValueChanged<MusicCityOption> onCitySelected;

  const CitySelectorGrid({
    super.key,
    required this.activeCityId,
    required this.onCitySelected,
  });

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: context.spacing.sm,
      runSpacing: context.spacing.sm,
      children: HomeViewModel.availableCities.map((city) {
        final isSelected = city.id == activeCityId;
        return Material(
          color: isSelected
              ? context.colors.textPrimary
              : context.colors.cardDarkSurface,
          borderRadius: context.radius.asBorderRadiusMd,
          child: InkWell(
            borderRadius: context.radius.asBorderRadiusMd,
            onTap: () {
              HapticFeedback.selectionClick();
              onCitySelected(city);
            },
            child: Container(
              padding: EdgeInsets.symmetric(
                horizontal: context.spacing.sm,
                vertical: context.spacing.xs,
              ),
              decoration: BoxDecoration(
                borderRadius: context.radius.asBorderRadiusMd,
                border: Border.all(
                  color: isSelected
                      ? context.colors.textPrimary
                      : context.colors.solidMatteBorder,
                  width: context.sizes.borderThin,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CityLandmarkLogo(
                    cityId: city.id,
                    size: context.sizes.avatarSm,
                    isSelected: isSelected,
                  ),
                  SizedBox(width: context.spacing.xs),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        city.name,
                        style: context.typography.titleMedium.copyWith(
                          color: isSelected
                              ? context.colors.oledBackground
                              : context.colors.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        city.landmarkTag,
                        style: context.typography.captionMuted.copyWith(
                          color: isSelected
                              ? context.colors.oledBackground.withAlpha(180)
                              : context.colors.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

/// Bottom sheet displaying simple city buttons with landmark logos so listeners
/// can personalize all recommendations without OS GPS permissions.
class CitySelectorSheet extends StatelessWidget {
  const CitySelectorSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (_) => const CitySelectorSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final homeVm = context.watch<HomeViewModel>();
    final activeCityId = homeVm.activeCityId;

    return Container(
      decoration: BoxDecoration(
        color: context.colors.floatingDockSurface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(context.radius.card),
        ),
        border: Border.all(
          color: context.colors.solidMatteBorder,
          width: context.sizes.borderThin,
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            context.spacing.md,
            context.spacing.sm,
            context.spacing.md,
            context.spacing.lg,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: context.spacing.xl,
                  height: context.spacing.xxs,
                  margin: EdgeInsets.only(bottom: context.spacing.md),
                  decoration: BoxDecoration(
                    color: context.colors.solidMatteBorder,
                    borderRadius: context.radius.asBorderRadiusFull,
                  ),
                ),
              ),
              Text(
                'Choose Your City',
                style: context.typography.headlineMedium,
              ),
              SizedBox(height: context.spacing.xxs),
              Text(
                'Tailors charts, moods, albums & mixes to your city',
                style: context.typography.captionMuted,
              ),
              SizedBox(height: context.spacing.md),
              CitySelectorGrid(
                activeCityId: activeCityId,
                onCitySelected: (city) {
                  homeVm.selectCity(city.id);
                  try {
                    final searchVm = context.read<SearchViewModel?>();
                    searchVm?.clearCategoryCache();
                    searchVm?.refreshDynamicArtists(
                      preferredLanguages: city.languages,
                    );
                  } catch (_) {}
                  try {
                    context.read<AuthViewModel?>()?.scheduleBackgroundSync();
                  } catch (_) {}
                  Navigator.of(context).pop();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
