import 'package:flutter/material.dart';

/// Universal album cover art used on every track row, mini-player and Now
/// Playing sheet. Renders rounded network artwork when available, and falls
/// back to a vibrant deterministic gradient album card (vinyl ring + monogram
/// + music icon) so every song always has sharp cover art.
class TrackCoverArt extends StatelessWidget {
  const TrackCoverArt({
    super.key,
    required this.url,
    required this.title,
    this.size = 42,
    this.radius = 10,
    this.isRadio = false,
    this.iconSize,
  });

  final String url;
  final String title;
  final double size;
  final double radius;
  final bool isRadio;
  final double? iconSize;

  static const List<List<Color>> _palettes = <List<Color>>[
    <Color>[Color(0xFF2563EB), Color(0xFF8B5CF6)],
    <Color>[Color(0xFF0EA5E9), Color(0xFF14B8A6)],
    <Color>[Color(0xFFF43F5E), Color(0xFFF59E0B)],
    <Color>[Color(0xFF8B5CF6), Color(0xFFEC4899)],
    <Color>[Color(0xFF10B981), Color(0xFF2563EB)],
    <Color>[Color(0xFFF59E0B), Color(0xFFEF4444)],
    <Color>[Color(0xFF6366F1), Color(0xFF06B6D4)],
    <Color>[Color(0xFFDB2777), Color(0xFF7C3AED)],
  ];

  String get _monogram {
    final String clean = title.trim();
    if (clean.isEmpty) return '♪';
    final List<String> words = clean
        .split(RegExp(r'\s+'))
        .where((String w) => w.isNotEmpty)
        .toList();
    if (words.length >= 2) {
      return (words[0][0] + words[1][0]).toUpperCase();
    }
    return clean.substring(0, clean.length >= 2 ? 2 : 1).toUpperCase();
  }

  Widget _fallback(BuildContext context) {
    final List<Color> palette =
        _palettes[title.hashCode.abs() % _palettes.length];
    final double icon = iconSize ?? size * 0.30;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: palette,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Center(
            child: Container(
              width: size * 0.74,
              height: size * 0.74,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.22),
                  width: size * 0.035,
                ),
              ),
            ),
          ),
          Center(
            child: Container(
              width: size * 0.48,
              height: size * 0.48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: Colors.black.withValues(alpha: 0.18),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.28),
                  width: size * 0.02,
                ),
              ),
            ),
          ),
          Center(
            child: Text(
              _monogram,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.30,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.4,
                height: 1,
              ),
            ),
          ),
          Positioned(
            right: size * 0.06,
            bottom: size * 0.06,
            child: Icon(
              isRadio ? Icons.radio_rounded : Icons.music_note_rounded,
              size: icon * 0.62,
              color: Colors.white.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final String cleanUrl = url.trim();
    final bool valid =
        cleanUrl.startsWith('http://') || cleanUrl.startsWith('https://');
    final Widget fallback = _fallback(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: SizedBox(
        width: size,
        height: size,
        child: valid
            ? Image.network(
                cleanUrl,
                fit: BoxFit.cover,
                width: size,
                height: size,
                errorBuilder: (BuildContext _, Object __, StackTrace? ___) =>
                    fallback,
                loadingBuilder:
                    (BuildContext _, Widget child, ImageChunkEvent? progress) =>
                        progress == null ? child : fallback,
              )
            : fallback,
      ),
    );
  }
}
