import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:openfood_models/openfood_models.dart';
import '../core/theme.dart';

class ProductTile extends StatelessWidget {
  final String title;
  final String description;
  final double price;
  final String emoji;
  final List<Color> imageGradient;
  final String? imageUrl;
  final String? tag;
  final String? badgeText;
  final String? badgeColorHex;
  final String? badgeTextColorHex;
  final String? stockWarn;
  final bool isAvailable;
  final bool isRestaurantOpen;
  final VoidCallback onTap;
  final VoidCallback onAdd;

  const ProductTile({
    super.key,
    required this.title,
    required this.description,
    required this.price,
    required this.emoji,
    required this.imageGradient,
    this.imageUrl,
    this.tag,
    this.badgeText,
    this.badgeColorHex,
    this.badgeTextColorHex,
    this.stockWarn,
    this.isAvailable = true,
    this.isRestaurantOpen = true,
    required this.onTap,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) {
    Widget content = InkWell(
      onTap: isAvailable ? onTap : null,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 14),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: AppTheme.border)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            // Left Image
            Container(
              width: 78,
              height: 78,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                gradient: LinearGradient(
                  colors: imageGradient,
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
              ),
              clipBehavior: Clip.hardEdge,
              child: Stack(
                children: [
                  if (imageUrl != null && imageUrl!.isNotEmpty)
                    Positioned.fill(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(14),
                        child: imageUrl!.startsWith('http')
                            ? CachedNetworkImage(
                                imageUrl: imageUrl!,
                                fit: BoxFit.cover,
                                placeholder: (context, url) => Container(
                                  color: AppTheme.surface3,
                                  child: const Center(
                                    child: SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(color: AppTheme.greenXl, strokeWidth: 1.5),
                                    ),
                                  ),
                                ),
                                errorWidget: (context, url, error) => Container(
                                  color: AppTheme.surface3,
                                  child: const Center(
                                    child: Icon(Icons.restaurant, color: AppTheme.muted2, size: 28),
                                  ),
                                ),
                              )
                            : Image.asset(
                                imageUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (context, error, stackTrace) => Container(
                                  color: AppTheme.surface3,
                                  child: const Center(
                                    child: Icon(Icons.restaurant, color: AppTheme.muted2, size: 28),
                                  ),
                                ),
                              ),
                      ),
                    )
                  else
                    Container(
                      color: AppTheme.surface3,
                      child: const Center(child: Icon(Icons.restaurant, color: AppTheme.muted2, size: 28)),
                    ),
                  if (stockWarn != null)
                    Positioned(
                      bottom: 4,
                      left: 0,
                      right: 0,
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 2),
                        color: AppTheme.redL.withValues(alpha: 0.85),
                        child: Text(
                          stockWarn!,
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white, fontSize: 8, fontWeight: FontWeight.w800, letterSpacing: 0.3),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            // Right info
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    title,
                    style: AppTheme.titleStyle.copyWith(fontSize: 14),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 3),
                  Text(
                    description,
                    style: const TextStyle(color: AppTheme.muted, fontSize: 11, height: 1.4),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        "${price.toStringAsFixed(2).replaceAll('.', ',')}€",
                        style: const TextStyle(color: AppTheme.greenXl, fontSize: 14, fontWeight: FontWeight.w800),
                      ),
                      if ((badgeText ?? '').trim().isNotEmpty) ...[
                        const SizedBox(width: 8),
                        Flexible(
                          child: Builder(
                            builder: (context) {
                              final bg = Color(ProductBadgeHelper.parseHexColorInt(badgeColorHex));
                              final fg = (badgeTextColorHex ?? '').trim().isNotEmpty
                                  ? Color(ProductBadgeHelper.parseHexColorInt(badgeTextColorHex, fallback: 0xFFFFFFFF))
                                  : (ProductBadgeHelper.useDarkTextForHex(badgeColorHex)
                                      ? const Color(0xFF111827)
                                      : Colors.white);
                              return Container(
                                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                decoration: BoxDecoration(
                                  color: bg,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  badgeText!.trim(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: fg,
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            // Add Button
            if (isAvailable && isRestaurantOpen)
              GestureDetector(
                onTap: onAdd,
                child: Container(
                  width: 30,
                  height: 30,
                  decoration: const BoxDecoration(
                    color: AppTheme.green,
                    shape: BoxShape.circle,
                  ),
                  child: const Center(
                    child: Text("+", style: TextStyle(color: Colors.white, fontSize: 20)),
                  ),
                ),
              )
            else if (isAvailable && !isRestaurantOpen)
              GestureDetector(
                onTap: onAdd,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppTheme.surface3,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: AppTheme.border2),
                  ),
                  child: const Text(
                    "Fermé",
                    style: TextStyle(color: AppTheme.muted2, fontSize: 10, fontWeight: FontWeight.w700),
                  ),
                ),
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                decoration: BoxDecoration(color: AppTheme.surface3, borderRadius: BorderRadius.circular(4), border: Border.all(color: AppTheme.border)),
                child: const Text("RUPTURE", style: TextStyle(color: AppTheme.redL, fontSize: 9, fontWeight: FontWeight.w800)),
              ),
          ],
        ),
      ),
    );

    if (!isAvailable) {
      return ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          0.33, 0.33, 0.33, 0, 0,
          0.33, 0.33, 0.33, 0, 0,
          0.33, 0.33, 0.33, 0, 0,
          0,    0,    0,    1, 0,
        ]),
        child: Opacity(
          opacity: 0.6,
          child: content,
        ),
      );
    }

    return content;
  }
}
