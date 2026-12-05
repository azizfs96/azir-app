import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mb;

import '../../../core/config/env.dart';
import '../../../core/localization/strings.dart';
import '../../../core/location/saved_location.dart';
import '../../grocery/grocery_theme.dart';
import '../data/nearby_stores.dart';
import 'store_avatar.dart';

/// ============================================================================
/// THE NEIGHBOURHOOD STORES MAP — Figma "Supermarket – Stores 3D Map" (142:956)
///
///   ← [ موقعك الحالي ▾ حي الملقا ]  (3D)      ← dark glass controls
///   [الكل] [سوبرماركت] [مطاعم] …              ← type chips
///   ░░░ Mapbox Standard, night preset, pitched ░░░   ← 3D buildings
///     (م) (س) (ن) … store pins with the initial; the selected one is lit
///   [24 متجر في حيّك]                 (◎)     ← counter · locate
///   ┌──────────────────────────────────────┐
///   │ [logo] سوق الملقا · سوبرماركت   ♡   │  ← store card
///   │ [1.2 كم] [توصيل 25 د] [مفتوح حتى 2 ص] │
///   │ [        تسوق من المتجر          ]   │  → /s/TOKEN
///   └──────────────────────────────────────┘
///
/// Data: GET /stores/nearby around the customer's saved location. Ratings and
/// favourites from the design are not built (out of scope / no feature).
/// ============================================================================
class StoresMapScreen extends ConsumerStatefulWidget {
  const StoresMapScreen({super.key});

  @override
  ConsumerState<StoresMapScreen> createState() => _StoresMapScreenState();
}

class _StoresMapScreenState extends ConsumerState<StoresMapScreen> {
  // Riyadh, until the customer has confirmed a location.
  static const _fallbackLat = 24.7136;
  static const _fallbackLng = 46.6753;
  static const _radiusKm = 8.0; // a Riyadh "neighbourhood" radius
  static const _pitch3d = 60.0;
  static const _zoom = 15.2;

  mb.MapboxMap? _map;
  mb.PointAnnotationManager? _pins;
  mb.Cancelable? _tapSub;
  final Map<String, NearbyStore> _byAnnotation = {};
  final Map<String, Uint8List> _imageCache = {};

  String? _type; // null = all
  NearbyStore? _selected;
  bool _threeD = true;
  List<NearbyStore> _drawn = const [];

  @override
  void dispose() {
    _tapSub?.cancel();
    super.dispose();
  }

  // --- data ----------------------------------------------------------------

  (double, double) _origin(SavedLocation? saved) =>
      saved == null ? (_fallbackLat, _fallbackLng) : (saved.latitude, saved.longitude);

  List<NearbyStore> _visible(List<NearbyStore> all) =>
      _type == null ? all : all.where((s) => s.type == _type).toList();

  // --- map -----------------------------------------------------------------

  Future<void> _onMapCreated(mb.MapboxMap map) async {
    _map = map;
    await Future.wait([
      map.compass.updateSettings(mb.CompassSettings(enabled: false)),
      map.scaleBar.updateSettings(mb.ScaleBarSettings(enabled: false)),
      map.location.updateSettings(mb.LocationComponentSettings(enabled: true, pulsingEnabled: true)),
    ]);
    // Deselect when the map itself is tapped.
    map.addInteraction(mb.TapInteraction.onMap((_) {
      if (_selected != null) _select(null);
    }));
    final pins = await map.annotations.createPointAnnotationManager();
    _pins = pins;
    _tapSub = pins.tapEvents(onTap: (annotation) {
      final store = _byAnnotation[annotation.id];
      if (store != null) _select(store);
    });
    await _redraw();
    if (mounted) await _fitToStores(ref.read(savedLocationProvider).asData?.value);
  }

  Future<void> _onStyleLoaded(mb.StyleLoadedEventData _) async {
    // The design's look: dark, monochrome 3D city.
    await _map?.setStyleImportConfigProperties('basemap', {
      'lightPreset': 'night',
      'theme': 'monochrome',
      'show3dObjects': true,
    });
    try {
      await _map?.localizeLabels('ar', null);
    } catch (_) {
      // Older styles only; the Standard style keeps its own label language.
    }
  }

  /// Once the stores are known, frame the customer and the nearest few so the
  /// first view shows pins rather than an empty block.
  bool _fitted = false;

