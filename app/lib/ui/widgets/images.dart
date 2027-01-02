import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

import '../../core/jellyfin_client.dart';
import '../../core/models.dart';

/// Image URL helpers that fall back sensibly (episode -> series, etc.).
extension ItemImages on JellyfinClient {
  String? posterUrl(BaseItem i, {int width = 400}) {
    if (i.imageTags['Primary'] != null && !i.isEpisode) {
      return imageUrl(i.id, 'Primary', tag: i.imageTags['Primary'], maxWidth: width);
    }
    if (i.seriesId != null && i.seriesPrimaryImageTag != null) {
      return imageUrl(i.seriesId!, 'Primary', tag: i.seriesPrimaryImageTag, maxWidth: width);
    }
    if (i.imageTags['Primary'] != null) {
      return imageUrl(i.id, 'Primary', tag: i.imageTags['Primary'], maxWidth: width);
    }
    return null;
  }

  String? backdropUrl(BaseItem i, {int width = 1920}) {
    if (i.backdropTags.isNotEmpty) {
      return imageUrl(i.id, 'Backdrop', tag: i.backdropTags.first, maxWidth: width);
    }
    if (i.parentBackdropItemId != null && i.parentBackdropTags.isNotEmpty) {
      return imageUrl(i.parentBackdropItemId!, 'Backdrop', tag: i.parentBackdropTags.first, maxWidth: width);
    }
    if (i.imageTags['Thumb'] != null) {
      return imageUrl(i.id, 'Thumb', tag: i.imageTags['Thumb'], maxWidth: width);
    }
    return null;
  }

  /// 16:9 image for "continue watching" / episode cards.
  String? thumbUrl(BaseItem i, {int width = 640}) {
    if (i.isEpisode && i.imageTags['Primary'] != null) {
      return imageUrl(i.id, 'Primary', tag: i.imageTags['Primary'], maxWidth: width);
    }
    if (i.imageTags['Thumb'] != null) return imageUrl(i.id, 'Thumb', tag: i.imageTags['Thumb'], maxWidth: width);
    if (i.parentThumbItemId != null && i.parentThumbImageTag != null) {
      return imageUrl(i.parentThumbItemId!, 'Thumb', tag: i.parentThumbImageTag, maxWidth: width);
    }
    return backdropUrl(i, width: width) ?? posterUrl(i, width: width);
  }

  String? logoUrl(BaseItem i, {int width = 600}) {
    if (i.imageTags['Logo'] != null) return imageUrl(i.id, 'Logo', tag: i.imageTags['Logo'], maxWidth: width);
    if (i.parentLogoItemId != null && i.parentLogoImageTag != null) {
      return imageUrl(i.parentLogoItemId!, 'Logo', tag: i.parentLogoImageTag, maxWidth: width);
    }
    return null;
  }
}

class NetImage extends StatelessWidget {
  const NetImage(
    this.url, {
    super.key,
    this.fit = BoxFit.cover,
    this.fallbackText,
    this.fallbackWidget,
    this.alignment = Alignment.center,
    this.transparentBackground = false,
    this.memCacheWidth = 400,
    this.memCacheHeight,
  });
  final String? url;
  final BoxFit fit;
  final String? fallbackText;
  final Widget? fallbackWidget;
  final Alignment alignment;
  final bool transparentBackground;
  final int? memCacheWidth;
  final int? memCacheHeight;

  @override
  Widget build(BuildContext context) {
    final fallback = fallbackWidget ??
        (transparentBackground
            ? const SizedBox.shrink()
            : Container(
                color: const Color(0xFF1E1E26),
                alignment: Alignment.center,
                padding: const EdgeInsets.all(8),
                child: fallbackText == null
                    ? const Icon(Icons.movie_outlined, color: Colors.white24, size: 36)
                    : Text(fallbackText!,
                        textAlign: TextAlign.center,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.white54, fontWeight: FontWeight.w600)),
              ));
    if (url == null || url!.isEmpty) return fallback;

    final isSvg = url!.toLowerCase().contains('.svg');

    return CachedNetworkImage(
      imageUrl: url!,
      fit: fit,
      alignment: alignment,
      memCacheWidth: memCacheWidth,
      memCacheHeight: memCacheHeight,
      fadeInDuration: const Duration(milliseconds: 80),
      placeholder: (_, _) => transparentBackground ? const SizedBox.shrink() : Container(color: const Color(0xFF1A1A22)),
      errorWidget: (_, _, _) => isSvg
          ? SvgPicture.network(
              url!,
              fit: fit,
              alignment: alignment,
              placeholderBuilder: (_) =>
                  transparentBackground ? const SizedBox.shrink() : Container(color: const Color(0xFF1A1A22)),
              errorBuilder: (_, _, _) => fallback,
            )
          : fallback,
    );
  }
}
