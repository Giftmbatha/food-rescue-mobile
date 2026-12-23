import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/geo_utils.dart';
import '../../models/listing_model.dart';
import '../../providers/connectivity_provider.dart';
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
  bool _offline = false;
  int _tileErrors = 0;
  LocationFailureReason? _fallbackReason;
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
      _offline = false;
      _tileErrors = 0;
      _selected = null;
      _usingFallback = false;
      _fallbackReason = null;
    });

    var result = await ref
        .read(locationServiceProvider)
        .getCurrentLocation();

    if (!result.hasPosition) {
      final failure = result.failure;
      final fallback = await _organisationLocation();

      if (fallback != null) {
        result = fallback;

        if (mounted) {
          setState(() {
            _usingFallback = true;
            _fallbackReason = failure;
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

    if (result.hasPosition) {
      await _refreshConnectivity();
    }

    _moveTo(result);
  }

  Future<void> _refreshConnectivity() async {
    final connected =
        await ref.read(connectivityServiceProvider).hasConnection();

    if (!mounted) {
      return;
    }

    final offline = !connected;

    if (_offline == offline) {
      return;
    }

    setState(() {
      _offline = offline;
      if (!offline) {
        _tileErrors = 0;
      }
    });
  }

  /// Switch to the cached-list fallback when OSM tiles cannot be fetched
  /// (for example connected to Wi-Fi with no internet access).
  void _handleTileError() {
    _tileErrors++;

    if (!mounted || _offline || _tileErrors < 2) {
      return;
    }

    setState(() {
      _offline = true;
      _selected = null;
    });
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
      // The map widget is not mounted while the offline list fallback is
      // shown, so only move the camera when the map is on screen.
      if (!mounted || _offline) {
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

  Future<void> _openAppSettings() async {
    await ref
        .read(locationServiceProvider)
        .openAppSettings();
  }

  Future<void> _openLocationSettings() async {
    await ref
        .read(locationServiceProvider)
        .openLocationSettings();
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

    if (_offline) {
      return _buildOfflineBody(
        context,
        location,
        nearbyAsync,
        withCoordinates,
      );
    }

    final hasStatusBanner =
        _usingFallback || location.fromLastKnown;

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
              errorTileCallback: (_, __, ___) => _handleTileError(),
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
          )
        else if (location.fromLastKnown)
          Positioned(
            top: 64,
            left: 12,
            right: 12,
            child: _buildLastKnownBanner(context),
          ),
        if (nearbyAsync.hasError)
          Positioned(
            top: hasStatusBanner ? 116 : 64,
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

  Widget _buildOfflineBody(
    BuildContext context,
    LocationResult location,
    AsyncValue<List<ListingModel>> nearbyAsync,
    List<ListingModel> listings,
  ) {
    final sorted = List<ListingModel>.of(listings)
      ..sort((a, b) {
        final distanceA = distanceInMeters(
          fromLatitude: location.latitude!,
          fromLongitude: location.longitude!,
          toLatitude: a.pickupLatitude!,
          toLongitude: a.pickupLongitude!,
        );
        final distanceB = distanceInMeters(
          fromLatitude: location.latitude!,
          fromLongitude: location.longitude!,
          toLatitude: b.pickupLatitude!,
          toLongitude: b.pickupLongitude!,
        );
        return distanceA.compareTo(distanceB);
      });

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: _buildRadiusBar(),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: _bannerCard(
            background: AppColors.warningSoft,
            child: Row(
              children: [
                const Icon(
                  Icons.cloud_off_outlined,
                  size: 20,
                  color: AppColors.amber,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Map unavailable offline',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: AppColors.ink,
                        ),
                      ),
                      SizedBox(height: 2),
                      Text(
                        'Showing cached donations nearby.',
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.35,
                          color: AppColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: _refresh,
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.amber,
                    textStyle: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  child: const Text('Retry'),
                ),
              ],
            ),
          ),
        ),
        if (nearbyAsync.isLoading)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: LinearProgressIndicator(minHeight: 3),
          ),
        if (nearbyAsync.hasError)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
            child: _buildErrorBanner(
              context,
              nearbyAsync.error!,
            ),
          ),
        Expanded(
          child: sorted.isEmpty
              ? _buildOfflineEmpty()
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                  itemCount: sorted.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    return _buildOfflineListingTile(
                      context,
                      sorted[index],
                      location,
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildOfflineEmpty() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              size: 40,
              color: AppColors.muted,
            ),
            const SizedBox(height: 12),
            Text(
              'No cached donations with a pickup location within '
              '${(_radiusMeters / 1000).round()} km. '
              'Reconnect and refresh to save nearby donations, or try a '
              'wider radius.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 13,
                height: 1.45,
                color: AppColors.muted,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOfflineListingTile(
    BuildContext context,
    ListingModel listing,
    LocationResult location,
  ) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          context.push(
            '/ngo/discover/listing/${listing.id}',
            extra: listing,
          );
        },
        child: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.outline),
          ),
          child: Row(
            children: [
              ListingImage(
                imageUrls: listing.imageUrls,
                width: 62,
                height: 62,
                borderRadius: 12,
                cacheWidth: 124,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      listing.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${listing.quantityKg} kg • '
                      '${_formatCategory(listing.category)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        const Icon(
                          Icons.near_me_outlined,
                          size: 14,
                          color: AppColors.brandGreen,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            _distanceLabel(listing, location),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: AppColors.brandGreen,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(
                Icons.chevron_right_rounded,
                color: AppColors.muted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRadiusBar() {
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: 12,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.outline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Icon(
            Icons.radar_rounded,
            size: 19,
            color: AppColors.brandGreen,
          ),
          const SizedBox(width: 2),
          for (final radius in const [
            5000.0,
            10000.0,
            25000.0,
          ])
            _radiusChip(radius),
        ],
      ),
    );
  }

  Widget _radiusChip(double radius) {
    final selected = _radiusMeters == radius;

    return ChoiceChip(
      label: Text('${(radius / 1000).round()} km'),
      selected: selected,
      showCheckmark: false,
      onSelected: (_) => _setRadius(radius),
      selectedColor: AppColors.brandGreen,
      backgroundColor: AppColors.surface,
      shape: StadiumBorder(
        side: BorderSide(
          color: selected
              ? AppColors.brandGreen
              : AppColors.outline,
        ),
      ),
      labelStyle: TextStyle(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: selected ? Colors.white : AppColors.ink,
      ),
      padding: const EdgeInsets.symmetric(
        horizontal: 9,
        vertical: 5,
      ),
      visualDensity: VisualDensity.compact,
    );
  }

  Widget _buildFallbackBanner(BuildContext context) {
    final reason = _fallbackReason;

    final message = switch (reason) {
      LocationFailureReason.serviceDisabled =>
        'Location services are off. Showing your organisation\'s '
            'saved location.',
      LocationFailureReason.permissionDenied ||
      LocationFailureReason.permissionDeniedForever =>
        'Location permission is off. Showing your organisation\'s '
            'saved location.',
      LocationFailureReason.unavailable =>
        'No GPS fix. Showing your organisation\'s saved location.',
      null =>
        'Showing your organisation\'s saved location.',
    };

    final (actionLabel, action) = switch (reason) {
      LocationFailureReason.serviceDisabled =>
        ('Settings', _openLocationSettings),
      LocationFailureReason.permissionDenied =>
        ('Allow', _refresh),
      LocationFailureReason.permissionDeniedForever =>
        ('Settings', _openAppSettings),
      _ => ('Retry', _refresh),
    };

    return _bannerCard(
      background: AppColors.warningSoft,
      child: Row(
        children: [
          const Icon(
            Icons.business_outlined,
            size: 20,
            color: AppColors.amber,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppColors.ink,
              ),
            ),
          ),
          TextButton(
            onPressed: action,
            style: TextButton.styleFrom(
              foregroundColor: AppColors.amber,
              textStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: Text(actionLabel),
          ),
        ],
      ),
    );
  }

  Widget _buildLastKnownBanner(BuildContext context) {
    return _bannerCard(
      background: AppColors.warningSoft,
      child: const Row(
        children: [
          Icon(
            Icons.history_rounded,
            size: 20,
            color: AppColors.amber,
          ),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Showing your last known location. '
              'Turn on GPS or move near a window for an exact '
              'position.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppColors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorBanner(
    BuildContext context,
    Object error,
  ) {
    return _bannerCard(
      background: AppColors.dangerSoft,
      child: Row(
        children: [
          const Icon(
            Icons.cloud_off_outlined,
            size: 20,
            color: AppColors.danger,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Could not load nearby donations.\n$error',
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppColors.danger,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Try again',
            onPressed: _refresh,
            color: AppColors.danger,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyBanner(BuildContext context) {
    return _bannerCard(
      background: AppColors.surface,
      elevated: true,
      child: Row(
        children: [
          const Icon(
            Icons.search_off_rounded,
            size: 20,
            color: AppColors.muted,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'No donations with a pickup location within '
              '${(_radiusMeters / 1000).round()} km. '
              'Try a wider radius.',
              style: const TextStyle(
                fontSize: 12.5,
                height: 1.4,
                color: AppColors.ink,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bannerCard({
    required Color background,
    required Widget child,
    bool elevated = false,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: elevated
              ? AppColors.outline
              : background,
        ),
        boxShadow: elevated
            ? [
                BoxShadow(
                  color:
                      Colors.black.withValues(alpha: 0.08),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ]
            : null,
      ),
      child: child,
    );
  }

  Widget _buildSelectedCard(
    BuildContext context,
    ListingModel listing,
    LocationResult location,
  ) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.outline),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.12),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: ListingImage(
              imageUrls: listing.imageUrls,
              width: 72,
              height: 72,
              borderRadius: 12,
              cacheWidth: 144,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  listing.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.2,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '${listing.quantityKg} kg • '
                  '${_formatCategory(listing.category)}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.muted,
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    const Icon(
                      Icons.near_me_outlined,
                      size: 14,
                      color: AppColors.brandGreen,
                    ),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _distanceLabel(
                          listing,
                          location,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: AppColors.brandGreen,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton(
            onPressed: () {
              context.push(
                '/ngo/discover/listing/${listing.id}',
                extra: listing,
              );
            },
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 38),
              padding: const EdgeInsets.symmetric(
                horizontal: 14,
              ),
              textStyle: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            child: const Text('Details'),
          ),
        ],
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
    final failure = location?.failure;

    return ListView(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
      children: [
        const SizedBox(height: 60),
        Center(
          child: Container(
            width: 84,
            height: 84,
            decoration: const BoxDecoration(
              color: AppColors.warningSoft,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.location_off_outlined,
              size: 38,
              color: AppColors.gold,
            ),
          ),
        ),
        const SizedBox(height: 18),
        const Text(
          'Location unavailable',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            letterSpacing: -0.4,
            color: AppColors.ink,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          location?.message ??
              'We could not determine your current location.',
          textAlign: TextAlign.center,
          style: const TextStyle(
            fontSize: 13.5,
            height: 1.5,
            color: AppColors.muted,
          ),
        ),
        const SizedBox(height: 24),
        SizedBox(
          height: 50,
          child: FilledButton.icon(
            onPressed: _refresh,
            icon: const Icon(Icons.refresh_rounded),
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
              icon: const Icon(Icons.settings_outlined),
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
              icon: const Icon(
                Icons.location_on_outlined,
              ),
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