  Future<void> _fitToStores(SavedLocation? saved) async {
    final map = _map;
    if (map == null || _drawn.isEmpty || _fitted) return;
    _fitted = true;
    final (lat, lng) = _origin(saved);
    final points = [
      mb.Point(coordinates: mb.Position(lng, lat)),
      for (final s in _drawn.take(5)) mb.Point(coordinates: mb.Position(s.longitude, s.latitude)),
    ];
    try {
      final camera = await map.cameraForCoordinatesPadding(
        points,
        mb.CameraOptions(pitch: _pitch3d, bearing: 0),
        mb.MbxEdgeInsets(top: 220, left: 48, bottom: 280, right: 48),
        15.5,
        null,
      );
      await map.flyTo(camera, mb.MapAnimationOptions(duration: 900));
    } catch (_) {
      // Keep the default camera.
    }
  }

  Future<void> _redraw() async {
    final pins = _pins;
    if (pins == null) return;
    await pins.deleteAll();
    _byAnnotation.clear();
    for (final store in _drawn) {
      final selected = store.token == _selected?.token;
      final image = await _pinImage(store, selected: selected);
      final annotation = await pins.create(mb.PointAnnotationOptions(
        geometry: mb.Point(coordinates: mb.Position(store.longitude, store.latitude)),
        image: image,
        iconSize: 1,
        iconAnchor: mb.IconAnchor.BOTTOM,
        textField: selected ? store.name : null,
        // Above the pin image (74pt tall, anchored at its bottom).
        textAnchor: mb.TextAnchor.BOTTOM,
        textOffset: selected ? [0, -6.4] : null,
        textSize: 13,
        textColor: Colors.white.toARGB32(),
        textHaloColor: const Color(0xFF0B0F0C).toARGB32(),
        textHaloWidth: 1.4,
      ));
      _byAnnotation[annotation.id] = store;
    }
  }

  /// The pin: a 44pt circle in the store's brand colour with its initial and
  /// a white rim on a short stem; the selected store is 56pt with a lime ring.
  Future<Uint8List> _pinImage(NearbyStore store, {required bool selected}) async {
    final key = '${store.token}:$selected';
    final cached = _imageCache[key];
    if (cached != null) return cached;

    final dpr = MediaQuery.devicePixelRatioOf(context);
    final d = (selected ? 56.0 : 44.0) * dpr; // circle diameter
    final stem = 10.0 * dpr;
    final ring = selected ? 4.0 * dpr : 0.0;
    final w = d + ring * 2;
    final h = d + ring * 2 + stem;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final cx = w / 2;
    final cy = ring + d / 2;
    final fill = _brand(store.brandColor);

    // stem + ground dot
    canvas.drawRect(Rect.fromLTWH(cx - 1.2 * dpr, cy + d / 2 - 2, 2.4 * dpr, stem), Paint()..color = Colors.white.withValues(alpha: 0.85));
    canvas.drawOval(Rect.fromCenter(center: Offset(cx, h - 1.5 * dpr), width: 10 * dpr, height: 3 * dpr),
        Paint()..color = Colors.white.withValues(alpha: 0.35));
    if (selected) {
      canvas.drawCircle(Offset(cx, cy), d / 2 + ring, Paint()..color = Gr.lime);
    }
    canvas.drawCircle(Offset(cx, cy), d / 2, Paint()..color = Colors.white);
    canvas.drawCircle(Offset(cx, cy), d / 2 - 3 * dpr, Paint()..color = fill);

    final text = TextPainter(
      text: TextSpan(
        text: store.initial,
        style: TextStyle(fontFamily: Gr.fontFamily, fontSize: (selected ? 22 : 18) * dpr, fontWeight: FontWeight.w800, color: Colors.white, height: 1),
      ),
      textDirection: TextDirection.rtl,
    )..layout();
    text.paint(canvas, Offset(cx - text.width / 2, cy - text.height / 2));

    final image = await recorder.endRecording().toImage(w.ceil(), h.ceil());
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    _imageCache[key] = bytes;
    return bytes;
  }

  static Color _brand(String? hex) {
    final h = hex?.replaceFirst('#', '');
    if (h == null || (h.length != 6 && h.length != 8)) return Gr.primary;
    final v = int.tryParse(h.length == 6 ? 'FF$h' : h, radix: 16);
    return v == null ? Gr.primary : Color(v);
  }

