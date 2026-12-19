import 'dart:ui';

import 'package:flutter/material.dart';

import 'perf.dart';
import 'store.dart';
import 'theme.dart';
import 'widgets.dart';

const _placeholderColor = Color(0xFF14224A);

Widget _placeholder() => Container(
      color: _placeholderColor,
      child: const Center(
        child: Icon(Icons.movie_outlined, color: Colors.white24),
      ),
    );

/// İnternetten resim yükler; adres boşsa ya da hata olursa yer tutucu gösterir.
Widget netImage(String url,
    {BoxFit fit = BoxFit.cover, int cacheWidth = 400, Widget? fallback}) {
  if (kLite && cacheWidth > 260) cacheWidth = 260;
  final fb = fallback ?? _placeholder();
  if (url.isEmpty) return fb;
  return Image.network(
    url,
    fit: fit,
    cacheWidth: cacheWidth,
    filterQuality: FilterQuality.low,
    errorBuilder: (_, __, ___) => fb,
  );
}

class FavStar extends StatelessWidget {
  final bool fav;
  final VoidCallback onTap;
  final double size;

  const FavStar({
    super.key,
    required this.fav,
    required this.onTap,
    this.size = 18,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: const BoxDecoration(
          color: Color(0x990A1634),
          shape: BoxShape.circle,
          border: Border.fromBorderSide(BorderSide(color: Color(0x44FFFFFF))),
        ),
        child: Icon(
          fav ? Icons.star : Icons.star_border,
          size: size,
          color: fav ? Colors.amber : Colors.white,
        ),
      ),
    );
  }
}

/// Canlı kanal kartı (logo + ad).
class LiveCard extends StatelessWidget {
  final String logo;
  final String name;
  final bool fav;
  final VoidCallback onTap;
  final VoidCallback onFav;

  const LiveCard({
    super.key,
    required this.logo,
    required this.name,
    required this.fav,
    required this.onTap,
    required this.onFav,
  });

  @override
  Widget build(BuildContext context) {
    return Pressable(
      onTap: onTap,
      onLongPress: onFav,
      builder: (_, __) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Stack(
              children: [
                Positioned.fill(
                  child: GlassBox(
                    blur: 0,
                    radius: BorderRadius.circular(12),
                    tint: const Color(0xCC0F1D40),
                    padding: const EdgeInsets.all(14),
                    child: netImage(
                      logo,
                      fit: BoxFit.contain,
                      cacheWidth: 240,
                      fallback: Center(
                        child: Icon(Icons.live_tv,
                            size: 36, color: Colors.white.withOpacity(0.35)),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 6,
                  right: 6,
                  child: FavStar(fav: fav, onTap: onFav),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

/// Film, dizi ve bölüm kartı (afiş/küçük resim + başlık).
/// Bitmiş içerik soluk görünür, yarım kalanın altında kırmızı ilerleme çubuğu olur.
class MediaCard extends StatelessWidget {
  final String image;
  final String title;
  final String? subtitle;
  final Watch watch;
  final double fraction;
  final bool fav;
  final VoidCallback onTap;
  final VoidCallback onFav;
  final String? badge;

  const MediaCard({
    super.key,
    required this.image,
    required this.title,
    required this.fav,
    required this.onTap,
    required this.onFav,
    this.subtitle,
    this.badge,
    this.watch = Watch.none,
    this.fraction = 0,
  });

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: watch == Watch.done ? 0.45 : 1,
      child: Pressable(
        onTap: onTap,
        onLongPress: onFav,
        builder: (_, __) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                clipBehavior: Clip.none,
                children: [
                  if (image.isNotEmpty && !kLite)
                    Positioned(
                      left: -6,
                      right: -6,
                      top: 2,
                      bottom: -14,
                      child: IgnorePointer(
                        child: ImageFiltered(
                          imageFilter: ImageFilter.blur(
                              sigmaX: 16, sigmaY: 16, tileMode: TileMode.decal),
                          child: Opacity(
                            opacity: 0.6,
                            child: netImage(image, cacheWidth: 60),
                          ),
                        ),
                      ),
                    ),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: netImage(image),
                  ),
                  const Positioned.fill(child: GlassFrame()),
                  if (watch == Watch.partial)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: ClipRRect(
                        borderRadius: const BorderRadius.vertical(
                            bottom: Radius.circular(12)),
                        child: LinearProgressIndicator(
                          value: fraction.clamp(0.0, 1.0).toDouble(),
                          minHeight: 4,
                          backgroundColor: Colors.black54,
                          color: Colors.redAccent,
                        ),
                      ),
                    ),
                  if (badge != null)
                    Positioned(
                      left: 6,
                      top: 6,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xCC0A1634),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(badge!,
                            style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: Colors.amber)),
                      ),
                    ),
                  Positioned(
                    top: 6,
                    right: 6,
                    child: FavStar(fav: fav, onTap: onFav),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
            if (subtitle != null)
              Text(
                subtitle!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 12, color: Colors.white60),
              ),
          ],
        ),
      ),
    );
  }
}

/// Yan menü ve dizi sayfasındaki yatay satır.
///
/// İşaretleme kuralı:
///  - %90 ve üstü izlendiyse soluk görünür,
///  - yarım bırakıldıysa ince kırmızı çerçeve olur,
///  - hiç izlenmediyse ve [markNew] açıksa kalın beyaz çerçeve ve "Yeni!" etiketi olur.
class MediaTile extends StatelessWidget {
  final String image;
  final String title;
  final String subtitle;
  final Watch watch;
  final bool markNew;
  final bool? fav;
  final VoidCallback onTap;
  final VoidCallback? onFav;
  final double thumbWidth;

  const MediaTile({
    super.key,
    required this.image,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.watch = Watch.none,
    this.markNew = false,
    this.fav,
    this.onFav,
    this.thumbWidth = 88,
  });

  @override
  Widget build(BuildContext context) {
    Border? border;
    if (watch == Watch.partial) {
      border = Border.all(color: Colors.redAccent, width: 1.5);
    } else if (watch == Watch.none && markNew) {
      border = Border.all(color: Colors.white, width: 3);
    }
    final showNew = watch == Watch.none && markNew;

    return Opacity(
      opacity: watch == Watch.done ? 0.45 : 1,
      child: Pressable(
        onTap: onTap,
        radius: BorderRadius.circular(10),
        builder: (_, __) => Container(
          padding: const EdgeInsets.all(5),
          decoration: BoxDecoration(
            border: border,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              SizedBox(
                width: thumbWidth,
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: netImage(image, cacheWidth: 240),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showNew)
                      const Text('Yeni!',
                          style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: Colors.white)),
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    if (subtitle.isNotEmpty)
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style:
                            const TextStyle(fontSize: 11, color: Colors.white60),
                      ),
                  ],
                ),
              ),
              if (fav != null && onFav != null)
                FavStar(fav: fav!, onTap: onFav!, size: 16),
            ],
          ),
        ),
      ),
    );
  }
}
