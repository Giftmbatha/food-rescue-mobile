import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../providers/listing_provider.dart';
import '../../widgets/listing_image.dart';

class DiscoverScreen extends ConsumerWidget {
  const DiscoverScreen({super.key});

  @override
  Widget build(
      BuildContext context,
      WidgetRef ref,
      ) {
    final listings =
    ref.watch(listingsProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Discover'),
        actions: [
          IconButton(
            tooltip: 'Map view',
            onPressed: () => context.push('/ngo/map'),
            icon: const Icon(Icons.map_outlined),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(listingsProvider);
          await ref.read(
            listingsProvider.future,
          );
        },
        child: listings.when(
          loading: () => const Center(
            child: CircularProgressIndicator(),
          ),
          error: (error, _) => ListView(
            physics:
            const AlwaysScrollableScrollPhysics(),
            children: [
              const SizedBox(height: 150),
              Center(
                child: Text(
                  error.toString(),
                ),
              ),
            ],
          ),
          data: (items) {
            if (items.isEmpty) {
              return ListView(
                physics:
                const AlwaysScrollableScrollPhysics(),
                children: const [
                  SizedBox(height: 150),
                  Center(
                    child: Text(
                      'No food donations available.',
                    ),
                  ),
                ],
              );
            }

            return ListView.builder(
              padding:
              const EdgeInsets.all(16),
              itemCount: items.length,
              itemBuilder: (_, index) {
                final listing =
                items[index];

                return Card(
                  margin:
                  const EdgeInsets.only(
                    bottom: 12,
                  ),
                  clipBehavior:
                  Clip.antiAlias,
                  child: ListTile(
                    contentPadding:
                    const EdgeInsets.all(12),
                    leading: _listingImage(
                      listing.imageUrls,
                    ),
                    title: Text(
                      listing.title,
                      style: const TextStyle(
                        fontWeight:
                        FontWeight.bold,
                      ),
                    ),
                    subtitle: Padding(
                      padding:
                      const EdgeInsets.only(
                        top: 6,
                      ),
                      child: Text(
                        '${listing.quantityKg} kg • '
                            '${_formatCategory(listing.category)}\n'
                            '${listing.donorOrgName}',
                      ),
                    ),
                    trailing:
                    const Icon(
                      Icons
                          .arrow_forward_ios,
                      size: 16,
                    ),
                    onTap: () {
                      context.push(
                        '/ngo/discover/listing/${listing.id}',
                        extra: listing,
                      );
                    },
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _listingImage(
      List<String> imageUrls,
      ) {
    return ListingImage(
      imageUrls: imageUrls,
      width: 65,
      height: 65,
      borderRadius: 10,
      cacheWidth: 130,
    );
  }

  String _formatCategory(
      String category,
      ) {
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