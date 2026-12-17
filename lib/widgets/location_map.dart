import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

/// Used as the start of the "Pin on Map" dialog when the report has no
/// location yet (Kuala Terengganu).
const _defaultCenter = LatLng(5.3302, 103.1408);

/// OpenStreetMap tiles. They need internet. When a tile fails to load,
/// [onTileError] is called; the map itself keeps working (pin stays visible).
TileLayer _osmTiles(VoidCallback onTileError) => TileLayer(
      urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
      userAgentPackageName: 'my.dwrterengganu.dwr_terengganu',
      errorTileCallback: (tile, error, stackTrace) => onTileError(),
    );

/// Required by the OpenStreetMap tile usage policy; always visible.
final _osmAttribution = SimpleAttributionLayer.singleLink(
  text: '© OpenStreetMap contributors',
);

Marker _pin(LatLng point) => Marker(
      point: point,
      width: 48,
      height: 48,
      alignment: Alignment.topCenter, // the tip of the pin sits on the point
      child: const Icon(Icons.location_pin, size: 48, color: Colors.red),
    );

/// Small grey note shown on top of a map when tiles cannot load.
class _NeedsInternetNote extends StatelessWidget {
  const _NeedsInternetNote();

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: Container(
          margin: const EdgeInsets.all(8),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: Colors.black87,
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Text(
            'Map needs internet',
            style: TextStyle(color: Colors.white),
          ),
        ),
      );
}

/// Tracks failed tile loads and shows the "Map needs internet" note.
mixin _TileErrorState<T extends StatefulWidget> on State<T> {
  bool tilesFailed = false;

  void onTileError() {
    if (tilesFailed) return;
    tilesFailed = true;
    // May be reported while the map is building, so update afterwards.
    scheduleMicrotask(() {
      if (mounted) setState(() {});
    });
  }
}

/// Read-only map zoomed in on a report's location, with a pin.
/// Re-centres when [lat]/[lng] change.
class LocationMap extends StatefulWidget {
  const LocationMap({super.key, required this.lat, required this.lng});

  final double lat;
  final double lng;

  @override
  State<LocationMap> createState() => _LocationMapState();
}

class _LocationMapState extends State<LocationMap>
    with _TileErrorState<LocationMap> {
  @override
  void didUpdateWidget(LocationMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.lat != widget.lat || oldWidget.lng != widget.lng) {
      tilesFailed = false; // try the network again for the new place
    }
  }

  @override
  Widget build(BuildContext context) {
    final point = LatLng(widget.lat, widget.lng);
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        height: 200,
        child: Stack(
          children: [
            FlutterMap(
              // A new key per location rebuilds the map centred on it.
              key: ValueKey(point),
              options: MapOptions(
                initialCenter: point,
                initialZoom: 17,
                // Fixed view, so the page can scroll over it.
                interactionOptions:
                    const InteractionOptions(flags: InteractiveFlag.none),
              ),
              children: [
                _osmTiles(onTileError),
                MarkerLayer(markers: [_pin(point)]),
                _osmAttribution,
              ],
            ),
            if (tilesFailed) const _NeedsInternetNote(),
          ],
        ),
      ),
    );
  }
}

/// Opens a full-screen map. The user taps to place a pin, then confirms.
/// Returns the chosen point, or null if cancelled.
Future<LatLng?> showPinOnMapDialog(BuildContext context, {LatLng? start}) {
  return showDialog<LatLng>(
    context: context,
    builder: (_) => Dialog.fullscreen(child: _PinOnMapDialog(start: start)),
  );
}

class _PinOnMapDialog extends StatefulWidget {
  const _PinOnMapDialog({this.start});
  final LatLng? start;

  @override
  State<_PinOnMapDialog> createState() => _PinOnMapDialogState();
}

class _PinOnMapDialogState extends State<_PinOnMapDialog>
    with _TileErrorState<_PinOnMapDialog> {
  LatLng? _pinPoint;

  @override
  Widget build(BuildContext context) {
    final pin = _pinPoint;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Pin on Map'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Cancel',
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pin == null
                        ? 'Tap the map to place the pin.'
                        : 'Pin: ${pin.latitude.toStringAsFixed(6)}, '
                            '${pin.longitude.toStringAsFixed(6)}',
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Offline? Use Capture Location instead.',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Stack(
                children: [
                  FlutterMap(
                    options: MapOptions(
                      initialCenter: widget.start ?? _defaultCenter,
                      initialZoom: widget.start == null ? 13 : 17,
                      interactionOptions: const InteractionOptions(
                        flags: InteractiveFlag.all & ~InteractiveFlag.rotate,
                      ),
                      onTap: (_, point) => setState(() => _pinPoint = point),
                    ),
                    children: [
                      _osmTiles(onTileError),
                      if (pin != null) MarkerLayer(markers: [_pin(pin)]),
                      _osmAttribution,
                    ],
                  ),
                  if (tilesFailed) const _NeedsInternetNote(),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed:
                      pin == null ? null : () => Navigator.pop(context, pin),
                  child: const Text('Confirm Pin'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
