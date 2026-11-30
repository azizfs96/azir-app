import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:latlong2/latlong.dart' show LatLng;

import '../../features/auth/data/auth_repository.dart';
import '../../features/menu/address_repository.dart';
import '../localization/strings.dart';
import '../theme/app_theme.dart';
import 'geocode.dart';
import 'saved_location.dart';

/// ============================================================================
/// AUTOMATIC LOCATION ON LAUNCH
///
/// First launch: find the customer by GPS, show the address, ask them to
/// confirm or change it, and save it as their default location. Later
/// launches: locate again quietly; if they are clearly somewhere else, ask
/// once whether the saved location should follow. Nobody types an address
/// while GPS can answer; nobody is nagged when it cannot.
/// ============================================================================

/// A GPS fix with its address, as shown in the sheet.
class DetectedLocation {
  const DetectedLocation({required this.latitude, required this.longitude, this.addressText});

  final double latitude;
  final double longitude;
  final String? addressText;

  String get displayText => addressText ?? coordinateText(latitude, longitude);
}

enum LaunchLocationKind { none, confirmNew, suggestUpdate }

class LaunchLocationOutcome {
  const LaunchLocationOutcome(this.kind, {this.detected, this.saved});

  static const none = LaunchLocationOutcome(LaunchLocationKind.none);

  final LaunchLocationKind kind;
  final DetectedLocation? detected;
  final SavedLocation? saved;
}

/// The pure decision — tested without any platform:
///  - no fix → nothing;
///  - nothing saved → ask to confirm the fix as the default;
///  - saved and the fix is within [moveThresholdMeters] → nothing;
///  - moved, but we already asked about (roughly) this spot recently → nothing;
///  - otherwise → suggest updating.
LaunchLocationKind decideLaunchLocation({
  required SavedLocation? saved,
  required DetectedLocation? detected,
  required LocationPromptMemo? lastPrompt,
  required DateTime now,
  double moveThresholdMeters = LocationOnboarding.moveThresholdMeters,
}) {
  if (detected == null) return LaunchLocationKind.none;
  if (saved == null) return LaunchLocationKind.confirmNew;
  if (saved.metersTo(detected.latitude, detected.longitude) < moveThresholdMeters) return LaunchLocationKind.none;
  if (lastPrompt != null) {
    final sameSpot = Geolocator.distanceBetween(lastPrompt.latitude, lastPrompt.longitude, detected.latitude, detected.longitude) < 500;
    final recent = now.difference(lastPrompt.at) < LocationOnboarding.repromptGap;
    if (sameSpot && recent) return LaunchLocationKind.none;
  }
  return LaunchLocationKind.suggestUpdate;
}

/// Where the fix comes from — swapped for a fake in tests.
abstract class PositionSource {
  /// A (lat, lng) fix, or null when location is off, refused, or not found in
  /// time. [mayRequestPermission] is true only on the very first launch; on
  /// later launches a customer who refused is left alone.
  Future<(double, double)?> current({required bool mayRequestPermission});
}

class GeolocatorSource implements PositionSource {
  const GeolocatorSource();

  @override
  Future<(double, double)?> current({required bool mayRequestPermission}) async {
    if (kIsWeb) return null;
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return null;
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied && mayRequestPermission) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied || permission == LocationPermission.deniedForever) return null;

      // A recent fix is good enough to decide "same place or not"; a fresh one
      // replaces it when it arrives within the time limit.
      final last = await Geolocator.getLastKnownPosition();
      try {
        final now = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 8)),
        );
        return (now.latitude, now.longitude);
      } catch (_) {
        return last == null ? null : (last.latitude, last.longitude);
      }
    } catch (_) {
      return null;
    }
  }
}

typedef Geocoder = Future<String?> Function(double latitude, double longitude);

class LocationOnboarding {
  LocationOnboarding(this.ref, {this.positions = const GeolocatorSource(), this.geocode = describePoint});

  /// Further than this from the saved location counts as "moved".
  static const moveThresholdMeters = 1500.0;

