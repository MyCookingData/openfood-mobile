import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:openfood_models/openfood_models.dart';
import '../services/carousel_service.dart';
import '../core/theme.dart';
import '../widgets/banner_card.dart';
import '../home_screen.dart';
import '../utils/carousel_action_handler.dart';

class HomeCarouselWidget extends StatefulWidget {
  final CarouselPlacement placement;
  final String? restaurantId;

  const HomeCarouselWidget({
    super.key,
    this.placement = CarouselPlacement.home,
    this.restaurantId,
  });

  @override
  State<HomeCarouselWidget> createState() => _HomeCarouselWidgetState();
}

class _HomeCarouselWidgetState extends State<HomeCarouselWidget>
    with WidgetsBindingObserver {
  final PageController _pageController = PageController(viewportFraction: 0.95);
  int _currentIndex = 0;
  List<CarouselModel>? _carousels;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadCarousels();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _loadCarousels(silent: _carousels != null);
    }
  }

  Future<void> _loadCarousels({bool silent = false}) async {
    try {
      final carousels = await CarouselService().getValidCarousels(
        placement: widget.placement,
        restaurantId: widget.restaurantId,
      );
      if (mounted) {
        setState(() {
          _carousels = carousels;
          if (carousels.isEmpty) {
            _currentIndex = 0;
          } else if (_currentIndex >= carousels.length) {
            _currentIndex = carousels.length - 1;
          }
          if (!silent) _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted && !silent) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pageController.dispose();
    super.dispose();
  }

  List<Color> _parseColors(List<String> hexList) =>
      CarouselActionHandler.parseGradientColors(hexList);

  void _handleAction(CarouselModel carousel) {
    CarouselActionHandler.handleTap(context, carousel);
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return SizedBox(
        height: 250,
        child: Center(child: CircularProgressIndicator(color: AppTheme.greenXl)),
      );
    }

    if (_carousels == null || _carousels!.isEmpty) {
      return const SizedBox.shrink();
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 230,
          child: PageView.builder(
            controller: _pageController,
            onPageChanged: (index) {
              setState(() => _currentIndex = index);
            },
            itemCount: _carousels!.length,
            itemBuilder: (context, index) {
              final carousel = _carousels![index];
              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4.0),
                child: JuicyWrapper(
                  onTap: () => _handleAction(carousel),
                  child: BannerCard(
                    emoji: carousel.emoji,
                    title: carousel.title,
                    subtitle: carousel.subtitle,
                    tagText: carousel.tagText,
                    chipText: carousel.chipText,
                    gradientColors: _parseColors(carousel.gradientColorsHex),
                    ctaText: carousel.ctaText,
                    showCta: carousel.showCta,
                    isSponsored: carousel.isSponsored,
                    imageUrl: carousel.imageUrl,
                    logoUrl: carousel.logoUrl,
                  ),
                ).animate().fade(duration: 400.ms, delay: (index * 100).ms).slideX(begin: 0.1, curve: Curves.easeOutQuad),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        // Dots
        if (_carousels!.length > 1)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(_carousels!.length, (index) {
              final isActive = _currentIndex == index;
              return AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                margin: const EdgeInsets.symmetric(horizontal: 4),
                width: isActive ? 20 : 5,
                height: 5,
                decoration: BoxDecoration(
                  color: isActive ? AppTheme.greenL : AppTheme.surface2,
                  borderRadius: BorderRadius.circular(99),
                ),
              );
            }),
          ),
        const SizedBox(height: 12),
      ],
    );
  }
}
