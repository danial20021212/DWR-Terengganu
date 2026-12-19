import 'package:flutter/material.dart';

import '../models/site_location.dart';
import '../utils/format.dart';

/// Accuracy worse than this (in metres) shows a warning.
const poorAccuracyMetres = 30.0;

/// Shows the report's location, or what is happening while getting it.
class LocationBox extends StatelessWidget {
  const LocationBox({
    super.key,
    required this.location,
    required this.locating,
    required this.error,
    required this.preciseOff,
    required this.onOpenSettings,
  });

  final SiteLocation? location;
  final bool locating;
  final String? error;
  final bool preciseOff;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final loc = location;
    final accuracy = loc?.accuracy;
    final colors = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Location', style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 6),
          if (loc == null)
            const Text('Location not captured yet')
          else ...[
            _row('Lat', loc.lat.toStringAsFixed(6)),
            _row('Lng', loc.lng.toStringAsFixed(6)),
            _row('Accuracy',
                accuracy == null ? '—' : '± ${accuracy.toStringAsFixed(0)} m'),
            _row('Source', loc.source.label),
            _row('Time', formatDateTime(loc.capturedAt)),
          ],
          if (accuracy != null && accuracy > poorAccuracyMetres)
            _warning(
              context,
              'Low accuracy (± ${accuracy.toStringAsFixed(0)} m). You can keep '
              'it, or move to an open area and capture again.',
            ),
          if (preciseOff)
            _warning(
              context,
              'Precise Location is off, so the position is only approximate. '
              'Turn on Precise Location for this app in Settings.',
              action: TextButton(
                onPressed: onOpenSettings,
                child: const Text('Open Settings'),
              ),
            ),
          if (locating)
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  SizedBox.square(
                    dimension: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 8),
                  Text('Getting location...'),
                ],
              ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(error!, style: TextStyle(color: colors.error)),
            ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(width: 80, child: Text(label)),
            Expanded(child: Text(value)),
          ],
        ),
      );

  Widget _warning(BuildContext context, String text, {Widget? action}) =>
      Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.warning_amber, size: 18, color: Colors.orange),
                const SizedBox(width: 6),
                Expanded(child: Text(text)),
              ],
            ),
            ?action,
          ],
        ),
      );
}
