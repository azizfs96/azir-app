import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mb;

import '../../../core/config/env.dart';
import '../../../core/haptics.dart';
import '../../../core/localization/strings.dart';
import '../../../core/location/saved_location.dart';
import '../../../core/widgets/app_image.dart';
import '../../grocery/grocery_theme.dart';
import '../../menu/cart_controller.dart';
import '../data/nearby_stores.dart';
import '../domain/menu.dart';
import 'store_avatar.dart';

/// ============================================================================
/// THE NEIGHBOURHOOD STORES MAP — Figma page "التطبيق الأساسي – الخريطة":
/// "Main App – Stores 3D Map v2" (149:956) and "Stores List View" (156:955).
///
///   ← [الكل] [عروض] [مفتوح الآن] [سوبرماركت] …   ← glass chips over a shade
///   ░░░ Mapbox Standard, night + monochrome, pitched ░░░
///     ▣ pins: dark square with the initial, "خصم" badge, name pill under it;
///       the selected one is bigger with a white "name · type • km" pill
///   [عرض كقائمة]                        (◎)
///   ┌──────────────────────────────────────┐
///   │ ▣ سوق الملقا · سوبرماركت • مفتوح حتى 2 ص  ✕│
///   │ [الحد الأدنى 30] [رسوم 7] [يوصل خلال 25 د] │
///   │ الأكثر طلبًا                 ← دخول المتجر │
///   │ [64] [64] [64] [64]  top picks with +      │
///   └──────────────────────────────────────┘
///
///   List view: a white sheet "المتاجر في حيّك · N متجر • M مفتوح الآن" with
///   one row per store and a floating "عرض الخريطة" button.
///
/// Data: GET /stores/nearby around the customer's saved location. Ratings and
/// favourites from the design are not built (out of scope / no feature).
/// ============================================================================
class StoresMapScreen extends ConsumerStatefulWidget {
  const StoresMapScreen({super.key});

  @override
  ConsumerState<StoresMapScreen> createState() => _StoresMapScreenState();
}

/// The top-row filter: all, offers, open now, or one business type.
sealed class _Filter {
  const _Filter();
}

class _All extends _Filter {
  const _All();
}

class _Offers extends _Filter {
  const _Offers();
}

class _OpenNow extends _Filter {
  const _OpenNow();
}

class _OfType extends _Filter {
  const _OfType(this.type);
  final String type;
}

const _ink = Color(0xFF201F1F);
const _grey = Color(0xFF808085);
const _red = Color(0xFFD92633);

// The details card's palette, taken from the Hudhud map the owner sent
// (2026-12-05): frosted near-black glass over the night map, with a vivid
// green accent. The card is translucent and blurred, never a solid slab, so
// the streets keep showing through it.
const _cardBg = Color(0xFF1A1D22);

/// How much of the map the glass veils. A real blur is not an option here:
/// `BackdropFilter` cannot read a platform view on iOS, so over the Mapbox
/// view it blacks the map out instead of frosting it (measured: the card
/// went flat, 1–4 levels of variation against 22–30 without it). The glass
/// is therefore made of a translucent tint plus a top sheen.
///
/// 0.93 is measured, not picked: in the reference screenshot the card reads
/// 32.5 mean luminance with 1–3 of variation while the map around it reads
/// 69 with 29. Veiling the same map by 0.93 with this tint gives
/// 0.93·29.7 + 0.07·69 ≈ 32.4 and the same flatness — their blur is what
/// makes a thinner veil work for them; a sharp image needs this much.
const _cardGlass = 0.93;

/// Inner surfaces on the glass are lifted with white, not painted solid.
final _cardPanel = Colors.white.withValues(alpha: 0.07);
final _cardLine = Colors.white.withValues(alpha: 0.12);
const _cardGrey = Color(0xFF9B9DA0);
const _cardRed = Color(0xFFFF6B6B);
const _cardGreen = Color(0xFF189F64);

class _StoresMapScreenState extends ConsumerState<StoresMapScreen> with TickerProviderStateMixin {
  // Riyadh, until the customer has confirmed a location.
  static const _fallbackLat = 24.7136;
  static const _fallbackLng = 46.6753;
  static const _radiusKm = 8.0; // a Riyadh "neighbourhood" radius
  static const _pitch3d = 60.0;
  static const _zoom = 16.4; // street level, as the design shows the block

  /// The details panel's motion. Measured off the Hudhud map the owner sent
  /// (52 fps, frame by frame): 41% of the travel after 50 ms, 57% after 100,
  /// 80% after 165, 96% after 280, resting at ~500. `easeOutQuart` over
  /// 500 ms reproduces that within a few percent — a long glide that settles,
  /// not the snap a short aggressive curve gives.
  static const _sheetCurve = Curves.easeOutQuart;
  static const _rise = Duration(milliseconds: 500);

  /// The beat between the panel landing and its second half arriving, as in
  /// the reference (there it is the route call returning; here it is a
  /// deliberate pause so the card can be read before it grows).
  static const _secondStage = Duration(milliseconds: 780);

