import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:geolocator/geolocator.dart';
import '../../../core/theme.dart';
import '../../../utils/cached_tile_provider.dart';

class LivreurMapView extends StatefulWidget {
  const LivreurMapView({super.key});

  @override
  State<LivreurMapView> createState() => _LivreurMapViewState();
}

class _LivreurMapViewState extends State<LivreurMapView> {
  static const LatLng _defaultCenter = LatLng(14.6415, -61.0242); // Martinique

  Position? _currentPosition;
  final MapController _mapController = MapController();
  final CachedTileProvider _tileProvider = CachedTileProvider();
  bool _isLocating = true;
  bool _gpsUnavailable = false;
  bool _hasCenteredOnce = false;

  @override
  void initState() {
    super.initState();
    _fetchPosition();
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  void _applyPosition(Position pos, {bool forceMove = false}) {
    if (!mounted) return;
    final target = LatLng(pos.latitude, pos.longitude);
    setState(() {
      _currentPosition = pos;
      _gpsUnavailable = false;
    });
    if (!_hasCenteredOnce || forceMove) {
      _hasCenteredOnce = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        try {
          _mapController.move(target, 15.0);
        } catch (_) {}
      });
    }
  }

  Future<void> _fetchPosition({bool forceMove = false}) async {
    if (mounted) {
      setState(() {
        _isLocating = true;
        _gpsUnavailable = false;
      });
    }

    // 1. Centrage instantané sur la dernière position connue si disponible
    try {
      final lastKnown = await Geolocator.getLastKnownPosition();
      if (lastKnown != null) {
        _applyPosition(lastKnown, forceMove: forceMove);
      }
    } catch (_) {}

    // 2. Affinage sur la position GPS courante sans bloquer l'affichage de la carte
    try {
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        if (mounted) {
          setState(() {
            _isLocating = false;
            _gpsUnavailable = _currentPosition == null;
          });
        }
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 6),
      );
      _applyPosition(position, forceMove: true);
    } catch (_) {
      if (mounted && _currentPosition == null) {
        setState(() => _gpsUnavailable = true);
      }
    } finally {
      if (mounted) {
        setState(() => _isLocating = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final initialPoint = _currentPosition != null
        ? LatLng(_currentPosition!.latitude, _currentPosition!.longitude)
        : _defaultCenter;

    return Scaffold(
      backgroundColor: AppTheme.bg,
      body: Stack(
        children: [
          RepaintBoundary(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: initialPoint,
                initialZoom: _currentPosition != null ? 15.0 : 12.5,
                minZoom: 5.0,
                maxZoom: 19.0,
                backgroundColor: const Color(0xFF0B110D),
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
              ),
              children: [
                buildOpenFoodTileLayer(
                  context,
                  dark: true,
                  tileProvider: _tileProvider,
                ),
                if (_currentPosition != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: LatLng(
                          _currentPosition!.latitude,
                          _currentPosition!.longitude,
                        ),
                        width: 50,
                        height: 50,
                        child: Container(
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: const Color(0xFF0EA5E9).withValues(alpha: 0.2),
                          ),
                          child: Center(
                            child: Container(
                              width: 20,
                              height: 20,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: const Color(0xFF0EA5E9),
                                border: Border.all(color: Colors.white, width: 2),
                                boxShadow: const [
                                  BoxShadow(
                                    color: Color(0xFF0EA5E9),
                                    blurRadius: 10,
                                    spreadRadius: 2,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
          ),

          // Header Overlay
          Positioned(
            top: MediaQuery.of(context).padding.top + 10,
            left: 20,
            right: 20,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              decoration: BoxDecoration(
                color: AppTheme.surface.withValues(alpha: 0.92),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppTheme.border2),
              ),
              child: Row(
                children: [
                  const Icon(Icons.map_outlined, color: AppTheme.greenXl),
                  const SizedBox(width: 12),
                  const Expanded(
                    child: Text(
                      "Secteur d'Activité",
                      style: TextStyle(
                        color: AppTheme.cream,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  if (_isLocating)
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        color: AppTheme.greenXl,
                        strokeWidth: 2,
                      ),
                    )
                  else if (_gpsUnavailable)
                    GestureDetector(
                      onTap: () => _fetchPosition(forceMove: true),
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.gps_off, color: Colors.orangeAccent, size: 16),
                          SizedBox(width: 4),
                          Text(
                            "Réessayer GPS",
                            style: TextStyle(
                              color: Colors.orangeAccent,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),

          // Bouton Recentrer
          Positioned(
            bottom: 120,
            right: 20,
            child: FloatingActionButton(
              heroTag: 'livreur_map_recenter',
              backgroundColor: AppTheme.surface2,
              onPressed: () {
                if (_currentPosition != null) {
                  _mapController.move(
                    LatLng(_currentPosition!.latitude, _currentPosition!.longitude),
                    15.0,
                  );
                } else {
                  _fetchPosition(forceMove: true);
                }
              },
              child: const Icon(Icons.my_location, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
