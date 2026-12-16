import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';

/// Fournisseur de tuiles avec cache mémoire + disque persistant via
/// `CachedNetworkImageProvider` pour un affichage fluide sur Android et iOS.
class CachedTileProvider extends TileProvider {
  CachedTileProvider({super.headers});

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final url = getTileUrl(coordinates, options);
    return CachedNetworkImageProvider(
      url,
      headers: headers,
    );
  }
}

/// Construit une couche de tuiles CartoDB (CDN rapide, haute densité Retina,
/// préchargement hors écran et cache disque persistant) adaptée à Android & iOS.
TileLayer buildOpenFoodTileLayer(
  BuildContext context, {
  bool dark = false,
  TileProvider? tileProvider,
}) {
  return TileLayer(
    urlTemplate: dark
        ? 'https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png'
        : 'https://{s}.basemaps.cartocdn.com/rastertiles/voyager/{z}/{x}/{y}{r}.png',
    subdomains: const ['a', 'b', 'c', 'd'],
    userAgentPackageName: 'openfood.app',
    retinaMode: RetinaMode.isHighDensity(context),
    maxNativeZoom: 19,
    keepBuffer: 4,
    panBuffer: 1,
    evictErrorTileStrategy: EvictErrorTileStrategy.notVisibleRespectMargin,
    tileDisplay: const TileDisplay.fadeIn(duration: Duration(milliseconds: 120)),
    tileProvider: tileProvider ?? CachedTileProvider(),
  );
}