  Future<void> _select(NearbyStore? store) async {
    setState(() => _selected = store);
    await _redraw();
    if (store != null) {
      await _map?.flyTo(
        mb.CameraOptions(center: mb.Point(coordinates: mb.Position(store.longitude, store.latitude)), zoom: 16.2),
        mb.MapAnimationOptions(duration: 650),
      );
    }
  }

  Future<void> _toggle3d() async {
    setState(() => _threeD = !_threeD);
    await _map?.flyTo(mb.CameraOptions(pitch: _threeD ? _pitch3d : 0), mb.MapAnimationOptions(duration: 500));
  }

  Future<void> _recenter(SavedLocation? saved) async {
    final (lat, lng) = _origin(saved);
    await _map?.flyTo(
      mb.CameraOptions(center: mb.Point(coordinates: mb.Position(lng, lat)), zoom: _zoom, pitch: _threeD ? _pitch3d : 0),
      mb.MapAnimationOptions(duration: 650),
    );
  }

  // --- ui ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final saved = ref.watch(savedLocationProvider).asData?.value;
    final (lat, lng) = _origin(saved);
    final nearby = ref.watch(nearbyStoresProvider(NearbyQuery(latitude: lat, longitude: lng, radiusKm: _radiusKm)));
    final all = nearby.value ?? const <NearbyStore>[];
    final visible = _visible(all);
    final types = {for (final st in all) st.type}.toList();

    // Redraw the pins whenever the visible set changes.
    if (!_sameStores(visible, _drawn)) {
      _drawn = visible;
      if (_selected != null && !visible.any((x) => x.token == _selected!.token)) _selected = null;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await _redraw();
        await _fitToStores(saved);
      });
    }

    final top = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: const Color(0xFF14181C),
      body: Stack(
        children: [
          Positioned.fill(
            child: Env.mapboxToken.isEmpty
                ? _Notice(text: 'Mapbox token missing (MAPBOX_TOKEN)')
                : mb.MapWidget(
                    key: const ValueKey('stores-map'),
                    styleUri: mb.MapboxStyles.STANDARD,
                    viewport: mb.CameraViewportState(
                      center: mb.Point(coordinates: mb.Position(lng, lat)),
                      zoom: _zoom,
                      pitch: _pitch3d,
                    ),
                    onMapCreated: _onMapCreated,
                    onStyleLoadedListener: _onStyleLoaded,
                  ),
          ),
          // Top: back · location chip · 3D toggle.
          Positioned(
            top: top + 8,
            left: Gr.pageX,
            right: Gr.pageX,
            child: Row(
              children: [
                _Glass(
                  onTap: () => context.canPop() ? context.pop() : context.go('/'),
                  child: const SizedBox(width: 44, height: 44, child: GrIcon('back', size: 20, color: Colors.white, flipForRtl: true)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _Glass(
                    onTap: () => context.push('/location/pick'),
                    child: Container(
                      height: 50,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          Container(width: 8, height: 8, decoration: const BoxDecoration(color: Gr.lime, shape: BoxShape.circle)),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(saved == null ? s.mapPickLocation : s.mapYourLocation,
                                    style: Gr.text(10, color: Colors.white.withValues(alpha: 0.7), height: 1.2)),
                                Text(
                                  saved?.addressText.trim().isNotEmpty == true ? saved!.addressText : s.mapTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: Gr.text(13, weight: 700, color: Colors.white, height: 1.3),
                                ),
                              ],
                            ),
                          ),
                          const GrIcon('chevron_down', size: 14, color: Colors.white),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                _Glass(
                  onTap: _toggle3d,
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(child: Text(_threeD ? s.mapToggle2d : s.mapToggle3d, style: Gr.text(12, weight: 800, color: Colors.white))),
                  ),
                ),
              ],
            ),
          ),
          // Type chips.
          if (types.length > 1)
            Positioned(
              top: top + 70,
              left: 0,
              right: 0,
              child: SizedBox(
                height: 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Gr.pageX),
                  children: [
                    _Chip(label: s.mapAll, selected: _type == null, onTap: () => setState(() => _type = null)),
                    for (final t in types) ...[
                      const SizedBox(width: 8),
                      _Chip(label: s.mapTypeLabel(t), selected: _type == t, onTap: () => setState(() => _type = t)),
                    ],
                  ],
                ),
              ),
            ),
          // Status pill (loading / empty / error).
          if (nearby.isLoading || nearby.hasError || (nearby.hasValue && all.isEmpty))
            Positioned(
              top: top + 118,
              left: 0,
              right: 0,
              child: Center(
                child: _Glass(
                  onTap: nearby.hasError ? () => ref.invalidate(nearbyStoresProvider) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    child: nearby.isLoading
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Gr.lime))
                        : Text(nearby.hasError ? '${s.mapLoadFailed} · ${s.retry}' : s.mapNoStores,
                            style: Gr.text(12, weight: 600, color: Colors.white)),
                  ),
                ),
              ),
            ),
          // Bottom: counter (end) · locate (start) · selected store card.
          Positioned(
            left: Gr.pageX,
            right: Gr.pageX,
            // Above the Mapbox logo/attribution, which must stay visible.
            bottom: MediaQuery.paddingOf(context).bottom + 44,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    _Glass(
                      onTap: () => _recenter(saved),
                      child: const SizedBox(width: 44, height: 44, child: Icon(Icons.near_me_outlined, size: 20, color: Colors.white)),
                    ),
                    const Spacer(),
                    if (all.isNotEmpty)
                      _Glass(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Text(s.mapStoresNearYou(visible.length), style: Gr.text(12, weight: 700, color: Colors.white)),
                        ),
                      ),
                  ],
                ),
                if (_selected != null) ...[
                  const SizedBox(height: 12),
                  _StoreCard(store: _selected!, s: s, onClose: () => _select(null), onShop: () => context.push('/s/${_selected!.token}')),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static bool _sameStores(List<NearbyStore> a, List<NearbyStore> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].token != b[i].token) return false;
    }
    return true;
  }
}