  /// Do not re-ask about the same new spot within this window.
  static const repromptGap = Duration(hours: 6);

  final Ref ref;
  final PositionSource positions;
  final Geocoder geocode;

  /// Locate, compare with what is saved, and say what (if anything) to ask.
  Future<LaunchLocationOutcome> evaluate({DateTime? now}) async {
    final saved = await ref.read(savedLocationProvider.future);
    final fix = await positions.current(mayRequestPermission: saved == null);
    if (fix == null) return LaunchLocationOutcome.none;
    final detected = DetectedLocation(latitude: fix.$1, longitude: fix.$2);
    final memo = await ref.read(savedLocationStoreProvider).readPrompt();
    final kind = decideLaunchLocation(saved: saved, detected: detected, lastPrompt: memo, now: now ?? DateTime.now());
    if (kind == LaunchLocationKind.none) return LaunchLocationOutcome.none;

    final address = await geocode(detected.latitude, detected.longitude);
    final described = DetectedLocation(latitude: detected.latitude, longitude: detected.longitude, addressText: address);
    if (kind == LaunchLocationKind.suggestUpdate) {
      await ref.read(savedLocationStoreProvider).writePrompt(
            LocationPromptMemo(latitude: detected.latitude, longitude: detected.longitude, at: now ?? DateTime.now()),
          );
    }
    return LaunchLocationOutcome(kind, detected: described, saved: saved);
  }

  /// Save a confirmed location as the default: on the device always, and in
  /// the server address book too when the customer is signed in.
  Future<SavedLocation> confirm(DetectedLocation detected, {String label = 'home'}) async {
    var location = SavedLocation(
      latitude: detected.latitude,
      longitude: detected.longitude,
      addressText: detected.displayText,
      label: label,
      confirmedAt: DateTime.now(),
    );
    location = await _syncToServer(location);
    await ref.read(savedLocationProvider.notifier).set(location);
    return location;
  }

  /// After sign-in: a location confirmed as a guest becomes the account's
  /// default delivery address, so checkout needs no typing.
  Future<void> syncAfterSignIn() async {
    final saved = await ref.read(savedLocationProvider.future);
    if (saved == null || saved.serverAddressId != null) return;
    final synced = await _syncToServer(saved);
    if (synced.serverAddressId != null) {
      await ref.read(savedLocationProvider.notifier).set(synced);
    }
  }

  Future<SavedLocation> _syncToServer(SavedLocation location) async {
    try {
      if (!await ref.read(authRepositoryProvider).isSignedIn()) return location;
      final created = await ref.read(addressRepositoryProvider).add(
            label: location.label,
            addressText: location.addressText,
            latitude: location.latitude,
            longitude: location.longitude,
            isDefault: true,
          );
      ref.invalidate(addressesProvider);
      return location.copyWith(serverAddressId: created?.id);
    } catch (_) {
      // Offline or a server hiccup: the device copy stands; sync retries on the next sign-in.
      return location;
    }
  }
}

final locationOnboardingProvider = Provider<LocationOnboarding>((ref) => LocationOnboarding(ref));

// ---------------------------------------------------------------------------
// The launch hook + sheets
// ---------------------------------------------------------------------------

/// Invisible; mounted once on the home screen. Runs the launch check after the
/// first frame, at most once per app session, and shows the matching sheet.
class LaunchLocationGate extends ConsumerStatefulWidget {
  const LaunchLocationGate({super.key});

  /// Reset by tests only.
  static bool ranThisSession = false;

  @override
  ConsumerState<LaunchLocationGate> createState() => _LaunchLocationGateState();
}

class _LaunchLocationGateState extends ConsumerState<LaunchLocationGate> {
  @override
  void initState() {
    super.initState();
    if (LaunchLocationGate.ranThisSession) return;
    LaunchLocationGate.ranThisSession = true;
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  Future<void> _run() async {
    LaunchLocationOutcome outcome;
    try {
      outcome = await ref.read(locationOnboardingProvider).evaluate();
    } catch (_) {
      // Storage or location plumbing unavailable: a launch is never blocked by this.
      return;
    }
    if (!mounted || outcome.kind == LaunchLocationKind.none) return;
    await showLaunchLocationSheet(context, outcome);
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// The confirm / update sheet. Returns once the customer has decided.
Future<void> showLaunchLocationSheet(BuildContext context, LaunchLocationOutcome outcome) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (_) => _LaunchLocationSheet(outcome: outcome),
  );
}

class _LaunchLocationSheet extends ConsumerStatefulWidget {
  const _LaunchLocationSheet({required this.outcome});

