import 'package:flutter/material.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:openfood_models/openfood_models.dart';
import '../core/theme.dart';
import '../utils/string_extensions.dart';

class DishCard extends StatefulWidget {
  final String title;
  final String restaurant;
  final double price;
  final String emoji;
  final String badgeText;
  final String badgeColorHex;
  final String badgeTextColorHex;
  final String peopleOrdered;
  final bool isSponsored;
  final bool isFavorite;
  final bool tonFavori;
  final bool isAvailable;
  final List<Color>? imageGradient;
  final String? imageUrl;
  final VoidCallback? onAdd;
  final double? width;
  final EdgeInsetsGeometry? margin;

  const DishCard({
    super.key,
    required this.title,
    required this.restaurant,
    required this.price,
    required this.emoji,
    this.badgeText = '',
    this.badgeColorHex = '',
    this.badgeTextColorHex = '',
    this.peopleOrdered = '',
    this.isSponsored = false,
    this.isFavorite = false,
    this.tonFavori = false,
    this.isAvailable = true,
    this.imageGradient,
    this.imageUrl,
    this.onAdd,
    this.width = 156,
    this.margin = const EdgeInsets.only(right: 12),
  });

  @override
  State<DishCard> createState() => _DishCardState();
}

class _DishCardState extends State<DishCard> {
  bool isPressed = false;
  bool _isFav = false;

  @override
  void initState() {
    super.initState();
    _isFav = widget.isFavorite;
  }

  @override
  Widget build(BuildContext context) {
    Widget cardContent = Container(
      width: widget.width,
      margin: widget.margin,
      decoration: BoxDecoration(
        color: AppTheme.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Header Image
          Container(
            height: 88,
            decoration: BoxDecoration(
              gradient: widget.imageGradient != null ? LinearGradient(
                colors: widget.imageGradient!,
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ) : null,
              color: widget.imageGradient == null ? AppTheme.surface2 : null,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            ),
            child: Stack(
              children: [
                if (widget.imageUrl != null && widget.imageUrl!.isNotEmpty)
                  Positioned.fill(
                    child: ClipRRect(
                      borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                      child: widget.imageUrl!.startsWith('http')
                          ? CachedNetworkImage(
                              imageUrl: widget.imageUrl!,
                              fit: BoxFit.cover,
                              placeholder: (context, url) => Container(
                                color: AppTheme.surface3,
                                child: const Center(
                                  child: SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(color: AppTheme.greenXl, strokeWidth: 1.5),
                                  ),
                                ),
                              ),
                              errorWidget: (context, url, error) => Container(
                                color: AppTheme.surface3,
                                child: const Center(
                                  child: Icon(Icons.restaurant, color: AppTheme.muted2, size: 36),
                                ),
                              ),
                            )
                          : Image.asset(
                              widget.imageUrl!,
                              fit: BoxFit.cover,
                              errorBuilder: (context, error, stackTrace) => Container(
                                color: AppTheme.surface3,
                                child: const Center(
                                  child: Icon(Icons.restaurant, color: AppTheme.muted2, size: 36),
                                ),
                              ),
                            ),
                    ),
                  )
                else
                  Container(
                    color: AppTheme.surface3,
                    child: const Center(child: Icon(Icons.restaurant, color: AppTheme.muted2, size: 36)),
                  ),
                if (widget.badgeText.trim().isNotEmpty)
                  Positioned(
                    top: 7,
                    left: 7,
                    child: Builder(
                      builder: (context) {
                        final bg = Color(ProductBadgeHelper.parseHexColorInt(widget.badgeColorHex));
                        final fg = widget.badgeTextColorHex.trim().isNotEmpty
                            ? Color(ProductBadgeHelper.parseHexColorInt(widget.badgeTextColorHex, fallback: 0xFFFFFFFF))
                            : (ProductBadgeHelper.useDarkTextForHex(widget.badgeColorHex)
                                ? const Color(0xFF111827)
                                : Colors.white);
                        return Container(
                          constraints: const BoxConstraints(maxWidth: 108),
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2.5),
                          decoration: BoxDecoration(
                            color: bg,
                            borderRadius: BorderRadius.circular(999),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.28),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: Text(
                            widget.badgeText.trim(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: fg,
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.2,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                Positioned(
                  top: 7,
                  right: 7,
                  child: GestureDetector(
                    onTap: () => setState(() => _isFav = !_isFav),
                    child: Container(
                      width: 27,
                      height: 27,
                      decoration: BoxDecoration(
                        color: const Color(0xFF080D09).withValues(alpha: 0.65),
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Icon(
                          _isFav ? Icons.favorite : Icons.favorite_border,
                          color: _isFav ? AppTheme.redL : Colors.white70,
                          size: 14,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          // Body
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                const SizedBox(height: 2),
                Text(
                  widget.title,
                  style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w700),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  widget.restaurant.formattedRestaurantName,
                  style: const TextStyle(color: AppTheme.muted, fontSize: 11),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    widget.isAvailable
                    ? Text(
                        "${widget.price.toStringAsFixed(2).replaceAll('.', ',')} €",
                        style: const TextStyle(fontFamily: 'Bricolage Grotesque', fontSize: 15, color: AppTheme.cream, fontWeight: FontWeight.w800),
                      )
                    : Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(color: AppTheme.surface3, borderRadius: BorderRadius.circular(4), border: Border.all(color: AppTheme.border)),
                        child: const Text("Rupture", style: TextStyle(color: AppTheme.redL, fontSize: 10, fontWeight: FontWeight.w800)),
                      ),
                    GestureDetector(
                      onTap: () {
                        if (!widget.isAvailable) return;
                        if (widget.onAdd != null) {
                          widget.onAdd!();
                        }
                      },
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: widget.isAvailable ? AppTheme.green : AppTheme.surface3,
                          shape: BoxShape.circle,
                        ),
                        child: Center(child: Text("+", style: TextStyle(color: widget.isAvailable ? Colors.white : AppTheme.muted, fontSize: 16, fontWeight: FontWeight.w400))),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );

    if (!widget.isAvailable) {
      return ColorFiltered(
        colorFilter: const ColorFilter.matrix([
          0.33, 0.33, 0.33, 0, 0,
          0.33, 0.33, 0.33, 0, 0,
          0.33, 0.33, 0.33, 0, 0,
          0,    0,    0,    1, 0,
        ]),
        child: Opacity(
          opacity: 0.6,
          child: Transform.scale(
            scale: 0.98,
            child: cardContent,
          ),
        ),
      );
    }

    return cardContent;
  }
}
