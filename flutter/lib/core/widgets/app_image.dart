import 'dart:io' show Platform;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A network image with a calm, reserved load: a neutral placeholder fills the
/// (already-bounded) slot while bytes arrive, then the decoded image cross-fades
/// in — no white flash, no hard pop, no layout shift. Falls back to [error] when
/// there is no URL or the load fails.
///
/// Performance, which is most of what a product grid is:
///  - bytes are cached on DISK (cached_network_image), so a store opened
///    yesterday paints its photos from storage, not from the network;
///  - the image is decoded at the size of its slot (memCacheWidth), not at the
///    1000-px size it was uploaded in — a 64-pt thumbnail costs a 64-pt decode.
class AppImage extends StatelessWidget {
  const AppImage({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.error,
    this.placeholder,
    this.placeholderColor,
  });

  final String? url;
  final BoxFit fit;

  /// Which part of the image to keep when [fit] crops (directional values work).
  final AlignmentGeometry alignment;

  /// Shown when there is no URL or the image fails to load.
  final Widget? error;

  /// Shown on [placeholderColor] while the bytes arrive. A plain tint by
  /// default; a store logo passes its monogram so the slot reads as the brand
  /// rather than as an empty block.
  final Widget? placeholder;

  /// The holding colour while the image decodes. Defaults to a warm neutral.
  final Color? placeholderColor;

  /// Widget tests have no disk and no platform channels for the cache
  /// manager; they fall back to the plain network image (which fails fast
  /// into [error] under the test HTTP overrides, exactly as before).
  static final bool diskCacheEnabled = !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST');

  /// The decode size an [AppImage] uses for a slot of these bounds: the slot
  /// in device pixels with a little headroom for `cover` crops, capped, and
  /// only the longer side (the other follows the aspect ratio). Unbounded
  /// slots decode fully. One function, so [providerFor] cannot drift from
  /// what [build] does.
  static ({int? width, int? height}) decodeSize({
    required double maxWidth,
    required double maxHeight,
    required double devicePixelRatio,
  }) {
    final w = maxWidth.isFinite ? _cap(maxWidth * devicePixelRatio * 1.15) : null;
    final h = maxHeight.isFinite ? _cap(maxHeight * devicePixelRatio * 1.15) : null;
    final target = w != null && h != null ? (w >= h ? w : null) : w;
    final targetH = w != null && h != null && h > w ? h : null;
    return (width: target, height: targetH);
  }

  /// The exact provider — and so the exact image-cache key — that an
  /// [AppImage] sitting in a [slot] of this size will resolve. For warming a
  /// photo with [precacheImage] before its widget is built, so it paints on
  /// the widget's first frame instead of a beat after. Built the way
  /// CachedNetworkImage builds its own: a ResizeImage over the network
  /// provider, keyed on the URL and the decode size.
  static ImageProvider providerFor(String url, {required Size slot, required double devicePixelRatio}) {
    final d = decodeSize(maxWidth: slot.width, maxHeight: slot.height, devicePixelRatio: devicePixelRatio);
    return ResizeImage.resizeIfNeeded(d.width, d.height, CachedNetworkImageProvider(url));
  }

  @override
  Widget build(BuildContext context) {
    final bg = placeholderColor ?? AppColors.ink100;
    final fallback =
        error ?? const Center(child: Icon(Icons.restaurant_rounded, size: 28, color: AppColors.ink300));

    final u = url;
    if (u == null || u.isEmpty) return _fill(bg, fallback);

    return LayoutBuilder(
      builder: (context, constraints) {
        // Decode no larger than the slot needs (in device pixels), with a
        // little headroom for `cover` crops. Unbounded slots decode fully.
        final d = decodeSize(
          maxWidth: constraints.maxWidth,
          maxHeight: constraints.maxHeight,
          devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
        );
        final target = d.width;
        final targetH = d.height;

        if (!diskCacheEnabled) {
          return Image.network(
            u,
            fit: fit,
            alignment: alignment,
            gaplessPlayback: true,
            cacheWidth: target,
            cacheHeight: targetH,
            frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
              if (wasSynchronouslyLoaded) return child;
              return _fade(context, frame == null ? _fill(bg, placeholder) : child);
            },
            errorBuilder: (_, _, _) => _fill(bg, fallback),
          );
        }

        return CachedNetworkImage(
          imageUrl: u,
          fit: fit,
          alignment: alignment is Alignment ? alignment as Alignment : Alignment.center,
          memCacheWidth: target,
          memCacheHeight: targetH,
          fadeInDuration: AppMotion.dur(context, AppMotion.base),
          fadeOutDuration: AppMotion.dur(context, AppMotion.fast),
          placeholderFadeInDuration: Duration.zero,
          useOldImageOnUrlChange: true,
          placeholder: (_, _) => _fill(bg, placeholder),
          errorWidget: (_, _, _) => _fill(bg, fallback),
          imageBuilder: alignment is Alignment
              ? null
              // Directional alignment (centerEnd) needs the text direction, which
              // CachedNetworkImage's own Image does not resolve.
              : (context, provider) =>
                    Image(image: provider, fit: fit, alignment: alignment, gaplessPlayback: true),
        );
      },
    );
  }

  Widget _fade(BuildContext context, Widget child) => AnimatedSwitcher(
    duration: AppMotion.dur(context, AppMotion.base),
    switchInCurve: Curves.easeOut,
    // Tight constraints for the fading children: with the default loose
    // Stack an async-loaded image sizes to its own aspect ratio inside
    // the slot and `BoxFit.cover` never fills it (letterboxing).
    layoutBuilder: (current, previous) => Stack(fit: StackFit.expand, children: [...previous, ?current]),
    child: child,
  );

  /// The widest a decode may be, in device pixels. A full-bleed cover on a
  /// large phone asks for ~1700 px once the `cover` headroom is added, and a
  /// 1700x800 decode holds about 5 MB of pixels for one photo. The cap costs
  /// nothing visible and keeps a gallery of covers out of trouble.
  static const _maxDecode = 1600;

  static int _cap(double px) => px < _maxDecode ? px.round() : _maxDecode;

  Widget _fill(Color bg, Widget? child) => Container(color: bg, alignment: Alignment.center, child: child);
}