  final LaunchLocationOutcome outcome;

  @override
  ConsumerState<_LaunchLocationSheet> createState() => _LaunchLocationSheetState();
}

class _LaunchLocationSheetState extends ConsumerState<_LaunchLocationSheet> {
  bool _saving = false;

  Future<void> _confirm() async {
    setState(() => _saving = true);
    await ref.read(locationOnboardingProvider).confirm(widget.outcome.detected!);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _change() async {
    final d = widget.outcome.detected!;
    // The guest-safe picker; it saves on the device (and the server when signed in).
    final picked = await context.push<SavedLocation>('/location/pick', extra: LatLng(d.latitude, d.longitude));
    if (picked != null && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final s = Strings.of(context);
    final update = widget.outcome.kind == LaunchLocationKind.suggestUpdate;
    final detected = widget.outcome.detected!;
    final saved = widget.outcome.saved;

    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(width: 40, height: 4, decoration: BoxDecoration(color: AppColors.ink200, borderRadius: BorderRadius.circular(2))),
            ),
            const SizedBox(height: 18),
            Text(
              update ? s.locationUpdateTitle : s.locationConfirmTitle,
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: AppColors.ink900),
            ),
            const SizedBox(height: 6),
            Text(
              update ? s.locationUpdateHint : s.locationConfirmHint,
              style: const TextStyle(fontSize: 13.5, height: 1.5, color: AppColors.ink500),
            ),
            const SizedBox(height: 16),
            _AddressCard(
              key: const ValueKey('launch-location-detected'),
              caption: s.locationDetected,
              text: detected.displayText,
              icon: Icons.my_location_rounded,
              highlighted: true,
            ),
            if (update && saved != null) ...[
              const SizedBox(height: 10),
              _AddressCard(caption: s.locationSavedCaption, text: saved.addressText, icon: Icons.home_outlined, highlighted: false),
            ],
            const SizedBox(height: 18),
            FilledButton(
              key: const ValueKey('launch-location-confirm'),
              onPressed: _saving ? null : _confirm,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.ink900,
                minimumSize: const Size.fromHeight(54),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
              ),
              child: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : Text(update ? s.locationUpdateButton : s.locationConfirmButton, style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('launch-location-change'),
                    onPressed: _saving ? null : _change,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppColors.ink900,
                      side: const BorderSide(color: AppColors.ink200),
                      minimumSize: const Size.fromHeight(50),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26)),
                    ),
                    child: Text(s.locationChangeButton, style: const TextStyle(fontWeight: FontWeight.w600)),
                  ),
                ),
                if (update) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextButton(
                      key: const ValueKey('launch-location-keep'),
                      onPressed: _saving ? null : () => Navigator.of(context).pop(),
                      style: TextButton.styleFrom(foregroundColor: AppColors.ink700, minimumSize: const Size.fromHeight(50)),
                      child: Text(s.locationKeepButton, style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _AddressCard extends StatelessWidget {
  const _AddressCard({super.key, required this.caption, required this.text, required this.icon, required this.highlighted});

  final String caption;
  final String text;
  final IconData icon;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: highlighted ? AppColors.ink900 : AppColors.ink100,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              color: highlighted ? Colors.white.withValues(alpha: 0.12) : Colors.white,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 20, color: highlighted ? Colors.white : AppColors.ink900),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(caption, style: TextStyle(fontSize: 12, color: highlighted ? Colors.white70 : AppColors.ink500)),
                const SizedBox(height: 2),
                Text(
                  text,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, height: 1.3, color: highlighted ? Colors.white : AppColors.ink900),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
