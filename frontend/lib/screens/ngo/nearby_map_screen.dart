import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/utils/geo_utils.dart';
import '../../models/listing_model.dart';
import '../../providers/listing_provider.dart';
import '../../providers/location_provider.dart';
import '../../providers/ngo_provider.dart';
import '../../services/location_service.dart';
import '../../widgets/listing_image.dart';

/// Map of available donations around the NGO.
class NearbyMapScreen extends ConsumerStatefulWidget {
  const NearbyMapScreen({super.key});

  @override
  ConsumerState<NearbyMapScreen> createState() =>
      _NearbyMapScreenState();
}

class _NearbyMapScreenState
    extends ConsumerState<NearbyMapScreen> {
  static const double _defaultRadiusMeters = 5000;
  static const double _defaultZoom = 13;

  final MapController _mapController = MapController();

  bool _locating = true;
  bool _usingFallback = false;
  LocationResult? _location;
  double _radiusMeters = _defaultRadiusMeters;
  ListingModel? _selected;

  @override
  void initState() {
    super.initState();

    _locate();
  }

  @override
  void dispose() {
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    setState(() {
      _locating = true;
      _selected = null;
      _usingFallback = false;
    });

    var result = await ref
        .read(locationServiceProvider)
        .getCurrentLocation();

    if (!result.hasPosition) {
      final fallback = await _organisationLocation();

      if (fallback != null) {
        result = fallback;

        if (mounted) {
          setState(() {
            _usingFallback = true;
          });
        }
      }
    }

    if (!mounted) {
      return;
    }

    setState(() {
      _location = result;
      _locating = false;
    });

    _moveTo(result);
  }

  Future<LocationResult?> _organisationLocation() async {
    final profile =
        await ref.read(ngoRepositoryProvider).getMyProfile();

    final latitude = profile?.latitude;
    final longitude = profile?.longitude;

    if (latitude == null || longitude == null) {
      return null;
    }

    return LocationResult.success(
      latitude: latitude,
      longitude: longitude,
    );
  }

  void _moveTo(LocationResult result) {
    if (!result.hasPosition) {
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }

      _mapController.move(
        LatLng(
          result.latitude!,
          result.longitude!,
        ),
        _defaultZoom,
      );
    });
  }

  Future<void> _refresh() async {
    if (_locating) {
      return;
    }

    await _locate();

    final location = _location;

    if (location != null && location.hasPosition) {
      ref.invalidate(
        nearbyListingsProvider((
          latitude: location.latitude!,
          longitude: location.longitude!,
          distanceMeters: _radiusMeters,
        )),
      );
    }
  }

  void _setRadius(double radiusMeters) {
    if (radiusMeters == _radiusMeters) {
      return;
    }

    setState(() {
      _radiusMeters = radiusMeters;
      _selected = null;
    });

    final location = _location;

    if (location != null && location.hasPosition) {
      ref.invalidate(
        nearbyListingsProvider((
          latitude: location.latitude!,
          longitude: location.longitude!,
          distanceMeters: radiusMeters,
        )),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Nearby donations'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _locating ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _buildBody(context),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_locating && _location == null) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Finding your location...'),
          ],
        ),
      );
    }

    final location = _location;

    if (location == null || !location.hasPosition) {
      return _buildLocationError(
        context,
        location,
      );
    }

    return _buildMap(
      context,
      location,
    );
  }

  Widget _buildMap(
    BuildContext context,
    LocationResult location,
  ) {
    final latitude = location.latitude!;
    final longitude = location.longitude!;
    final center = LatLng(latitude, longitude);

    final nearbyAsync = ref.watch(
      nearbyListingsProvider((
        latitude: latitude,
        longitude: longitude,
        distanceMeters: _radiusMeters,
      )),
    );

    final listings = nearbyAsync.value ??
        const <ListingModel>[];

    final withCoordinates = listings
        .where(
          (listing) =>
              listing.pickupLatitude != null &&
              listing.pickupLongitude != null,
        )
        .toList();

    return Stack(
      children: [
        FlutterMap(
          mapController: _mapController,
          options: MapOptions(
            initialCenter: center,
            initialZoom: _defaultZoom,
            minZoom: 3,
            maxZoom: 18,
            onTap: (_, __) {
              if (_selected != null) {
                setState(() {
                  _selected = null;
                });
              }
            },
          ),
          children: [
            TileLayer(
              urlTemplate:
                  'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName:
                  'com.example.food_rescue_mobile',
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: center,
                  width: 30,
                  height: 30,
                  child: const _UserMarker(),
                ),
                for (final listing in withCoordinates)
                  Marker(
                    point: LatLng(
                      listing.pickupLatitude!,
                      listing.pickupLongitude!,
                    ),
                    width: 44,
                    height: 44,
                    child: _ListingMarker(
                      onTap: () => _selectListing(listing),
                    ),
                  ),
              ],
            ),
            SimpleAttributionLayer(
              builder: (context) => const Text(
                'OpenStreetMap contributors',
              ),
            ),
          ],
        ),
        if (nearbyAsync.isLoading)
          const Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: LinearProgressIndicator(
              minHeight: 3,
            ),
          ),
        Positioned(
          top: 12,
          left: 12,
          right: 12,
          child: _buildRadiusBar(),
        ),
        if (_usingFallback)
          Positioned(
            top: 64,
            left: 12,
            right: 12,
            child: _buildFallbackBanner(context),
          ),
        if (nearbyAsync.hasError)
          Positioned(
            top: _usingFallback ? 116 : 64,
            left: 12,
            right: 12,
            child: _buildErrorBanner(
              context,
              nearbyAsync.error!,
            ),
          ),
        if (!nearbyAsync.isLoading &&
            !nearbyAsync.hasError &&
            withCoordinates.isEmpty)
          Positioned(
            left: 12,
            right: 12,
            bottom: _selected == null ? 24 : 150,
            child: _buildEmptyBanner(context),
          ),
        if (_selected != null)
          Positioned(
            left: 12,
            right: 12,
            bottom: 16,
            child: _buildSelectedCard(
              context,
              _selected!,
              location,
            ),
          ),
      ],
    );
  }

  Widget _buildRadiusBar() {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: 12,
          vertical: 8,
        ),
        child: Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Icon(
              Icons.radar,
              size: 20,
            ),
            const SizedBox(width: 4),
            for (final radius in const [
              5000.0,
              10000.0,
              25000.0,
            ])
              ChoiceChip(
                label: Text(
                  '${(radius / 1000).round()} km',
                ),
                selected: _radiusMeters == radius,
                onSelected: (_) => _setRadius(radius),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildFallbackBanner(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(
              Icons.business_outlined,
              color: theme
                  .colorScheme.onSecondaryContainer,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Showing your organisation\'s saved location. '
                'Allow location access for results around you.',
                style: TextStyle(
                  color: theme
                      .colorScheme.onSecondaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildErrorBanner(
    BuildContext context,
    Object error,
  ) {
    final theme = Theme.of(context);

    return Card(
      margin: EdgeInsets.zero,
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          12,
          10,
          4,
          10,
        ),
        child: Row(
          children: [
            Icon(
              Icons.cloud_off_outlined,
              color: theme.colorScheme.onErrorContainer,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Could not load nearby donations.\n$error',
                style: TextStyle(
                  color:
                      theme.colorScheme.onErrorContainer,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Try again',
              onPressed: _refresh,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyBanner(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 4,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          children: [
            Icon(
              Icons.search_off,
              color: theme.colorScheme.outline,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'No donations with a pickup location within '
                '${(_radiusMeters / 1000).round()} km. '
                'Try a wider radius.',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSelectedCard(
    BuildContext context,
    ListingModel listing,
    LocationResult location,
  ) {
    final theme = Theme.of(context);

    return Card(
      margin: EdgeInsets.zero,
      elevation: 8,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(
          crossAxisAlignment:
              CrossAxisAlignment.start,
          children: [
            ListingImage(
              imageUrls: listing.imageUrls,
              width: 72,
              height: 72,
              borderRadius: 10,
              cacheWidth: 144,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment:
                    CrossAxisAlignment.start,
                children: [
                  Text(
                    listing.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${listing.quantityKg} kg • '
                    '${_formatCategory(listing.category)}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Row(
                    children: [
                      Icon(
                        Icons.near_me_outlined,
                        size: 14,
                        color:
                            theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _distanceLabel(
                          listing,
                          location,
                        ),
                        style: theme
                            .textTheme.bodySmall
                            ?.copyWith(
                          color: theme
                              .colorScheme.primary,
                          fontWeight:
                              FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: () {
                context.push(
                  '/ngo/discover/listing/${listing.id}',
                  extra: listing,
                );
              },
              child: const Text('Details'),
            ),
          ],
        ),
      ),
    );
  }

  String _distanceLabel(
    ListingModel listing,
    LocationResult location,
  ) {
    final distance = distanceInMeters(
      fromLatitude: location.latitude!,
      fromLongitude: location.longitude!,
      toLatitude: listing.pickupLatitude!,
      toLongitude: listing.pickupLongitude!,
    );

    return '${formatDistance(distance)} away';
  }

  Widget _buildLocationError(
    BuildContext context,
    LocationResult? location,
  ) {
    final theme = Theme.of(context);
    final failure = location?.failure;

    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const SizedBox(height: 60),
        Icon(
          failure ==
                  LocationFailureReason.serviceDisabled
              ? Icons.location_off_outlined
              : Icons.location_disabled_outlined,
          size: 60,
          color: theme.colorScheme.error,
        ),
        const SizedBox(height: 16),
        Text(
          'Location unavailable',
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall
              ?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          location?.message ??
              'We could not determine your current location.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 24),
        Center(
          child: FilledButton.tonalIcon(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
            label: const Text('Try again'),
          ),
        ),
        if (failure ==
            LocationFailureReason.permissionDeniedForever)
          Center(
            child: TextButton.icon(
              onPressed: () => ref
                  .read(locationServiceProvider)
                  .openAppSettings(),
              icon: const Icon(Icons.settings),
              label: const Text('Open app settings'),
            ),
          ),
        if (failure ==
            LocationFailureReason.serviceDisabled)
          Center(
            child: TextButton.icon(
              onPressed: () => ref
                  .read(locationServiceProvider)
                  .openLocationSettings(),
              icon: const Icon(Icons.location_on_outlined),
              label: const Text(
                'Open location settings',
              ),
            ),
          ),
      ],
    );
  }

  void _selectListing(ListingModel listing) {
    setState(() {
      _selected = listing;
    });

    _mapController.move(
      LatLng(
        listing.pickupLatitude!,
        listing.pickupLongitude!,
      ),
      15,
    );
  }

  String _formatCategory(String category) {
    return category
        .replaceAll('_', ' ')
        .split(' ')
        .map(
          (word) {
        if (word.isEmpty) {
          return word;
        }

        return word[0].toUpperCase() +
            word.substring(1).toLowerCase();
      },
    )
        .join(' ');
  }
}

class _UserMarker extends StatelessWidget {
  const _UserMarker();

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;

    return Container(
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color.withValues(alpha: 0.2),
      ),
      alignment: Alignment.center,
      child: Container(
        width: 12,
        height: 12,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: color,
          border: Border.all(
            color: Colors.white,
            width: 2,
          ),
        ),
      ),
    );
  }
}

class _ListingMarker extends StatelessWidget {
  const _ListingMarker({
    required this.onTap,
  });

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;

    return GestureDetector(
      onTap: onTap,
      child: Icon(
        Icons.location_on,
        size: 42,
        color: color,
        shadows: const [
          Shadow(
            color: Colors.black45,
            blurRadius: 4,
          ),
        ],
      ),
    );
  }
}
