import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';
import 'package:geocoding/geocoding.dart';
import 'package:provider/provider.dart';
import '../providers/location_provider.dart';
import '../core/theme.dart';
import '../utils/cached_tile_provider.dart';
import '../utils/ui_feedback.dart';

class AddressPickerScreen extends StatefulWidget {
  const AddressPickerScreen({super.key});

  @override
  State<AddressPickerScreen> createState() => _AddressPickerScreenState();
}

class _AddressPickerScreenState extends State<AddressPickerScreen> {
  static const LatLng _defaultCenter = LatLng(14.6415, -61.0242); // Fort-de-France

  late final MapController _mapController;
  final CachedTileProvider _tileProvider = CachedTileProvider();
  final ValueNotifier<bool> _isDraggingNotifier = ValueNotifier<bool>(false);
  final TextEditingController _searchController = TextEditingController();

  LatLng _center = _defaultCenter;
  String _currentAddress = "Déplacez la carte pour choisir...";
  bool _isLoadingAddress = false;
  bool _isLocatingGps = false;
  Timer? _geocodeDebounce;
  int _geocodeSeq = 0;

  @override
  void dispose() {
    _geocodeDebounce?.cancel();
    _isDraggingNotifier.dispose();
    _searchController.dispose();
    _mapController.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _mapController = MapController();

    final loc = Provider.of<LocationProvider>(context, listen: false);
    if (loc.selectedAddress != null) {
      _center = LatLng(loc.selectedAddress!.latitude, loc.selectedAddress!.longitude);
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _updateAddress(_center);
    });
  }

  void _scheduleAddressLookup(LatLng position) {
    _geocodeDebounce?.cancel();
    _geocodeDebounce = Timer(const Duration(milliseconds: 450), () {
      if (!mounted) return;
      _updateAddress(position);
    });
  }

  Future<void> _updateAddress(LatLng position) async {
    final seq = ++_geocodeSeq;
    if (mounted) {
      setState(() => _isLoadingAddress = true);
    }
    try {
      final List<Placemark> placemarks = await placemarkFromCoordinates(
        position.latitude,
        position.longitude,
      );
      if (!mounted || seq != _geocodeSeq) return;
      if (placemarks.isNotEmpty) {
        final place = placemarks.first;
        final String street = (place.street ?? '').trim();
        final String locality = (place.locality ?? '').trim();
        String newAd = '';
        if (street.isNotEmpty && street != "Unnamed Road") {
          newAd = locality.isNotEmpty ? "$street, $locality" : street;
        } else {
          newAd = locality;
        }
        setState(() {
          _currentAddress = newAd.trim().isEmpty ? "Adresse inconnue" : newAd;
        });
      }
    } catch (_) {
      if (!mounted || seq != _geocodeSeq) return;
      setState(() => _currentAddress = "📍 Position sélectionnée");
    } finally {
      if (mounted && seq == _geocodeSeq) {
        setState(() => _isLoadingAddress = false);
      }
    }
  }

  Future<void> _centerOnMyLocation() async {
    if (_isLocatingGps) return;
    setState(() => _isLocatingGps = true);
    try {
      var perm = await Geolocator.checkPermission();
      if (perm == LocationPermission.denied) {
        perm = await Geolocator.requestPermission();
      }
      if (perm == LocationPermission.denied || perm == LocationPermission.deniedForever) {
        if (mounted) {
          UiFeedback.showWarning(
            context,
            "Activez la localisation pour centrer la carte sur votre position.",
          );
        }
        return;
      }
      final pos = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.high,
        timeLimit: const Duration(seconds: 6),
      ).catchError((_) async {
        final last = await Geolocator.getLastKnownPosition();
        if (last != null) return last;
        throw Exception('GPS indisponible');
      });
      if (!mounted) return;
      final target = LatLng(pos.latitude, pos.longitude);
      _center = target;
      _mapController.move(target, 16.0);
      await _updateAddress(target);
    } catch (_) {
      if (mounted) {
        UiFeedback.showWarning(context, "Position GPS introuvable pour le moment.");
      }
    } finally {
      if (mounted) setState(() => _isLocatingGps = false);
    }
  }

  Future<void> _searchAddress(String query) async {
    if (query.trim().isEmpty) return;

    FocusScope.of(context).unfocus();
    setState(() => _isLoadingAddress = true);

    try {
      final List<Location> locations = await locationFromAddress(query);
      if (!mounted) return;
      if (locations.isNotEmpty) {
        final loc = locations.first;
        final newPosition = LatLng(loc.latitude, loc.longitude);

        _center = newPosition;
        _mapController.move(newPosition, 16.0);
        await _updateAddress(newPosition);
      }
    } catch (_) {
      if (mounted) {
        UiFeedback.showError(
          context,
          "Adresse introuvable, essayez d'être plus précis.",
        );
      }
    } finally {
      if (mounted) setState(() => _isLoadingAddress = false);
    }
  }

  void _confirmLocation() {
    String label = "Domicile";
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return AlertDialog(
          backgroundColor: AppTheme.surface,
          title: const Text(
            "Nommer cette adresse",
            style: TextStyle(color: AppTheme.cream, fontWeight: FontWeight.bold),
          ),
          content: TextField(
            style: const TextStyle(color: AppTheme.cream),
            decoration: InputDecoration(
              hintText: "Ex : Domicile, Bureau, Amis...",
              hintStyle: const TextStyle(color: AppTheme.muted),
              filled: true,
              fillColor: AppTheme.surface3,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (v) => label = v,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text("Annuler", style: TextStyle(color: AppTheme.muted)),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: AppTheme.green),
              onPressed: () {
                if (label.trim().isEmpty) label = "Autre";
                final loc = Provider.of<LocationProvider>(context, listen: false);
                loc.addAddress(
                  label: label,
                  addressName: _currentAddress,
                  lat: _center.latitude,
                  lng: _center.longitude,
                );
                Navigator.pop(ctx);
                Navigator.pop(context);
                UiFeedback.showSuccess(
                  context,
                  "$label ajouté : $_currentAddress",
                );
              },
              child: const Text("Enregistrer", style: TextStyle(color: Colors.white)),
            ),
          ],
        );
      },
    );
  }

  void _handleMapEvent(MapEvent event) {
    if (event is MapEventMoveStart) {
      if (!_isDraggingNotifier.value) {
        _isDraggingNotifier.value = true;
      }
      _geocodeDebounce?.cancel();
    } else if (event is MapEventMove) {
      _center = event.camera.center;
    } else if (event is MapEventMoveEnd || event is MapEventFlingAnimationEnd) {
      _center = event.camera.center;
      if (_isDraggingNotifier.value) {
        _isDraggingNotifier.value = false;
      }
      _scheduleAddressLookup(_center);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppTheme.bg,
      appBar: AppBar(
        backgroundColor: AppTheme.surface,
        title: const Text(
          "Où livrer ?",
          style: TextStyle(color: AppTheme.cream, fontSize: 18, fontWeight: FontWeight.bold),
        ),
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: AppTheme.cream),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Stack(
        children: [
          // CARTE (isolée dans un RepaintBoundary pour éviter les repaints inutiles)
          RepaintBoundary(
            child: FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: _center,
                initialZoom: 15.0,
                minZoom: 5.0,
                maxZoom: 19.0,
                backgroundColor: const Color(0xFF161C17),
                interactionOptions: const InteractionOptions(
                  flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                ),
                onMapEvent: _handleMapEvent,
              ),
              children: [
                buildOpenFoodTileLayer(
                  context,
                  dark: false,
                  tileProvider: _tileProvider,
                ),
              ],
            ),
          ),

          // ÉPINGLE CENTRALE ROUGE (ne bloque pas les gestes tactiles et ne rebuild pas la carte)
          IgnorePointer(
            child: Center(
              child: ValueListenableBuilder<bool>(
                valueListenable: _isDraggingNotifier,
                builder: (context, isDragging, _) {
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    margin: EdgeInsets.only(bottom: isDragging ? 40 : 20),
                    child: Icon(
                      Icons.location_on,
                      size: isDragging ? 52 : 44,
                      color: AppTheme.redL,
                    ),
                  );
                },
              ),
            ),
          ),

          // BARRE DE RECHERCHE FLOTTANTE EN HAUT
          Positioned(
            top: 20,
            left: 20,
            right: 20,
            child: Container(
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(16),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.3),
                    blurRadius: 10,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: TextField(
                controller: _searchController,
                style: const TextStyle(color: AppTheme.cream),
                textInputAction: TextInputAction.search,
                onSubmitted: _searchAddress,
                decoration: InputDecoration(
                  hintText: "Saisissez une adresse...",
                  hintStyle: const TextStyle(color: AppTheme.muted),
                  prefixIcon: const Icon(Icons.search, color: AppTheme.muted),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.clear, color: AppTheme.muted),
                    onPressed: () {
                      _searchController.clear();
                      FocusScope.of(context).unfocus();
                    },
                  ),
                  border: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                ),
              ),
            ),
          ),

          // BOUTON RECENTRER SUR MA POSITION GPS
          Positioned(
            right: 20,
            bottom: 200,
            child: FloatingActionButton.small(
              heroTag: 'address_picker_gps',
              backgroundColor: AppTheme.surface,
              onPressed: _isLocatingGps ? null : _centerOnMyLocation,
              child: _isLocatingGps
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(color: AppTheme.greenXl, strokeWidth: 2),
                    )
                  : const Icon(Icons.my_location, color: AppTheme.greenXl),
            ),
          ),

          // CARTE FLOTTANTE EN BAS (Adresse + Bouton)
          Positioned(
            bottom: 30,
            left: 20,
            right: 20,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: AppTheme.surface,
                borderRadius: BorderRadius.circular(20),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.5),
                    blurRadius: 20,
                    offset: const Offset(0, 10),
                  ),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: AppTheme.green.withValues(alpha: 0.1),
                          shape: BoxShape.circle,
                        ),
                        child: _isLoadingAddress
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  color: AppTheme.greenXl,
                                  strokeWidth: 2,
                                ),
                              )
                            : const Icon(Icons.location_on, color: AppTheme.greenXl, size: 20),
                      ),
                      const SizedBox(width: 15),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              "Livrer à l'adresse suivante :",
                              style: TextStyle(color: AppTheme.muted, fontSize: 11),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _currentAddress,
                              style: const TextStyle(
                                color: AppTheme.cream,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  SizedBox(
                    width: double.infinity,
                    height: 50,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.green,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onPressed: _isLoadingAddress ? null : _confirmLocation,
                      child: const Text(
                        "Confirmer ma position",
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
