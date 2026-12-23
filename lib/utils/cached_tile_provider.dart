import 'package:cached_network_image/cached_network_image.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:openfood_models/openfood_models.dart';

/// Matrice de couleur appliquant un mode sombre lisible sur les tuiles claires
/// (notamment OpenStreetMap sans clé API pour la carte Livreur).
const ColorFilter _darkMapColorFilter = ColorFilter.matrix(<double>[
  -0.2126 * 0.72, -0.7152 * 0.72, -0.0722 * 0.72, 0, 185,
  -0.2126 * 0.72, -0.7152 * 0.72, -0.0722 * 0.72, 0, 195,
  -0.2126 * 0.72, -0.7152 * 0.72, -0.0722 * 0.72, 0, 188,
  0, 0, 0, 1, 0,
]);

/// Fournisseur de tuiles avec cache mémoire + disque persistant via
/// `CachedNetworkImageProvider` et `User-Agent` conforme (requis par OSM).
class CachedTileProvider extends TileProvider {
  CachedTileProvider({Map<String, String>? headers})
      : super(
          headers: Map<String, String>.from(
            headers ?? {'User-Agent': MapConfigModel.defaultUserAgent},
          ),
        );

  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) {
    final url = getTileUrl(coordinates, options);
    return CachedNetworkImageProvider(
      url,
      headers: headers,
    );
  }
}

/// Construit une couche de tuiles configurée dynamiquement depuis [mapConfig].
/// Sans configuration (ou sans clé API pour un fournisseur qui l'exige),
/// bascule automatiquement sur OpenStreetMap sans filigrane "API Key required".
TileLayer buildOpenFoodTileLayer(
  BuildContext context, {
  bool dark = false,
  TileProvider? tileProvider,
  MapConfigModel? mapConfig,
}) {
  final spec = (mapConfig ?? MapConfigModel.defaults()).resolveTileSpec(
    dark: dark,
  );
  return TileLayer(
    key: ValueKey('${spec.urlTemplate}|${spec.needsDarkColorFilter}'),
    urlTemplate: spec.urlTemplate,
    subdomains: spec.subdomains,
    userAgentPackageName: 'openfood.app',
    retinaMode: spec.supportsRetina && RetinaMode.isHighDensity(context),
    maxNativeZoom: 19,
    keepBuffer: 4,
    panBuffer: 1,
    evictErrorTileStrategy: EvictErrorTileStrategy.notVisibleRespectMargin,
    tileDisplay: const TileDisplay.fadeIn(duration: Duration(milliseconds: 120)),
    tileProvider: tileProvider ?? CachedTileProvider(),
    tileBuilder: spec.needsDarkColorFilter
        ? (context, tileWidget, tile) => ColorFiltered(
              colorFilter: _darkMapColorFilter,
              child: tileWidget,
            )
        : null,
  );
}

/// Couche de tuiles réactive écoutant `settings/map_config` dans Firestore.
/// Tout changement de clé API depuis le portail Admin s'applique en direct
/// sur Android et iOS sans republier l'application sur les stores.
class OpenFoodTileLayer extends StatelessWidget {
  final bool dark;
  final TileProvider? tileProvider;
  final MapConfigModel? overrideConfig;

  const OpenFoodTileLayer({
    super.key,
    this.dark = false,
    this.tileProvider,
    this.overrideConfig,
  });

  @override
  Widget build(BuildContext context) {
    if (overrideConfig != null) {
      return buildOpenFoodTileLayer(
        context,
        dark: dark,
        tileProvider: tileProvider,
        mapConfig: overrideConfig,
      );
    }

    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('settings')
          .doc(MapConfigModel.firestoreDocId)
          .snapshots(),
      builder: (context, snapshot) {
        final cfg = (snapshot.hasData && snapshot.data!.exists)
            ? MapConfigModel.fromJson(snapshot.data!.data())
            : MapConfigModel.defaults();
        return buildOpenFoodTileLayer(
          context,
          dark: dark,
          tileProvider: tileProvider,
          mapConfig: cfg,
        );
      },
    );
  }
}
