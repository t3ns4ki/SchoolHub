import 'package:material_ui/material_ui.dart';
import '../core/store.dart';
import 'shared.dart';

class SyncStatus extends StatelessWidget {
  final AppStore store;
  final VoidCallback refresh;
  const SyncStatus({super.key, required this.store, required this.refresh});
  @override
  Widget build(BuildContext context) {
    final s = store, c = Theme.of(context).colorScheme;
    if (s.diary == null || (!s.onlineSource && s.source != 'manual')) {
      return const SizedBox.shrink();
    }
    final stale =
        s.syncError != null ||
        (s.importedAt != null &&
            DateTime.now().difference(s.importedAt!) >
                const Duration(hours: 1));
    return Container(
      key: const ValueKey('sync-status'),
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: s.syncError != null ? c.errorContainer : c.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Icon(
            stale ? Icons.update : Icons.cloud_done_outlined,
            size: 20,
            color: s.syncError != null
                ? c.onErrorContainer
                : c.onSurfaceVariant,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  s.importedAt == null
                      ? s.t('neverSynced')
                      : '${s.t('lastSync')}: ${dateLabel(s.importedAt!, s)} · ${timeLabel(s.importedAt!)}',
                  style: Theme.of(context).textTheme.labelMedium,
                ),
                if (stale)
                  Text(
                    s.t('cachedMayBeStale'),
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                if (s.syncError != null)
                  Text(
                    s.t(s.syncError!),
                    style: TextStyle(color: c.onErrorContainer),
                  ),
              ],
            ),
          ),
          if (s.syncError != null)
            IconButton(
              tooltip: s.t('retry'),
              onPressed: s.busy ? null : refresh,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
    );
  }
}
