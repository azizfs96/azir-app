import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasla/core/widgets/app_image.dart';

/// Warming a logo only works if the provider we precache resolves to the
/// SAME image-cache key the widget will later look up. These pin that key.
void main() {
  test('a 72 pt square slot at 3x decodes at 248 px wide, height following', () {
    expect(AppImage.decodeSize(maxWidth: 72, maxHeight: 72, devicePixelRatio: 3), (width: 248, height: null));
    // Taller than wide: the height leads.
    expect(AppImage.decodeSize(maxWidth: 72, maxHeight: 120, devicePixelRatio: 3), (
      width: null,
      height: 414,
    ));
    // Unbounded: decode fully.
    expect(AppImage.decodeSize(maxWidth: double.infinity, maxHeight: 72, devicePixelRatio: 3), (
      width: null,
      height: null,
    ));
    // Capped.
    expect(AppImage.decodeSize(maxWidth: 1000, maxHeight: 1000, devicePixelRatio: 3).width, 1600);
  });

  test('providerFor yields the key CachedNetworkImage builds for the same slot', () async {
    const url = 'https://api.example.com/storage/stores/2/logo.png';
    final warmed = AppImage.providerFor(url, slot: const Size(72, 72), devicePixelRatio: 3);
    // What the widget builds internally (OctoImage: ResizeImage over the
    // network provider, keyed on URL + memCacheWidth/Height).
    final widgetSide = ResizeImage.resizeIfNeeded(248, null, CachedNetworkImageProvider(url));

    expect(
      await warmed.obtainKey(ImageConfiguration.empty),
      await widgetSide.obtainKey(ImageConfiguration.empty),
    );

    // And a different slot is a different key — the warm must match the slot.
    final other = AppImage.providerFor(url, slot: const Size(60, 60), devicePixelRatio: 3);
    expect(
      await other.obtainKey(ImageConfiguration.empty),
      isNot(await widgetSide.obtainKey(ImageConfiguration.empty)),
    );
  });
}
