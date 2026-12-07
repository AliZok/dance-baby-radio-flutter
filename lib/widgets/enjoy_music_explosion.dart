import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Flutter twin of the web `WelcomeModal` Enjoy Music explosion (v3),
/// ported from the Nuxt CSS animation to one 3.1 s `AnimationController`.
///
/// Same scene, same beats as the web version:
/// * a box tears open into two halves;
/// * fantasy-explosion shards, music notes and mist smoke burst out —
///   site-theme teal/cyan/blue with purple only as an accent;
/// * "Enjoy Music" (two lines, wide gap) zooms in from far away, hits,
///   holds, then zooms forward out of the frame while fading;
/// * the black background starts at 0.9 opacity and fades to transparent
///   after 1 s, so the player shows through underneath.
///
/// Differences from the web, on purpose:
/// * Android has no autoplay lock, so there is no "Let's GO" tap here.
///   `PlayerScreen` mounts this overlay the moment the intro gate releases
///   with the first track actually audible — the music is already playing
///   underneath the blast, exactly like the web version after the tap.
/// * CSS `filter: blur()` on the title is replaced by scale + opacity;
///   the mist blobs get their soft edge from a radial gradient instead
///   of a blur filter, to keep the 3.1 s blast cheap on a phone.
class EnjoyMusicExplosion extends StatefulWidget {
  const EnjoyMusicExplosion({super.key, required this.onFinished});

  /// Called once, when the 3.1 s blast has played out.
  final VoidCallback onFinished;

  @override
  State<EnjoyMusicExplosion> createState() => _EnjoyMusicExplosionState();
}