  mb.MapboxMap? _map;
  mb.PointAnnotationManager? _pins;
  mb.Cancelable? _tapSub;
  final Map<String, NearbyStore> _byAnnotation = {};

  /// The live annotation per store token, so selecting one repaints that pin
  /// alone instead of tearing every pin down and rebuilding it.
  final Map<String, mb.PointAnnotation> _annotations = {};
  final Map<String, Uint8List> _imageCache = {};

  /// 0 = the panel is entirely below the bottom edge, 1 = fully open. Driven
  /// by the controller, and directly by the finger while dragging.
  late final AnimationController _sheet = AnimationController(
    vsync: this,
    duration: _rise,
    reverseDuration: const Duration(milliseconds: 300),
  );

  /// Drives the second stage. Timed off the reference's Call button, frame
  /// by frame: the row first slides aside to open the gap (~170 ms), and only
  /// then does the newcomer come up, fading in over ~300 ms — one unhurried
  /// event, not a flick. Four picks arriving 110 ms apart after the panel has
  /// finished growing need a second to play out, which is the point.
  late final AnimationController _stage2 = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));

  final _sheetKey = GlobalKey();

  /// True once the panel has landed and its second half (the store's top
  /// picks) has been let in.
  bool _expanded = false;
  Timer? _expandTimer;

  _Filter _filter = const _All();
  NearbyStore? _selected;

  /// What the panel is showing. Kept during the closing animation so the
  /// panel slides back down with its content intact.
  NearbyStore? _sheetStore;
  bool _threeD = true;
  bool _list = false;
  List<NearbyStore> _drawn = const [];

  @override
  void dispose() {
    _tapSub?.cancel();
    _expandTimer?.cancel();
    _sheet.dispose();
    _stage2.dispose();
    super.dispose();
  }

  // --- the details panel ---------------------------------------------------

  double get _sheetHeight {
    final box = _sheetKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize && box.size.height > 0 ? box.size.height : 260;
  }

  void _openSheet(NearbyStore store) {
    // The panel is painted whole and simply travels up: no fades, no
    // per-row stagger, so it arrives as one solid object.
    setState(() {
      _sheetStore = store;
      _expanded = false;
    });
    _stage2.value = 0;
    _expandTimer?.cancel();
    _expandTimer = Timer(_secondStage, () {
      if (!mounted || _sheetStore == null) return;
      setState(() => _expanded = true);
      _stage2.forward(from: 0);
    });
    _sheet.animateTo(1, curve: _sheetCurve);
  }

  Future<void> _closeSheet() async {
    _expandTimer?.cancel();
    await _sheet.animateBack(0, curve: Curves.easeInCubic);
    // A new store may have been picked while it was closing.
    if (mounted && _selected == null) {
      setState(() {
        _sheetStore = null;
        _expanded = false;
      });
      _stage2.value = 0;
    }
  }

  /// Dragging the panel moves it with the finger; letting go either settles
  /// it open again or carries it off the bottom edge.
  void _onSheetDrag(DragUpdateDetails d) {
    _sheet.value -= (d.primaryDelta ?? 0) / _sheetHeight;
  }

  void _onSheetDragEnd(DragEndDetails d) {
    final velocity = d.primaryVelocity ?? 0; // px/s, positive = downwards
    if (velocity > 600 || (velocity >= 0 && _sheet.value < 0.62)) {
      _select(null);
    } else {
      _sheet.animateTo(1, curve: _sheetCurve);
    }
  }

  // --- data ----------------------------------------------------------------

  (double, double) _origin(SavedLocation? saved) => saved == null ? (_fallbackLat, _fallbackLng) : (saved.latitude, saved.longitude);

  List<NearbyStore> _visible(List<NearbyStore> all) => switch (_filter) {
    _All() => all,
    _Offers() => all.where((s) => s.hasDiscount).toList(),
    _OpenNow() => all.where((s) => s.isOpen).toList(),
    _OfType(:final type) => all.where((s) => s.type == type).toList(),
  };

  // --- map -----------------------------------------------------------------

  Future<void> _onMapCreated(mb.MapboxMap map) async {
    _map = map;
    // Mapbox's logo and info button must stay visible (their terms), and the
    // details panel covers the bottom — so they live under the filter chips.
    final ornamentTop = MediaQuery.paddingOf(context).top + 56;
    await Future.wait([
      map.compass.updateSettings(mb.CompassSettings(enabled: false)),
      map.scaleBar.updateSettings(mb.ScaleBarSettings(enabled: false)),
      map.location.updateSettings(mb.LocationComponentSettings(enabled: true, pulsingEnabled: true)),
      map.logo.updateSettings(mb.LogoSettings(position: mb.OrnamentPosition.TOP_LEFT, marginTop: ornamentTop, marginLeft: 16)),
      map.attribution.updateSettings(
        mb.AttributionSettings(position: mb.OrnamentPosition.TOP_LEFT, marginTop: ornamentTop + 2, marginLeft: 92),
      ),
    ]);
    // Deselect when the map itself is tapped.
    map.addInteraction(
      mb.TapInteraction.onMap((_) {
        if (_selected != null) _select(null);
      }),
    );
    final pins = await map.annotations.createPointAnnotationManager();
    _pins = pins;
    _tapSub = pins.tapEvents(
      onTap: (annotation) {
        final store = _byAnnotation[annotation.id];
        if (store != null) _select(store);
      },
    );
    await _redraw();
  }

  Future<void> _onStyleLoaded(mb.StyleLoadedEventData _) async {
    // The design's look: dark, monochrome 3D city.
    await _map?.setStyleImportConfigProperties('basemap', {'lightPreset': 'night', 'theme': 'monochrome', 'show3dObjects': true});
    try {
      await _map?.localizeLabels('ar', null);
    } catch (_) {
      // Older styles only; the Standard style keeps its own label language.
    }
  }

  /// Rebuilds every pin. Only for a change in WHICH stores are on the map
  /// (a filter, new data) — never for a selection.
  Future<void> _redraw() async {
    final pins = _pins;
    if (pins == null || !mounted) return;
    final s = Strings.of(context);
    await pins.deleteAll();
    _byAnnotation.clear();
    _annotations.clear();
    for (final store in _drawn) {
      final annotation = await pins.create(
        mb.PointAnnotationOptions(
          geometry: mb.Point(coordinates: mb.Position(store.longitude, store.latitude)),
          image: await _pinImage(store, s, selected: store.token == _selected?.token),
          iconSize: 1,
          // The image is drawn with the ground point at its vertical middle
          // (pin above, label below), so it is anchored at the centre.
          iconAnchor: mb.IconAnchor.CENTER,
        ),
      );
      _byAnnotation[annotation.id] = store;
      _annotations[store.token] = annotation;
    }
  }

  /// Repaints a single pin in its selected or unselected form.
  Future<void> _repaint(String? token, {required bool selected}) async {
    final pins = _pins;
    final annotation = token == null ? null : _annotations[token];
    final store = token == null ? null : _drawn.where((x) => x.token == token).firstOrNull;
    if (pins == null || annotation == null || store == null || !mounted) return;
    annotation.image = await _pinImage(store, Strings.of(context), selected: selected);
    await pins.update(annotation);
  }

  /// The whole pin as one image: the square with the initial (and the "خصم"
  /// badge), a small stem and ground shadow, then the label pill. The ground
  /// point sits at the vertical middle of the image.
  Future<Uint8List> _pinImage(NearbyStore store, Strings s, {required bool selected}) async {
    final key = '${store.token}:$selected:${store.isOpen}';
    final cached = _imageCache[key];
    if (cached != null) return cached;

    final dpr = MediaQuery.devicePixelRatioOf(context);
    double px(double v) => v * dpr;
    final outer = px(selected ? 52 : 38);
    final inner = px(selected ? 46 : 33);
    final rOuter = px(selected ? 16 : 12);
    final rInner = px(selected ? 14 : 10);

    // Label lines.
    final line1 = TextPainter(
      text: TextSpan(
        text: store.name,
        style: TextStyle(
          fontFamily: Gr.fontFamily,
          fontSize: px(selected ? 14 : 11),
          fontWeight: FontWeight.w700,
          color: selected ? _ink : Colors.white.withValues(alpha: 0.75),
          height: 1.2,
        ),
      ),
      textDirection: TextDirection.rtl,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: px(170));
    final second = selected
        ? '${s.mapTypeLabel(store.type)} • ${s.mapKm(store.distanceKm)}'
        : (!store.isOpen ? (store.opensAt == null ? s.mapClosed : s.mapClosedOpensAt(store.opensAt!)) : null);
    final line2 = second == null
        ? null
        : (TextPainter(
            text: TextSpan(
              text: second,
              style: TextStyle(
                fontFamily: Gr.fontFamily,
                fontSize: px(selected ? 11 : 9),
                fontWeight: FontWeight.w600,
                color: selected ? const Color(0xFF737378) : const Color(0xFFFF7373),
                height: 1.2,
              ),
            ),
            textDirection: TextDirection.rtl,
            maxLines: 1,
            ellipsis: '…',
          )..layout(maxWidth: px(170)));

    final padX = px(selected ? 12 : 9);
    final padY = px(selected ? 5 : 3);
    final labelW = [line1.width, line2?.width ?? 0].reduce((a, b) => a > b ? a : b) + padX * 2;
    final labelH = line1.height + (line2?.height ?? 0) + padY * 2 + px(1);
    final stemH = px(selected ? 8 : 6);
    final gap = px(4);
    final badgeOver = px(8); // the badge pokes above the square

    final half = outer + stemH + badgeOver; // pin side (above the ground point)
    final below = px(3) + gap + labelH + px(6); // shadow + gap + label (+ shadow room)
    final h = 2 * (half > below ? half : below);
    final w = [outer + px(16), labelW + px(8), px(60)].reduce((a, b) => a > b ? a : b);
    final cx = w / 2;
    final ground = h / 2;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);

    // Square (white frame + dark face) and the stem.
    final top = ground - stemH - outer;
    final frame = RRect.fromRectAndRadius(Rect.fromLTWH(cx - outer / 2, top, outer, outer), Radius.circular(rOuter));
    canvas.drawRRect(
      frame.shift(Offset(0, px(3))),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.35)
        ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, px(4)),
    );
    if (selected) {
      canvas.drawRRect(
        frame.inflate(px(2)),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.35)
          ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, px(6)),
      );
    }
    canvas.drawRRect(frame, Paint()..color = Colors.white);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(cx - inner / 2, top + (outer - inner) / 2, inner, inner), Radius.circular(rInner)),
      Paint()..color = _ink,
    );
    final stem = Path()
      ..moveTo(cx - px(selected ? 7 : 5), top + outer - px(1))
      ..lineTo(cx + px(selected ? 7 : 5), top + outer - px(1))
      ..lineTo(cx, ground)
      ..close();
    canvas.drawPath(stem, Paint()..color = Colors.white);
    canvas.drawOval(
      Rect.fromCenter(center: Offset(cx, ground + px(1.5)), width: px(selected ? 14 : 8), height: px(selected ? 5 : 3)),
      Paint()..color = Colors.black.withValues(alpha: 0.45),
    );

    // Initial.
    final initial = TextPainter(
      text: TextSpan(
        text: store.initial,
        style: TextStyle(
          fontFamily: Gr.fontFamily,
          fontSize: px(selected ? 22 : 16),
          fontWeight: FontWeight.w800,
          color: Colors.white,
          height: 1,
        ),
      ),
      textDirection: TextDirection.rtl,
    )..layout();
    initial.paint(canvas, Offset(cx - initial.width / 2, top + outer / 2 - initial.height / 2));

    // "خصم" badge on the top-end corner (end = left in RTL).
    if (store.hasDiscount) {
      final badge = TextPainter(
        text: TextSpan(
          text: s.mapOfferBadge,
          style: TextStyle(fontFamily: Gr.fontFamily, fontSize: px(9), fontWeight: FontWeight.w800, color: _red, height: 1.2),
        ),
        textDirection: TextDirection.rtl,
      )..layout();
      final bw = badge.width + px(10);
      final bh = badge.height + px(2);
      final rect = RRect.fromRectAndRadius(Rect.fromLTWH(cx - outer / 2 - px(2), top - badgeOver, bw, bh), Radius.circular(px(7)));
      canvas.drawRRect(
        rect.shift(Offset(0, px(2))),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.25)
          ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, px(3)),
      );
      canvas.drawRRect(rect, Paint()..color = Colors.white);
      canvas.drawRRect(
        rect,
        Paint()
          ..color = _ink
          ..style = PaintingStyle.stroke
          ..strokeWidth = px(1.5),
      );
      badge.paint(canvas, Offset(rect.left + px(5), rect.top + px(1)));
    }

    // Label pill under the ground point.
    final labelTop = ground + px(3) + gap;
    final pill = RRect.fromRectAndRadius(Rect.fromLTWH(cx - labelW / 2, labelTop, labelW, labelH), Radius.circular(px(selected ? 12 : 9)));
    canvas.drawRRect(
      pill.shift(Offset(0, px(3))),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.4)
        ..maskFilter = ui.MaskFilter.blur(ui.BlurStyle.normal, px(4)),
    );
    canvas.drawRRect(pill, Paint()..color = selected ? Colors.white : const Color(0xFF141417).withValues(alpha: 0.7));
    if (!selected) {
      canvas.drawRRect(
        pill,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.1)
          ..style = PaintingStyle.stroke
          ..strokeWidth = px(1),
      );
    }
    line1.paint(canvas, Offset(cx - line1.width / 2, labelTop + padY));
    line2?.paint(canvas, Offset(cx - line2.width / 2, labelTop + padY + line1.height));

    final image = await recorder.endRecording().toImage(w.ceil(), h.ceil());
    final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
    _imageCache[key] = bytes;
    return bytes;
  }

  Future<void> _select(NearbyStore? store) async {
    final previous = _selected?.token;
    setState(() => _selected = store);
    if (store == null) {
      unawaited(_closeSheet());
    } else {
      _openSheet(store);
    }
    // Two pins change, not all of them.
    if (previous != store?.token) {
      unawaited(_repaint(previous, selected: false));
      unawaited(_repaint(store?.token, selected: true));
    }
    if (store != null) {
      // Padding keeps the pin centred in the map ABOVE the panel, and the
      // camera takes exactly as long as the panel's rise.
      await _map?.flyTo(
        mb.CameraOptions(
          center: mb.Point(coordinates: mb.Position(store.longitude, store.latitude)),
          zoom: 16.4,
          padding: mb.MbxEdgeInsets(top: 0, left: 0, bottom: _sheetHeight, right: 0),
        ),
        mb.MapAnimationOptions(duration: _rise.inMilliseconds),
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
      mb.CameraOptions(
        center: mb.Point(coordinates: mb.Position(lng, lat)),
        zoom: _zoom,
        pitch: _threeD ? _pitch3d : 0,
      ),
      mb.MapAnimationOptions(duration: 650),
    );
  }

  void _enter(NearbyStore store) => context.push('/s/${store.token}');

  void _addPick(NearbyStore store, NearbyProduct p) {
    if (!p.inStock) return;
    // A minimal product row; the server reprices and revalidates at checkout.
    final item = MenuItem(id: p.id, name: p.name, price: p.price, image: p.image);
    ref.read(cartProvider.notifier).add(store.token, CartLine(item: item, selectedOptionIds: const {}, quantity: 1));
    AppHaptics.addedToCart();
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
      WidgetsBinding.instance.addPostFrameCallback((_) => _redraw());
    }

    final top = MediaQuery.paddingOf(context).top;
    final bottomSafe = MediaQuery.paddingOf(context).bottom;

    return Scaffold(
      backgroundColor: const Color(0xFF29292E),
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
          // The design's top shade. The map opens as a sheet from the bottom,
          // so a quick swipe down across this band closes it again.
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 150,
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onVerticalDragEnd: (d) {
                if ((d.primaryVelocity ?? 0) > 500 && context.canPop()) context.pop();
              },
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [const Color(0xFF1A1A1C).withValues(alpha: 0.85), const Color(0xFF1A1A1C).withValues(alpha: 0)],
                  ),
                ),
              ),
            ),
          ),
          // Top: back · filter chips · 3D toggle.
          Positioned(
            top: top + 6,
            left: 0,
            right: 0,
            child: SizedBox(
              height: 40,
              child: Row(
                children: [
                  const SizedBox(width: Gr.pageX),
                  _Glass(
                    onTap: () => context.canPop() ? context.pop() : context.go('/'),
                    child: const SizedBox(width: 40, height: 40, child: GrIcon('back', size: 18, color: Colors.white, flipForRtl: true)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      padding: EdgeInsetsDirectional.zero,
                      children: [
                        _Chip(label: s.mapAll, selected: _filter is _All, onTap: () => setState(() => _filter = const _All())),
                        const SizedBox(width: 8),
                        _Chip(
                          label: s.mapFilterOffers,
                          selected: _filter is _Offers,
                          onTap: () => setState(() => _filter = const _Offers()),
                        ),
                        const SizedBox(width: 8),
                        _Chip(
                          label: s.mapFilterOpenNow,
                          selected: _filter is _OpenNow,
                          onTap: () => setState(() => _filter = const _OpenNow()),
                        ),
                        for (final t in types) ...[
                          const SizedBox(width: 8),
                          _Chip(
                            label: s.mapTypeLabel(t),
                            selected: _filter is _OfType && (_filter as _OfType).type == t,
                            onTap: () => setState(() => _filter = _OfType(t)),
                          ),
                        ],
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                  if (!_list) ...[
                    _Glass(
                      onTap: _toggle3d,
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Center(
                          child: Text(_threeD ? s.mapToggle2d : s.mapToggle3d, style: Gr.text(12, weight: 800, color: Colors.white)),
                        ),
                      ),
                    ),
                    const SizedBox(width: Gr.pageX),
                  ] else
                    const SizedBox(width: Gr.pageX),
                ],
              ),
            ),
          ),
          // Status pill (loading / empty / error).
          if (!_list && (nearby.isLoading || nearby.hasError || (nearby.hasValue && visible.isEmpty)))
            Positioned(
              top: top + 60,
              left: 0,
              right: 0,
              child: Center(
                child: _Glass(
                  onTap: nearby.hasError ? () => ref.invalidate(nearbyStoresProvider) : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
                    child: nearby.isLoading
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(
                            nearby.hasError ? '${s.mapLoadFailed} · ${s.retry}' : s.mapNoStores,
                            style: Gr.text(12, weight: 600, color: Colors.white),
                          ),
                  ),
                ),
              ),
            ),
          // Map mode: the bottom bar (locate + list view). The details panel
          // replaces it outright — it is gone the moment a store is picked
          // and back once the panel has left, so only one thing moves.
          if (!_list && _sheetStore == null)
            Positioned(
              left: Gr.pageX,
              right: Gr.pageX,
              bottom: bottomSafe + 16,
              child: Row(
                children: [
                  _Glass(
                    onTap: () => _recenter(saved),
                    child: const SizedBox(width: 46, height: 46, child: Icon(Icons.near_me_outlined, size: 20, color: Colors.white)),
                  ),
                  const Spacer(),
                  _Glass(
                    solid: true,
                    onTap: () => setState(() => _list = true),
                    child: Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(14, 9, 12, 9),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(s.mapListView, style: Gr.text(13, weight: 700, color: Colors.white)),
                          const SizedBox(width: 6),
                          const Icon(Icons.format_list_bulleted_rounded, size: 16, color: Colors.white),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          // The details panel itself: anchored to the bottom edge and pushed
          // off-screen by its own height, so opening is one continuous
          // upward expansion with the map still visible behind it.
          if (!_list && _sheetStore != null)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: AnimatedBuilder(
                animation: _sheet,
                builder: (context, child) => FractionalTranslation(translation: Offset(0, 1 - _sheet.value.clamp(0.0, 1.0)), child: child),
                child: GestureDetector(
                  onVerticalDragUpdate: _onSheetDrag,
                  onVerticalDragEnd: _onSheetDragEnd,
                  child: _StoreSheet(
                    key: _sheetKey,
                    store: _sheetStore!,
                    s: s,
                    expanded: _expanded,
                    stage: _stage2,
                    bottomSafe: bottomSafe,
                    onClose: () => _select(null),
                    onEnter: () => _enter(_sheetStore!),
                    onAdd: (p) => _addPick(_sheetStore!, p),
                  ),
                ),
              ),
            ),
          // List mode: the stores sheet + "show map".
          if (_list) ...[
            _StoresSheet(
              stores: visible,
              openCount: visible.where((x) => x.isOpen).length,
              s: s,
              onTap: (store) {
                setState(() => _list = false);
                _select(store);
              },
              onEnter: _enter,
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: bottomSafe + 16,
              child: Center(
                child: _Glass(
                  solid: true,
                  onTap: () => setState(() => _list = false),
                  child: Padding(
                    padding: const EdgeInsetsDirectional.fromSTEB(18, 12, 16, 12),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(s.mapMapView, style: Gr.text(14, weight: 700, color: Colors.white)),
                        const SizedBox(width: 8),
                        const Icon(Icons.map_outlined, size: 16, color: Colors.white),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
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

/// A dark translucent rounded control (the design's glass), or the solid
/// dark pill used for the list/map buttons.
class _Glass extends StatelessWidget {
  const _Glass({required this.child, this.onTap, this.solid = false});

  final Widget child;
  final VoidCallback? onTap;
  final bool solid;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: solid ? _ink.withValues(alpha: 0.95) : const Color(0xFF141414).withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(Gr.pill),
          border: Border.all(color: Colors.white.withValues(alpha: solid ? 0.1 : 0.12)),
          boxShadow: solid ? [BoxShadow(color: Colors.black.withValues(alpha: 0.45), offset: const Offset(0, 4), blurRadius: 12)] : null,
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
        padding: const EdgeInsets.symmetric(horizontal: 14),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? const Color(0xFFF2F2F2) : const Color(0xFF141414).withValues(alpha: 0.55),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white.withValues(alpha: selected ? 0 : 0.12)),
        ),
        child: Text(
          label,
          style: Gr.text(13, weight: selected ? 700 : 600, color: selected ? Colors.black : Colors.white),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Center(
    child: Text(text, style: Gr.text(13, color: Colors.white.withValues(alpha: 0.7))),
  );
}

/// The store's mark: its logo when it has one, else the design's dark square
/// with the initial.
class _Mark extends StatelessWidget {
  const _Mark({required this.store, required this.size, required this.radius, this.surface = _ink});

  final NearbyStore store;
  final double size;
  final double radius;

  /// The square behind the initial. Dark on the white list, lighter on the
  /// near-black details card where [_ink] would disappear.
  final Color surface;

  @override
  Widget build(BuildContext context) {
    if (store.logo != null) {
      return StoreAvatar(name: store.name, logoPath: store.logo, brandColor: store.brandColor, size: size);
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(radius)),
      child: Text(store.initial, style: Gr.text(size * 0.5, weight: 800, color: Colors.white, height: 1)),
    );
  }
}

/// The selected store's details panel (Figma 158:955), as a floating pane of
/// dark glass in the Hudhud map's palette (the owner's reference,
/// 2026-12-05): translucent, inset from every edge with fully rounded
/// corners, so the streets show both around it and through it.
///
/// It is painted whole and travels up as one solid object — no fades, no
/// per-row stagger; a row only "appears" because the screen edge has passed
/// it, which is exactly how the reference behaves. Then, a beat after it
/// lands, [expanded] lets the second half in: the panel grows and the
/// store's top picks arrive.
class _StoreSheet extends StatelessWidget {
  const _StoreSheet({
    super.key,
    required this.store,
    required this.s,
    required this.expanded,
    required this.stage,
    required this.bottomSafe,
    required this.onClose,
    required this.onEnter,
    required this.onAdd,
  });

  final NearbyStore store;
  final Strings s;

  /// The second stage: false while the panel is arriving, true once its
  /// top-picks strip has been let in.
  final bool expanded;

  /// Drives the second stage's entrance.
  final Animation<double> stage;
  final double bottomSafe;
  final VoidCallback onClose;
  final VoidCallback onEnter;
  final ValueChanged<NearbyProduct> onAdd;

  @override
  Widget build(BuildContext context) {
    final status = store.isOpen
        ? (store.closesAt == null ? s.mapOpenNow : s.mapOpenUntil(store.closesAt!))
        : (store.opensAt == null ? s.mapClosed : s.mapClosedOpensAt(store.opensAt!));
    final info = <(String, String)>[
      if (store.minOrder != null && store.minOrder! > 0) (Gr.price(store.minOrder!, s.sar), s.mapMinOrderLabel),
      if (store.deliveryFee != null) (store.deliveryFee! <= 0 ? s.mapFree : Gr.price(store.deliveryFee!, s.sar), s.mapDeliveryFeeLabel),
      if (store.prepMinutes != null) (s.mapMinutesShort(store.prepMinutes!), s.mapEtaLabel),
    ];

    return Padding(
      // Floating, not edge to edge: the map shows through on every side.
      padding: EdgeInsets.fromLTRB(10, 0, 10, bottomSafe + 10),
      child: DecoratedBox(
        // The shadow lives outside the clip, which would swallow it.
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.45), offset: const Offset(0, 8), blurRadius: 28)],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(24),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Color.lerp(_cardBg, Colors.white, 0.1)!.withValues(alpha: _cardGlass - 0.06),
                  _cardBg.withValues(alpha: _cardGlass + 0.04),
                ],
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
            ),
            // The growth is the only size change, and it comes from the top
            // edge: the panel is anchored to the bottom of the screen.
            child: AnimatedSize(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              alignment: Alignment.bottomCenter,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(2)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      _Mark(store: store, size: 46, radius: 14, surface: _cardPanel),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              store.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Gr.text(17, weight: 800, color: Colors.white, height: 1.3),
                            ),
                            Text(
                              '${s.mapTypeLabel(store.type)} • $status',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Gr.text(11, color: store.isOpen ? _cardGrey : _cardRed, height: 1.3),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      GestureDetector(
                        onTap: onClose,
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.12), shape: BoxShape.circle),
                          child: const Icon(Icons.close_rounded, size: 18, color: Color(0xFFE9EBEF)),
                        ),
                      ),
                    ],
                  ),
                  if (info.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(color: _cardPanel, borderRadius: BorderRadius.circular(14)),
                        child: Row(
                          children: [
                            for (var i = 0; i < info.length; i++) ...[
                              if (i > 0) Container(width: 1, height: 16, color: _cardLine),
                              Expanded(
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    // Both halves give way on a narrow phone, so
                                    // three cells always fit the floating card.
                                    Flexible(
                                      child: Text(
                                        info[i].$1,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Gr.text(12, weight: 800, color: Colors.white),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        info[i].$2,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: Gr.text(10, weight: 600, color: _cardGrey),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  // While the panel is compact, entering the store is a full
                  // button; once the picks arrive it steps back to the link
                  // beside their heading, which keeps the panel's final height
                  // exactly what it was before the two stages existed.
                  if (!(expanded && store.featured.isNotEmpty))
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: GestureDetector(
                        onTap: onEnter,
                        child: Container(
                          height: 46,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(color: _cardGreen, borderRadius: BorderRadius.circular(14)),
                          child: Text(s.mapEnterStore, style: Gr.text(14, weight: 700, color: Colors.white)),
                        ),
                      ),
                    )
                  else ...[
                    // Second stage: each part glides in from the start edge.
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: _SlideIn(
                        animation: stage,
                        // Nothing stirs until the panel has finished growing.
                        start: 0.28,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(s.mapMostOrdered, style: Gr.text(13, weight: 800, color: Colors.white)),
                            GestureDetector(
                              onTap: onEnter,
                              behavior: HitTestBehavior.opaque,
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const GrIcon('arrow_small', size: 12, color: _cardGreen, flipForRtl: true),
                                  const SizedBox(width: 4),
                                  Text(s.mapEnterStore, style: Gr.text(12, weight: 700, color: _cardGreen)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          for (var i = 0; i < store.featured.take(4).length; i++)
                            _SlideIn(
                              animation: stage,
                              // 110 ms between one pick and the next, so each
                              // one registers as its own arrival.
                              start: 0.32 + i * 0.11,
                              child: _Pick(product: store.featured[i], s: s, onAdd: () => onAdd(store.featured[i]), onOpen: onEnter),
                            ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One part of the second stage, arriving from the start edge: a short
/// horizontal glide rather than appearing in place.
class _SlideIn extends StatelessWidget {
  const _SlideIn({required this.animation, required this.start, required this.child});

  final Animation<double> animation;

  /// Where this part's own window opens, as a fraction of the stage; each
  /// part then takes 300 ms of it, as the reference's newcomer does.
  final double start;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final end = (start + 0.3).clamp(0.0, 1.0);
    final fade = CurvedAnimation(
      parent: animation,
      curve: Interval(start, end, curve: Curves.easeOut),
    );
    final slide = CurvedAnimation(
      parent: animation,
      curve: Interval(start, end, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: animation,
      builder: (context, child) => Opacity(
        opacity: fade.value,
        // A short settle, not a dash: the reference's newcomer barely moves,
        // it is the gap around it that was opened first.
        child: Transform.translate(offset: Offset((rtl ? 28 : -28) * (1 - slide.value), 0), child: child),
      ),
      child: child,
    );
  }
}

/// `Product – …` on the card: a 64pt bordered tile with the photo, a small
/// "+" on the bottom-end corner and the price underneath.
class _Pick extends StatelessWidget {
  const _Pick({required this.product, required this.s, required this.onAdd, required this.onOpen});

  final NearbyProduct product;
  final Strings s;
  final VoidCallback onAdd;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: _cardPanel,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _cardLine),
            ),
            clipBehavior: Clip.antiAlias,
            child: Stack(
              children: [
                Positioned.fill(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(6, 4, 6, 10),
                    child: product.image == null
                        ? const Icon(Icons.shopping_basket_outlined, size: 22, color: _cardGrey)
                        : AppImage(url: logoUrlOf(product.image), fit: BoxFit.contain, placeholderColor: _cardPanel),
                  ),
                ),
                PositionedDirectional(
                  end: 3,
                  bottom: 3,
                  child: GestureDetector(
                    onTap: onAdd,
                    child: Container(
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: product.inStock ? _cardGreen : _cardLine,
                        shape: BoxShape.circle,
                        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.25), offset: const Offset(0, 2), blurRadius: 4)],
                      ),
                      child: const Icon(Icons.add_rounded, size: 14, color: Colors.white),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(Gr.price(product.price, s.sar), style: Gr.text(11, weight: 800, color: Colors.white)),
        ],
      ),
    );
  }
}

/// The list view (Figma 156:1087): a white sheet over the map.
class _StoresSheet extends StatelessWidget {
  const _StoresSheet({required this.stores, required this.openCount, required this.s, required this.onTap, required this.onEnter});

  final List<NearbyStore> stores;
  final int openCount;
  final Strings s;
  final ValueChanged<NearbyStore> onTap;
  final ValueChanged<NearbyStore> onEnter;

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.72,
      minChildSize: 0.4,
      maxChildSize: 0.92,
      builder: (context, controller) => Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.35), offset: const Offset(0, -6), blurRadius: 30)],
        ),
        clipBehavior: Clip.antiAlias,
        child: ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 96),
          children: [
            Center(
              child: Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(color: const Color(0xFFD9D9D9), borderRadius: BorderRadius.circular(3)),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        // "in your neighbourhood" only when one of them is:
                        // the search widens to the whole city when the
                        // customer's own area has no registered store.
                        stores.isNotEmpty && stores.first.distanceKm > kNeighbourhoodKm
                            ? s.mapNearestStores
                            : s.mapStoresInYourArea,
                        style: Gr.text(20, weight: 800, color: Colors.black, height: 1.1),
                      ),
                      const SizedBox(height: 2),
                      Text(s.mapStoresOpenSummary(stores.length, openCount), style: Gr.text(12, weight: 600, color: _grey)),
                    ],
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(color: const Color(0xFFF2F2F2), borderRadius: BorderRadius.circular(16)),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(s.mapSortNearest, style: Gr.text(13, weight: 700, color: Colors.black)),
                      const SizedBox(width: 4),
                      const Icon(Icons.keyboard_arrow_down_rounded, size: 16, color: Colors.black),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            if (stores.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 40),
                child: Center(
                  child: Text(s.mapNoStores, style: Gr.text(13, color: _grey)),
                ),
              ),
            for (var i = 0; i < stores.length; i++)
              _Row(store: stores[i], s: s, last: i == stores.length - 1, onTap: () => onTap(stores[i]), onEnter: () => onEnter(stores[i])),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.store, required this.s, required this.last, required this.onTap, required this.onEnter});

  final NearbyStore store;
  final Strings s;
  final bool last;
  final VoidCallback onTap;
  final VoidCallback onEnter;

  @override
  Widget build(BuildContext context) {
    final meta = [
      s.mapTypeLabel(store.type),
      s.mapKm(store.distanceKm),
      if (!store.isOpen && store.opensAt != null) s.mapOpensAt(store.opensAt!),
    ].join(' • ');
    return Opacity(
      opacity: store.isOpen ? 1 : 0.55,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onEnter,
        behavior: HitTestBehavior.opaque,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: last ? null : const Border(bottom: BorderSide(color: Color(0xFFEBEBEB))),
          ),
          child: Row(
            children: [
              _Mark(store: store, size: 48, radius: 14),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            store.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Gr.text(15, weight: 700, color: Colors.black, height: 1.3),
                          ),
                        ),
                        if (store.hasDiscount) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            decoration: BoxDecoration(color: const Color(0xFFFCEBEB), borderRadius: BorderRadius.circular(6)),
                            child: Text(
                              s.mapDiscountTag(store.discountPercent!),
                              style: Gr.text(10, weight: 800, color: _red, height: 1.3),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Gr.text(12, color: _grey, height: 1.3),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (!store.isOpen)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: const Color(0xFFFAE5E5), borderRadius: BorderRadius.circular(8)),
                  child: Text(s.mapClosed, style: Gr.text(11, weight: 700, color: const Color(0xFFCC2633))),
                )
              else if (store.prepMinutes != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.mapMinutesShort(store.prepMinutes!), style: Gr.text(15, weight: 800, color: Colors.black, height: 1.2)),
                    Text(s.mapDeliveryLabel, style: Gr.text(11, weight: 600, color: _grey, height: 1.2)),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