/// A dark translucent rounded control, as the design draws every overlay.
class _Glass extends StatelessWidget {
  const _Glass({required this.child, this.onTap});

  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF1E232A).withValues(alpha: 0.86),
          borderRadius: BorderRadius.circular(Gr.pill),
          border: Border.all(color: Colors.white.withValues(alpha: 0.08)),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? Colors.white : const Color(0xFF1E232A).withValues(alpha: 0.86),
          borderRadius: BorderRadius.circular(Gr.pill),
          border: Border.all(color: Colors.white.withValues(alpha: selected ? 0 : 0.08)),
        ),
        child: Text(label, style: Gr.text(13, weight: 700, color: selected ? Gr.ink : Colors.white)),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) =>
      Center(child: Text(text, style: Gr.text(13, color: Colors.white.withValues(alpha: 0.7))));
}

/// The selected store's card (Figma: logo, name, type, chips, CTA).
class _StoreCard extends StatelessWidget {
  const _StoreCard({required this.store, required this.s, required this.onClose, required this.onShop});

  final NearbyStore store;
  final Strings s;
  final VoidCallback onClose;
  final VoidCallback onShop;

  @override
  Widget build(BuildContext context) {
    final chips = <String>[
      s.mapKm(store.distanceKm),
      if (store.prepMinutes != null) s.mapDeliveryMinutes(store.prepMinutes!),
      if (store.isOpen && store.closesAt != null) s.mapOpenUntil(store.closesAt!) else if (store.isOpen) s.mapOpenNow else s.mapClosedNow,
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(24), boxShadow: Gr.heroShadow),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              StoreAvatar(name: store.name, logoPath: store.logo, brandColor: store.brandColor, size: 56),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(store.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Gr.text(18, weight: 800)),
                    Text(s.mapTypeLabel(store.type), style: Gr.text(12, color: Gr.ink3)),
                  ],
                ),
              ),
              GestureDetector(
                onTap: onClose,
                child: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: Gr.surface2, shape: BoxShape.circle),
                  child: const GrIcon('close', size: 16, color: Gr.ink),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < chips.length; i++)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: i == chips.length - 1 && !store.isOpen ? Gr.red.withValues(alpha: 0.1) : Gr.surface2,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(chips[i], style: Gr.text(12, weight: 600, color: i == chips.length - 1 && !store.isOpen ? Gr.red : Gr.ink)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          GestureDetector(
            onTap: onShop,
            child: Container(
              height: 52,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: Gr.ink, borderRadius: BorderRadius.circular(16)),
              child: Text(s.mapShopFromStore, style: Gr.text(15, weight: 700, color: Colors.white)),
            ),
          ),
        ],
      ),
    );
  }
}