class _EnjoyMusicExplosionState extends State<EnjoyMusicExplosion>
    with SingleTickerProviderStateMixin {
  static const _total = Duration(milliseconds: 3100);

  // Site theme (teal/cyan/blue); purple is only an accent.
  static const _teal = Color(0xFF00FFCC);
  static const _cyan = Color(0xFF00FFFF);
  static const _blue = Color(0xFF00B4FF);
  static const _purple = Color(0xFFA855F7);
  static const _tealDark = Color(0xFF2DD4BF);

  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: _total)
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          widget.onFinished();
        }
      })
      ..forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    // Web: clamp(3rem, 15vw, 6.8rem).
    final titleSize = (width * 0.16).clamp(48.0, 110.0);

    return IgnorePointer(
      child: AnimatedBuilder(
        animation: _c,
        builder: (context, child) {
          final t = _c.value;
          final seconds = t * 3.1;

          // Background: 0.9 opacity at the blast, transparent after 1 s.
          final bgOpacity = 0.9 * (1 - _clamp01(seconds / 1.0));
          // Flash: gone after 0.55 s.
          final flashOpacity = 0.95 * (1 - _clamp01(seconds / 0.55));
          // Box halves: torn apart in 0.7 s.
          final boxP = _easeOut(_clamp01(seconds / 0.7));
          // Shards: flung out in 0.9 s.
          final shardP = _easeOut(_clamp01(seconds / 0.9));

          return Stack(
            fit: StackFit.expand,
            children: [
              // Black background, fading to transparent after 1 s.
              Container(color: Colors.black.withValues(alpha: bgOpacity)),

              // Explosion flash.
              Opacity(
                opacity: flashOpacity,
                child: Container(
                  decoration: const BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment.center,
                      radius: 0.9,
                      colors: [
                        Color(0xE6FFFFFF),
                        Color(0x6600FFFF),
                        Color(0x0000FFFF),
                      ],
                      stops: [0.0, 0.35, 1.0],
                    ),
                  ),
                ),
              ),

              // Mist smoke: teal/cyan/blue with one purple accent.
              for (final s in _smokeSpecs)
                _smokeBlob(
                  spec: s,
                  progress: _smokeProgress(seconds, s.delay),
                ),

              // The torn box, splitting into two halves.
              Center(
                child: SizedBox(
                  width: 170,
                  height: 170,
                  child: Stack(
                    children: [
                      Positioned(
                        left: 0,
                        top: 0,
                        bottom: 0,
                        child: _boxHalf(left: true, p: boxP),
                      ),
                      Positioned(
                        right: 0,
                        top: 0,
                        bottom: 0,
                        child: _boxHalf(left: false, p: boxP),
                      ),
                    ],
                  ),
                ),
              ),

              // Flying shards.
              for (final s in _shardSpecs)
                Align(
                  alignment: Alignment.center,
                  child: Transform.translate(
                    offset: Offset(s.tx * shardP, s.ty * shardP),
                    child: Transform.rotate(
                      angle: s.rot * math.pi / 180 * shardP,
                      child: Transform.scale(
                        scale: 1 - 0.65 * shardP,
                        child: Opacity(
                          opacity: 1 - shardP,
                          child: Container(
                            width: 14,
                            height: 14,
                            decoration: BoxDecoration(
                              color: s.color,
                              borderRadius: BorderRadius.circular(3),
                              boxShadow: [
                                BoxShadow(
                                  color: s.color,
                                  blurRadius: 12,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),

              // Floating music notes.
              for (final n in _noteSpecs)
                Align(
                  alignment: Alignment.center,
                  child: _note(note: n, seconds: seconds),
                ),

              // "Enjoy / Music": zooms in from far away, holds, then zooms
              // forward out of the frame while fading.
              Center(
                child: Opacity(
                  opacity: _titleOpacity(t),
                  child: Transform.scale(
                    scale: _titleScale(t),
                    child: ShaderMask(
                      shaderCallback: (bounds) =>
                          const LinearGradient(
                        colors: [_teal, _cyan, _teal],
                        stops: [0.0, 0.55, 1.0],
                      ).createShader(
                        Rect.fromLTWH(
                            0, 0, bounds.width, bounds.height),
                      ),
                      blendMode: BlendMode.srcIn,
                      child: Text(
                        'Enjoy\nMusic',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.daysOne(
                          fontSize: titleSize,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 3,
                          // Web: line-height 1.18 — the wide gap between
                          // "Enjoy" and "Music".
                          height: 1.18,
                          color: Colors.white,
                          shadows: const [
                            Shadow(
                              color: Color(0x8000FFCC),
                              blurRadius: 22,
                            ),
                            Shadow(
                              color: Color(0x4D00FFFF),
                              blurRadius: 34,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _smokeBlob({required _SmokeSpec spec, required double progress}) {
    return Align(
      alignment: Alignment.center,
      child: Transform.translate(
        offset: Offset(spec.dx * progress, spec.dy * progress),
        child: Transform.scale(
          scale: 0.35 + 1.35 * progress,
          child: Opacity(
            opacity: _smokeOpacity(progress),
            child: Container(
              width: spec.size,
              height: spec.size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    spec.color.withValues(alpha: 0.85),
                    spec.color.withValues(alpha: 0.0),
                  ],
                  stops: const [0.0, 0.7],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _boxHalf({required bool left, required double p}) {
    return Opacity(
      opacity: 1 - p,
      child: Transform.translate(
        offset: Offset((left ? -110.0 : 110.0) * p, -30 * p),
        child: Transform.rotate(
          angle: (left ? -20.0 : 20.0) * math.pi / 180 * p,
          child: ClipPath(
            clipper: _TornClipper(left: left),
            child: Container(
              width: 85,
              height: 170,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF0A2A33), Color(0xFF061018)],
                ),
                border: Border.all(
                  color: _cyan.withValues(alpha: 0.55),
                  width: 2,
                ),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                left ? '♪' : '♫',
                style: const TextStyle(
                  fontSize: 48,
                  color: _teal,
                  shadows: [
                    Shadow(color: Color(0xCC00FFCC), blurRadius: 18),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _note({required _NoteSpec note, required double seconds}) {
    final p = _clamp01((seconds - note.delay) / 1.1);
    final opacity = p < 0.3 ? p / 0.3 : 1 - (p - 0.3) / 0.7;
    return Transform.translate(
      offset: Offset(note.dx, -90 * p),
      child: Transform.scale(
        scale: 0.6 + 0.55 * p,
        child: Opacity(
          opacity: opacity,
          child: Text(
            note.char,
            style: TextStyle(
              fontSize: 34,
              color: note.color,
              shadows: [
                Shadow(color: note.color, blurRadius: 14),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

double _clamp01(double v) => v.clamp(0.0, 1.0).toDouble();

double _easeOut(double t) => 1 - math.pow(1 - t, 3).toDouble();

double _lerp(double a, double b, double t) => a + (b - a) * t;

/// CSS `enjoyZoom` keyframes, as fractions of the 3.1 s blast:
/// 0–16% zoom in from far away, 16–26% settle, 26–72% hold,
/// 72–100% zoom forward out of the frame while fading.
double _titleScale(double t) {
  if (t < 0.16) return _lerp(0.25, 1.18, _easeOut(_clamp01(t / 0.16)));
  if (t < 0.26) return _lerp(1.18, 1.0, (t - 0.16) / 0.10);
  if (t < 0.72) return 1.0;
  if (t < 0.85) return _lerp(1.0, 1.25, (t - 0.72) / 0.13);
  return _lerp(1.25, 1.45, (t - 0.85) / 0.15);
}

double _titleOpacity(double t) {
  if (t < 0.16) return _clamp01(t / 0.16);
  if (t < 0.72) return 1.0;
  if (t < 0.85) return _lerp(1.0, 0.55, (t - 0.72) / 0.13);
  return _lerp(0.55, 0.0, (t - 0.85) / 0.15);
}

/// Mist: drifts outward over the full blast, opacity 0 → 0.75 at 22%,
/// then fading to 0.
double _smokeProgress(double seconds, double delay) =>
    _clamp01((seconds - delay) / 3.1);

double _smokeOpacity(double p) =>
    p < 0.22 ? 0.75 * p / 0.22 : 0.75 * (1 - (p - 0.22) / 0.78);

class _SmokeSpec {
  const _SmokeSpec(this.color, this.dx, this.dy, this.size, this.delay);
  final Color color;
  final double dx;
  final double dy;
  final double size;
  final double delay;
}

/// Purple is the single accent blob; the rest are site-theme colours.
const _smokeSpecs = [
  _SmokeSpec(_EnjoyMusicExplosionState._purple, -180, -140, 340, 0.05),
  _SmokeSpec(_EnjoyMusicExplosionState._teal, 190, 130, 340, 0.10),
  _SmokeSpec(_EnjoyMusicExplosionState._blue, 170, -160, 340, 0.0),
  _SmokeSpec(_EnjoyMusicExplosionState._tealDark, -190, 150, 340, 0.15),
  _SmokeSpec(_EnjoyMusicExplosionState._cyan, 0, 0, 260, 0.05),
];

class _ShardSpec {
  const _ShardSpec(this.color, this.tx, this.ty, this.rot);
  final Color color;
  final double tx;
  final double ty;
  final double rot;
}

const _shardSpecs = [
  _ShardSpec(_EnjoyMusicExplosionState._teal, -140, -110, -120),
  _ShardSpec(_EnjoyMusicExplosionState._cyan, 150, -90, 100),
  _ShardSpec(_EnjoyMusicExplosionState._blue, -170, 60, 140),
  _ShardSpec(_EnjoyMusicExplosionState._purple, 160, 110, -90),
  _ShardSpec(_EnjoyMusicExplosionState._teal, 60, -170, 80),
  _ShardSpec(_EnjoyMusicExplosionState._cyan, -60, 170, -140),
  _ShardSpec(_EnjoyMusicExplosionState._blue, 200, 20, 60),
  _ShardSpec(_EnjoyMusicExplosionState._purple, -200, -30, -60),
];

class _NoteSpec {
  const _NoteSpec(this.char, this.color, this.dx, this.delay);
  final String char;
  final Color color;
  final double dx;
  final double delay;
}

const _noteSpecs = [
  _NoteSpec('♪', _EnjoyMusicExplosionState._teal, -120, 0.0),
  _NoteSpec('♫', _EnjoyMusicExplosionState._cyan, -60, 0.08),
  _NoteSpec('♪', _EnjoyMusicExplosionState._blue, 0, 0.16),
  _NoteSpec('♫', _EnjoyMusicExplosionState._purple, 60, 0.24),
  _NoteSpec('♪', _EnjoyMusicExplosionState._teal, 120, 0.32),
];

/// Torn paper edge, matching the web box `clip-path`.
class _TornClipper extends CustomClipper<Path> {
  const _TornClipper({required this.left});
  final bool left;

  @override
  Path getClip(Size size) {
    final w = size.width;
    final h = size.height;
    final path = Path();
    if (left) {
      path.moveTo(0, 0);
      path.lineTo(w, 0);
      path.lineTo(0.88 * w, 0.18 * h);
      path.lineTo(w, 0.38 * h);
      path.lineTo(0.84 * w, 0.55 * h);
      path.lineTo(0.98 * w, 0.74 * h);
      path.lineTo(0.86 * w, h);
      path.lineTo(0, h);
    } else {
      path.moveTo(0.12 * w, 0);
      path.lineTo(w, 0);
      path.lineTo(w, h);
      path.lineTo(0.14 * w, h);
      path.lineTo(0.02 * w, 0.74 * h);
      path.lineTo(0.16 * w, 0.55 * h);
      path.lineTo(0, 0.38 * h);
      path.lineTo(0.12 * w, 0.18 * h);
    }
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant _TornClipper oldDelegate) =>
      oldDelegate.left != left;
}
