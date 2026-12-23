import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../repositories/sync_repository.dart';
import '../services/api_service.dart';
import 'cache_provider.dart';

final syncRepositoryProvider = Provider<SyncRepository>((ref) {
  return SyncRepository(
    ApiService(),
    cache: ref.watch(cacheLookupProvider),
  );
});
