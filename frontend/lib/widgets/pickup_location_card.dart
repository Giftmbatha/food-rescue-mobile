import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/theme/app_colors.dart';

/// Builds a Google Maps directions link. Coordinates are preferred; when a
/// listing has no pinned location we fall back to the written address.
Uri buildPickupNavigationUri({
  required String address,
  double? latitude,
  double? longitude,
}) {
  final trimmedAddress = address.trim();
  final hasCoordinates =
      latitude != null && longitude != null;

  return Uri.https(
    'www.google.com',
    '/maps/dir/',
    {
      'api': '1',
      'destination': hasCoordinates
          ? '$latitude,$longitude'
          : (trimmedAddress.isEmpty
              ? 'pickup location'
              : trimmedAddress),
      'travelmode': 'driving',
    },
  );
}

/// Opens an installed maps application (or the browser) with directions to
/// the pickup point. Coordinates are preferred; the address is used as a
/// fallback for older listings that were created before coordinates existed.
Future<void> openPickupNavigation(
  BuildContext context, {
  required String address,
  double? latitude,
  double? longitude,
}) async {
  final messenger = ScaffoldMessenger.of(context);
  final uri = buildPickupNavigationUri(
    address: address,
    latitude: latitude,
    longitude: longitude,
  );

  try {
    final opened = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );

    if (!opened) {
      throw StateError(
        'No application accepted the navigation link.',
      );
    }
  } catch (_) {
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Could not open a maps application.',
        ),
      ),
    );
  }
}

/// Pickup map preview and navigation actions shared by claim and listing
/// screens.
class PickupLocationCard extends StatelessWidget {
  final String address;
  final double? latitude;
  final double? longitude;
  final String title;

  const PickupLocationCard({
    super.key,
    required this.address,
    this.latitude,
    this.longitude,
    this.title = 'Pickup Location',
  });

  bool get _hasCoordinates =>
      latitude != null && longitude != null;

  String get _addressLabel {
    final trimmed = address.trim();

    return trimmed.isEmpty
        ? 'Pickup address not provided.'
        : trimmed;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment:
            CrossAxisAlignment.stretch,
        children: [
          if (_hasCoordinates)
            SizedBox(
              height: 180,
              child: Stack(
                children: [
                  FlutterMap(
                    options: MapOptions(
                      initialCenter: LatLng(
                        latitude!,
                        longitude!,
                      ),
                      initialZoom: 15,
                      interactionOptions:
                          const InteractionOptions(
                        flags: InteractiveFlag.none,
                      ),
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
                            point: LatLng(
                              latitude!,
                              longitude!,
                            ),
                            width: 48,
                            height: 48,
                            child: Icon(
                              Icons.location_on,
                              size: 44,
                              color: AppColors.brandGreen,
                            ),
                          ),
                        ],
                      ),
                      SimpleAttributionLayer(
                        builder: (context) =>
                            const Text(
                          'OpenStreetMap contributors',
                        ),
                      ),
                    ],
                  ),
                  Positioned.fill(
                    child: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => _openMap(context),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment:
                  CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.location_on_outlined,
                      size: 20,
                      color:
                          theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  _addressLabel,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  _hasCoordinates
                      ? 'Lat ${latitude!.toStringAsFixed(5)}, '
                          'Lng ${longitude!.toStringAsFixed(5)}'
                      : 'This donation has no pinned map location. '
                          'Navigation will use the address above.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () =>
                            openPickupNavigation(
                          context,
                          address: _addressLabel,
                          latitude: latitude,
                          longitude: longitude,
                        ),
                        icon: const Icon(
                          Icons.directions,
                        ),
                        label: const Text(
                          'Navigate',
                        ),
                      ),
                    ),
                    if (_hasCoordinates) ...[
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () =>
                            _openMap(context),
                        icon: const Icon(
                          Icons.map_outlined,
                        ),
                        label: const Text('Map'),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  void _openMap(BuildContext context) {
    if (!_hasCoordinates) {
      return;
    }

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _PickupMapPage(
          address: _addressLabel,
          latitude: latitude!,
          longitude: longitude!,
        ),
      ),
    );
  }
}

class _PickupMapPage extends StatelessWidget {
  final String address;
  final double latitude;
  final double longitude;

  const _PickupMapPage({
    required this.address,
    required this.latitude,
    required this.longitude,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final point = LatLng(latitude, longitude);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Pickup location'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(40),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              16,
              0,
              16,
              10,
            ),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                address,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall,
              ),
            ),
          ),
        ),
      ),
      body: FlutterMap(
        options: MapOptions(
          initialCenter: point,
          initialZoom: 16,
          minZoom: 3,
          maxZoom: 19,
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
                point: point,
                width: 52,
                height: 52,
                child: Icon(
                  Icons.location_on,
                  size: 48,
                  color: AppColors.brandGreen,
                ),
              ),
            ],
          ),
          SimpleAttributionLayer(
            builder: (context) =>
                const Text('OpenStreetMap contributors'),
          ),
        ],
      ),
      floatingActionButton:
          FloatingActionButton.extended(
        onPressed: () => openPickupNavigation(
          context,
          address: address,
          latitude: latitude,
          longitude: longitude,
        ),
        icon: const Icon(Icons.directions),
        label: const Text('Navigate'),
      ),
    );
  }
}
