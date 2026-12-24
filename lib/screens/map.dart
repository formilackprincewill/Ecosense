// lib/screens/map.dart
import 'package:ecosense/models/data_point.dart';
import 'package:ecosense/services/data_service.dart';
import 'package:ecosense/services/location_service.dart';
import 'package:ecosense/utils/sensor_thresholds.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_map_marker_cluster/flutter_map_marker_cluster.dart';
import 'package:geocoding/geocoding.dart';
import 'package:intl/intl.dart';
import 'package:latlong2/latlong.dart';
import 'package:share_plus/share_plus.dart';

class GlobalMapViewScreen extends StatefulWidget {
  final bool isEmbeddedTab;

  const GlobalMapViewScreen({super.key, this.isEmbeddedTab = false});

  @override
  State<GlobalMapViewScreen> createState() => _GlobalMapViewScreenState();
}

class _GlobalMapViewScreenState extends State<GlobalMapViewScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  final DataService _dataService = DataService();
  final LocationService _locationService = LocationService();

  List<DataPoint> _dataPoints = [];
  bool _isLoading = true;
  bool _isLocating = false;
  String _errorMessage = '';

  // Standardized Filter State
  String _selectedParameter = 'all'; // 'all', 'pressure', 'noise_level', 'light_intensity'
  DateTimeRange? _selectedDateRange;
  bool _radiusFilterEnabled = false;
  double _selectedRadiusKm = 25.0;
  LatLng? _userLocation;

  static const LatLng _defaultCenter = LatLng(4.1530, 9.2790);
  static const double _defaultZoom = 4.0;

  @override
  void initState() {
    super.initState();
    _loadMapData();
    _centerOnUserLocation(silent: true);
  }

  @override
  void dispose() {
    _mapController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _centerOnUserLocation({bool silent = false}) async {
    if (_isLocating) return;
    setState(() => _isLocating = true);
    try {
      final pos = await _locationService.getCurrentLocationSafely();
      if (!mounted) return;
      if (pos != null) {
        final target = LatLng(pos.latitude, pos.longitude);
        setState(() => _userLocation = target);
        _mapController.move(target, 13.0);
        if (_radiusFilterEnabled) {
          await _loadMapData();
        }
      } else if (!silent) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Unable to determine your current GPS location.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  Future<void> _loadMapData() async {
    setState(() {
      _isLoading = true;
      _errorMessage = '';
    });

    try {
      final DateTime? start = _selectedDateRange?.start;
      final DateTime? end = _selectedDateRange != null
          ? DateTime(
              _selectedDateRange!.end.year,
              _selectedDateRange!.end.month,
              _selectedDateRange!.end.day,
              23,
              59,
              59,
            )
          : null;

      final LatLng filterCenter = _userLocation ?? _defaultCenter;

      final fetchedPoints = await _dataService.fetchFilteredDataPoints(
        startDate: start,
        endDate: end,
        centerLat: _radiusFilterEnabled ? filterCenter.latitude : null,
        centerLng: _radiusFilterEnabled ? filterCenter.longitude : null,
        radiusKm: _radiusFilterEnabled ? _selectedRadiusKm : null,
        limit: 250,
      );

      if (!mounted) return;
      setState(() {
        _dataPoints = fetchedPoints;
        _isLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _errorMessage = 'Failed to load map data. Tap refresh to retry.';
      });
    }
  }

  List<Marker> _buildMarkers() {
    return _dataPoints.map((dp) {
      final color = _getMarkerColor(dp);
      return Marker(
        width: 44,
        height: 44,
        point: LatLng(dp.latitude, dp.longitude),
        child: GestureDetector(
          onTap: () => _showPinDetailsPopup(dp),
          child: Container(
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white, width: 2.2),
              boxShadow: const [
                BoxShadow(
                  color: Colors.black26,
                  blurRadius: 4,
                  offset: Offset(0, 2),
                ),
              ],
            ),
            child: Center(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Padding(
                  padding: const EdgeInsets.all(4),
                  child: Text(
                    _getMarkerValue(dp),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }).toList();
  }

  Color _getMarkerColor(DataPoint dp) {
    if (_selectedParameter == 'pressure') {
      return SensorThresholds.pressureColor(dp.pressure);
    }
    if (_selectedParameter == 'noise_level') {
      return SensorThresholds.noiseColor(dp.noiseLevel);
    }
    if (_selectedParameter == 'light_intensity') {
      return SensorThresholds.lightColor(dp.lightIntensity);
    }
    // Default ('all'): color by primary available reading
    if (dp.noiseLevel != null) return SensorThresholds.noiseColor(dp.noiseLevel);
    if (dp.pressure != null) return SensorThresholds.pressureColor(dp.pressure);
    if (dp.lightIntensity != null) {
      return SensorThresholds.lightColor(dp.lightIntensity);
    }
    return Colors.blueGrey;
  }

  String _getMarkerValue(DataPoint dp) {
    if (_selectedParameter == 'pressure' && dp.pressure != null) {
      return dp.pressure!.toStringAsFixed(0);
    }
    if (_selectedParameter == 'noise_level' && dp.noiseLevel != null) {
      return dp.noiseLevel!.toStringAsFixed(0);
    }
    if (_selectedParameter == 'light_intensity' && dp.lightIntensity != null) {
      return dp.lightIntensity.toString();
    }
    if (dp.noiseLevel != null) return '${dp.noiseLevel!.toStringAsFixed(0)}dB';
    if (dp.pressure != null) return dp.pressure!.toStringAsFixed(0);
    if (dp.lightIntensity != null) return '${dp.lightIntensity}';
    return '?';
  }

  Color _getClusterColor(int count) {
    if (count > 50) return const Color(0xFFC62828);
    if (count > 20) return const Color(0xFFEF6C00);
    if (count > 5) return const Color(0xFF0288D1);
    return const Color(0xFF2E7D32);
  }

  Future<void> _performSearch() async {
    final query = _searchController.text.trim();
    if (query.isEmpty) return;

    try {
      final locations = await locationFromAddress(query);
      if (locations.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Location not found.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
        return;
      }

      final loc = locations.first;
      _mapController.move(LatLng(loc.latitude, loc.longitude), 12.0);

      String label = query;
      try {
        final placemarks = await placemarkFromCoordinates(
          loc.latitude,
          loc.longitude,
        );
        if (placemarks.isNotEmpty) {
          final p = placemarks.first;
          final parts = [p.locality, p.administrativeArea, p.country]
              .where((s) => s != null && s.trim().isNotEmpty)
              .toList();
          if (parts.isNotEmpty) label = parts.join(', ');
        }
      } catch (_) {}

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Moved to $label'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Search failed. Check your connection and try again.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _showFilterBottomSheet() {
    String tempParam = _selectedParameter;
    DateTimeRange? tempRange = _selectedDateRange;
    bool tempRadiusEnabled = _radiusFilterEnabled;
    double tempRadiusKm = _selectedRadiusKm;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext sheetContext) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 20,
                right: 20,
                top: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Filter Map Telemetry',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 18),

                  DropdownButtonFormField<String>(
                    initialValue: tempParam,
                    decoration: const InputDecoration(
                      labelText: 'Display Parameter',
                    ),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('All Parameters')),
                      DropdownMenuItem(
                        value: 'pressure',
                        child: Text('Air Pressure (hPa)'),
                      ),
                      DropdownMenuItem(
                        value: 'noise_level',
                        child: Text('Noise Level (dB SPL)'),
                      ),
                      DropdownMenuItem(
                        value: 'light_intensity',
                        child: Text('Light Intensity (lux)'),
                      ),
                    ],
                    onChanged: (val) {
                      if (val != null) setSheetState(() => tempParam = val);
                    },
                  ),
                  const SizedBox(height: 16),

                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.date_range_rounded),
                    title: Text(
                      tempRange == null
                          ? 'Any Date Range'
                          : '${DateFormat.yMMMd().format(tempRange!.start)} – ${DateFormat.yMMMd().format(tempRange!.end)}',
                    ),
                    trailing: tempRange != null
                        ? IconButton(
                            icon: const Icon(Icons.clear),
                            onPressed: () =>
                                setSheetState(() => tempRange = null),
                          )
                        : const Icon(Icons.chevron_right),
                    onTap: () async {
                      final picked = await showDateRangePicker(
                        context: context,
                        firstDate: DateTime(2020),
                        lastDate: DateTime.now().add(const Duration(days: 1)),
                        initialDateRange: tempRange,
                      );
                      if (picked != null) {
                        setSheetState(() => tempRange = picked);
                      }
                    },
                  ),
                  const Divider(),

                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Filter by Radius'),
                    subtitle: Text(
                      _userLocation != null
                          ? 'Within ${tempRadiusKm.round()} km of your location'
                          : 'Within ${tempRadiusKm.round()} km of map reference',
                    ),
                    value: tempRadiusEnabled,
                    onChanged: (val) =>
                        setSheetState(() => tempRadiusEnabled = val),
                  ),
                  if (tempRadiusEnabled)
                    Slider(
                      value: tempRadiusKm.clamp(1.0, 200.0),
                      min: 1.0,
                      max: 200.0,
                      divisions: 40,
                      label: '${tempRadiusKm.round()} km',
                      onChanged: (val) =>
                          setSheetState(() => tempRadiusKm = val),
                    ),
                  const SizedBox(height: 16),

                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () {
                            setState(() {
                              _selectedParameter = 'all';
                              _selectedDateRange = null;
                              _radiusFilterEnabled = false;
                              _selectedRadiusKm = 25.0;
                            });
                            Navigator.pop(sheetContext);
                            _loadMapData();
                          },
                          child: const Text('Reset'),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          onPressed: () {
                            setState(() {
                              _selectedParameter = tempParam;
                              _selectedDateRange = tempRange;
                              _radiusFilterEnabled = tempRadiusEnabled;
                              _selectedRadiusKm = tempRadiusKm;
                            });
                            Navigator.pop(sheetContext);
                            _loadMapData();
                          },
                          child: const Text('Apply Filters'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  void _showPinDetailsPopup(DataPoint dp) {
    final formattedTime =
        DateFormat.yMMMd().add_jm().format(dp.timestamp.toLocal());

    showModalBottomSheet<void>(
      context: context,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (BuildContext ctx) {
        final theme = Theme.of(ctx);
        final colors = theme.colorScheme;
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Environmental Reading',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.pop(ctx),
                  ),
                ],
              ),
              Text(
                'By ${dp.submittedByName} • $formattedTime',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Coordinates: ${dp.latitude.toStringAsFixed(5)}, ${dp.longitude.toStringAsFixed(5)}',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (dp.pressure != null)
                    _detailChip(
                      'Pressure: ${dp.pressure!.toStringAsFixed(1)} hPa • ${SensorThresholds.pressureGrade(dp.pressure)}',
                      SensorThresholds.pressureColor(
                        dp.pressure,
                        brightness: theme.brightness,
                      ),
                    ),
                  if (dp.noiseLevel != null)
                    _detailChip(
                      'Noise: ${dp.noiseLevel!.toStringAsFixed(1)} dB • ${SensorThresholds.noiseGrade(dp.noiseLevel)}',
                      SensorThresholds.noiseColor(
                        dp.noiseLevel,
                        brightness: theme.brightness,
                      ),
                    ),
                  if (dp.lightIntensity != null)
                    _detailChip(
                      'Light: ${dp.lightIntensity} lux • ${SensorThresholds.lightGrade(dp.lightIntensity)}',
                      SensorThresholds.lightColor(
                        dp.lightIntensity,
                        brightness: theme.brightness,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 18),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      Navigator.pop(ctx);
                      final shareText = 'EcoSense Environmental Reading\n'
                          'Contributor: ${dp.submittedByName}\n'
                          'Time: $formattedTime\n'
                          'Location: ${dp.latitude.toStringAsFixed(5)}, ${dp.longitude.toStringAsFixed(5)}\n'
                          '${dp.pressure != null ? "Air Pressure: ${dp.pressure!.toStringAsFixed(1)} hPa\n" : ""}'
                          '${dp.noiseLevel != null ? "Noise Level: ${dp.noiseLevel!.toStringAsFixed(1)} dB\n" : ""}'
                          '${dp.lightIntensity != null ? "Light Intensity: ${dp.lightIntensity} lux" : ""}';
                      SharePlus.instance.share(ShareParams(text: shareText));
                    },
                    icon: const Icon(Icons.share_outlined, size: 18),
                    label: const Text('Share'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _detailChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final markers = _buildMarkers();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Global Environmental Map'),
        leading: widget.isEmbeddedTab
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back_ios_new),
                onPressed: () => Navigator.of(context).pop(),
              ),
        actions: [
          IconButton(
            icon: Badge(
              isLabelVisible: _selectedParameter != 'all' ||
                  _selectedDateRange != null ||
                  _radiusFilterEnabled,
              child: const Icon(Icons.tune_rounded),
            ),
            tooltip: 'Filter Readings',
            onPressed: _showFilterBottomSheet,
          ),
        ],
      ),
      body: Stack(
        children: [
          // --- 1. Map Layer (bottom of Stack so controls paint on top!) ---
          FlutterMap(
            mapController: _mapController,
            options: const MapOptions(
              initialCenter: _defaultCenter,
              initialZoom: _defaultZoom,
            ),
            children: [
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.example.ecosense',
              ),
              MarkerClusterLayerWidget(
                options: MarkerClusterLayerOptions(
                  maxClusterRadius: 90,
                  size: const Size(52, 52),
                  markers: markers,
                  polygonOptions: const PolygonOptions(
                    borderColor: Colors.transparent,
                    color: Colors.black12,
                  ),
                  builder: (context, clusterMarkers) {
                    final clusterColor = _getClusterColor(clusterMarkers.length);
                    return Container(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: clusterColor.withValues(alpha: 0.28),
                      ),
                      padding: const EdgeInsets.all(5),
                      child: Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: clusterColor,
                          border: Border.all(color: Colors.white, width: 2),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              Icons.layers_rounded,
                              size: 11,
                              color: Colors.white,
                            ),
                            Text(
                              clusterMarkers.length.toString(),
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                height: 1.0,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),

          // --- 2. Floating Search Bar & Legend (painted ON TOP of Map!) ---
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Material(
                  elevation: 3,
                  borderRadius: BorderRadius.circular(28),
                  color: colors.surface,
                  child: TextField(
                    controller: _searchController,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Search city or address...',
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: IconButton(
                        icon: const Icon(Icons.arrow_forward_rounded),
                        onPressed: _performSearch,
                      ),
                    ),
                    onSubmitted: (_) => _performSearch(),
                  ),
                ),
                const SizedBox(height: 8),
                _buildLegendPill(context),
              ],
            ),
          ),

          // --- 3. Attribution ---
          const Positioned(
            left: 8,
            bottom: 8,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: Colors.white70,
                borderRadius: BorderRadius.all(Radius.circular(4)),
              ),
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                child: Text(
                  '© OpenStreetMap contributors',
                  style: TextStyle(fontSize: 10, color: Colors.black87),
                ),
              ),
            ),
          ),

          // --- 4. Loading / Error Overlay ---
          if (_isLoading)
            const Center(child: CircularProgressIndicator()),
          if (_errorMessage.isNotEmpty)
            Center(
              child: Card(
                margin: const EdgeInsets.all(24),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(
                    _errorMessage,
                    style: TextStyle(color: colors.error),
                  ),
                ),
              ),
            ),

          // --- 5. Map Controls (Unique Hero Tags!) ---
          Positioned(
            right: 12,
            bottom: 20,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton.small(
                  heroTag: 'map_my_location',
                  onPressed: () => _centerOnUserLocation(silent: false),
                  tooltip: 'My Location',
                  child: _isLocating
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location_rounded),
                ),
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: 'map_zoom_in',
                  onPressed: () {
                    _mapController.move(
                      _mapController.camera.center,
                      _mapController.camera.zoom + 1.0,
                    );
                  },
                  tooltip: 'Zoom In',
                  child: const Icon(Icons.add),
                ),
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: 'map_zoom_out',
                  onPressed: () {
                    _mapController.move(
                      _mapController.camera.center,
                      _mapController.camera.zoom - 1.0,
                    );
                  },
                  tooltip: 'Zoom Out',
                  child: const Icon(Icons.remove),
                ),
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: 'map_refresh',
                  onPressed: _loadMapData,
                  tooltip: 'Refresh Pins',
                  child: const Icon(Icons.refresh_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLegendPill(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final String activeLabel = switch (_selectedParameter) {
      'pressure' => 'Air Pressure (hPa)',
      'noise_level' => 'Noise (dB SPL)',
      'light_intensity' => 'Light (lux)',
      _ => 'All Metrics (${_dataPoints.length})',
    };

    return Material(
      elevation: 2,
      borderRadius: BorderRadius.circular(20),
      color: colors.surface.withValues(alpha: 0.94),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            _legendDot(const Color(0xFF2E7D32)),
            const SizedBox(width: 4),
            _legendDot(const Color(0xFFF9A825)),
            const SizedBox(width: 4),
            _legendDot(const Color(0xFFEF6C00)),
            const SizedBox(width: 4),
            _legendDot(const Color(0xFFC62828)),
            const SizedBox(width: 8),
            Text(
              activeLabel,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _legendDot(Color color) {
    return Container(
      width: 9,
      height: 9,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    );
  }
}
