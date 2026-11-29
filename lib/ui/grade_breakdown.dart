import 'package:material_ui/material_ui.dart';
import '../core/calculator.dart';
import '../core/store.dart';
import 'shared.dart';

class GradeBreakdown extends StatelessWidget {
  final GradeResult result;
  final AppStore store;
  const GradeBreakdown({super.key, required this.result, required this.store});
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      for (final c in result.categories)
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${store.t(c.kind.name)} · ${store.t('categoryTotal')}',
                style: Theme.of(context).textTheme.labelLarge,
              ),
              Text(
                c.contribution == null
                    ? '— / ${points(c.weight)}%'
                    : '${points(c.earned)} / ${points(c.maximum)} × ${points(c.weight)}% = ${c.contribution!.toStringAsFixed(1)}%',
                key: ValueKey('contribution-${c.kind.name}'),
              ),
              const SizedBox(height: 6),
              LinearProgressIndicator(
                value: (c.percent ?? 0) / 100,
                minHeight: 6,
                borderRadius: BorderRadius.circular(8),
              ),
            ],
          ),
        ),
      Text(
        '${store.t('weightedTotal')}: ${result.categories.map((c) => c.contribution == null ? '—' : c.contribution!.toStringAsFixed(1)).join(' + ')} = ${result.percent.toStringAsFixed(1)}%',
        key: const ValueKey('contribution-sum'),
      ),
      if (!result.complete) ...[
        const SizedBox(height: 8),
        Text(
          store.t('incomplete'),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ],
  );
}
