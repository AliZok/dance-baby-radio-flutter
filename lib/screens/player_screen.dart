import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import '../services/audio_service.dart';
import '../services/auth_service.dart';
import '../services/playlist_service.dart';
import '../theme/app_colors.dart';
import '../widgets/stars_background.dart';
import '../widgets/led_lights_background.dart';
import '../widgets/video_background.dart';
import '../widgets/genre_selector.dart';
import '../widgets/app_header.dart';
import '../widgets/playlist_selector.dart';
import '../widgets/welcome_gate.dart';
import '../widgets/enjoy_music_explosion.dart';
import '../widgets/app_toast.dart';

/// Draws a solid right-pointing triangle (▶), matching the Nuxt frontend's
/// `.button-icon` CSS-border triangle trick, but as real vector geometry so
/// it always renders crisp, correctly centered and pointing right on every
/// device (the CSS border-hack can render inconsistently in Flutter).
class _RightTriangle extends StatelessWidget {
  final double width;
  final double height;
  final Color color;

  const _RightTriangle({
    required this.width,
    required this.height,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: Size(width, height),
      painter: _RightTrianglePainter(color),
    );
  }
}

class _RightTrianglePainter extends CustomPainter {
  final Color color;
  _RightTrianglePainter(this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, size.height / 2)
      ..lineTo(0, size.height)
      ..close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(covariant _RightTrianglePainter oldDelegate) =>
      oldDelegate.color != color;
}

class PlayerScreen extends StatefulWidget {
  final AudioService audioService;
  final AuthService authService;
  final PlaylistService playlistService;

  const PlayerScreen({
    Key? key,
    required this.audioService,
    required this.authService,
    required this.playlistService,
  }) : super(key: key);

  @override
  _PlayerScreenState createState() => _PlayerScreenState();
}

class _PlayerScreenState extends State<PlayerScreen> {
  // Default immersive state (matches Nuxt `notShowing = true`):
  // player + brand logo visible; chrome/controls hidden until a page tap.
  bool _showControls = false; // Volume / repeat / playlist / titles
  bool _showChrome = false; // Login, genre, next — off-screen until page tap
  bool _isGenreOpen = false;
  bool _isPlaylistOpen = false;
  bool _isNextPressed = false;

  /// Local scrub position while the user drags the timeline — avoids fighting
  /// the position stream and matches Nuxt `isSeeking`.
  bool _isScrubbing = false;
  double _scrubSeconds = 0;
  int _headerDismissToken = 0;
  bool _wasLiveMode = false;

  // --------------------------------------------------------------------------
  // Intro gate (Nuxt `WelcomeModal` loading state + `useIntroGate` black cover)
  //
  // The web paints a black boot cover, then the animated LOADING screen, and
  // only reveals the player once the first track can start instantly. Native
  // has no autoplay lock to wait for a tap, so the gate releases by itself the
  // moment the first track is really audible — the user must never see the
  // cover spinner or a half-loaded player as the first frame of the app.
  // --------------------------------------------------------------------------
  bool _introGateMounted = true;
  bool _introGateVisible = true;
  DateTime? _introGateShownAt;
  Timer? _introGateFadeTimer;

  /// Enjoy Music explosion — the Flutter twin of the web welcome blast.
  /// Mounted once, the moment the gate releases with audio actually on
  /// air; the music is already playing underneath it, exactly like the
  /// web version after the "Let's GO" tap.
  bool _enjoyMounted = false;
  bool _enjoyShown = false;

  /// A vertical-swipe reboot is already running.
  bool _restarting = false;

  /// Shortest time on screen, so a warm cache cannot make the gate flash.
  static const _introGateMinVisible = Duration(milliseconds: 900);

  /// Hard ceiling: a dead network must not trap the user behind the cover.
  /// Above the worst legitimate boot — the intro buffer race (10 s) plus one
  /// play budget on the origin track (10 s) plus the support hand-over (10 s).
  static const _introGateHardTimeout = Duration(seconds: 31);
  static const _introGateFade = Duration(milliseconds: 650);

  static const _chromeDuration = Duration(milliseconds: 340);
  static const _chromeCurve = Curves.easeOutCubic;

  @override
  void initState() {
    super.initState();
    _introGateShownAt = DateTime.now();
    // The web raises mode / player toasts from inside its own functions, not
    // from the button handler, so a deferred LIVE request still announces
    // itself when the gate releases. Hand the same ability to AudioService.
    widget.audioService.onToast = (message, title, kind) {
      if (!mounted) return;
      switch (kind) {
        case ServiceToastKind.error:
          AppToast.error(context, message, title: title);
        case ServiceToastKind.warning:
          AppToast.warning(context, message, title: title);
        case ServiceToastKind.success:
          AppToast.success(context, message, title: title);
        case ServiceToastKind.info:
          AppToast.info(context, message, title: title);
      }
    };
    // Nuxt `enterLiveMode()` sets `openGenres = false`. The GENRE button itself
    // disappears in live mode, so a stale open flag would pop the menu back
    // open the moment the user returns to shuffle.
    _wasLiveMode = widget.audioService.isLiveMode;
    widget.audioService.addListener(_onAudioServiceChanged);
    // Boot runs outside the widget tree (main.dart fires initialize() after
    // runApp), so the first ready state can easily land before this screen
    // ever subscribed to a notification.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _maybeReleaseIntroGate();
    });
  }

  void _onAudioServiceChanged() {
    final live = widget.audioService.isLiveMode;
    if (live && !_wasLiveMode && _isGenreOpen) {
      setState(() => _isGenreOpen = false);
    }
    _wasLiveMode = live;
    _maybeReleaseIntroGate();
  }

  /// Drops the LOADING cover — once, and only when audio is genuinely on air
  /// (or the hard timeout says the boot is not going to make it).
  void _maybeReleaseIntroGate() {
    if (!_introGateVisible) return;

    final shownAt = _introGateShownAt ?? DateTime.now();
    final elapsed = DateTime.now().difference(shownAt);
    final service = widget.audioService;

    // Same "actually audible" contract the service uses to clear its cover
    // spinner: playing, nothing buffering, and either the buffer reported ready
    // or the playhead already moving (a moving clock cannot lie about samples).
    final onAir = service.activeTrack != null &&
        service.isPlaying &&
        !service.isLoading &&
        (service.isAudioReady ||
            service.currentTime > const Duration(milliseconds: 80));
    final timedOut = elapsed >= _introGateHardTimeout;

    if (!onAir && !timedOut) return;
    if (!timedOut && elapsed < _introGateMinVisible) {
      // Ready before the minimum display time: re-check when it expires,
      // instead of waiting for an unrelated notifyListeners().
      _introGateFadeTimer?.cancel();
      _introGateFadeTimer = Timer(_introGateMinVisible - elapsed, () {
        if (mounted) _maybeReleaseIntroGate();
      });
      return;
    }

    // On air: start the Enjoy Music explosion over the fading gate.
    // (Timed out with no audio: no explosion — there is no music yet.)
    final showEnjoy = onAir && !_enjoyShown;
    if (showEnjoy) _enjoyShown = true;
    setState(() {
      _introGateVisible = false;
      if (showEnjoy) _enjoyMounted = true;
    });
    _introGateFadeTimer?.cancel();
    // Keep it mounted (and painting) through the fade, then drop it for good.
    _introGateFadeTimer = Timer(_introGateFade, () {
      _introGateFadeTimer = null;
      if (!mounted) return;
      setState(() => _introGateMounted = false);
    });
  }

  @override
  void dispose() {
    _introGateFadeTimer?.cancel();
    widget.audioService.removeListener(_onAudioServiceChanged);
    if (widget.audioService.onToast != null) {
      widget.audioService.onToast = null;
    }
    super.dispose();
  }

  String _formatDuration(Duration duration) {
    final minutes = duration.inMinutes;
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  void _closeOverlayMenus() {
    if (_isGenreOpen || _isPlaylistOpen) {
      setState(() {
        _isGenreOpen = false;
        _isPlaylistOpen = false;
      });
    }
    setState(() => _headerDismissToken++);
  }

  void _revealChrome() {
    _closeOverlayMenus();
    if (_showChrome && _showControls) return;
    setState(() {
      _showChrome = true;
      _showControls = true;
    });
  }

  void _onBackgroundTap() {
    _closeOverlayMenus();
    setState(() {
      // Empty-space tap is the only way to hide the sliding chrome.
      // If it is already hidden, the same tap reveals it.
      if (_showChrome || _showControls) {
        _showChrome = false;
        _showControls = false;
        _isGenreOpen = false;
        _isPlaylistOpen = false;
      } else {
        _showChrome = true;
        _showControls = true;
      }
    });
  }

  /// Horizontal swipe anywhere on the background: next track, in either
  /// direction — the same `playNextMusic` the Next button runs.
  void _onHorizontalSwipe(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 250) return;
    widget.audioService.playNextMusic(fromUser: true);
  }

  /// Vertical swipe anywhere on the background: reload the app from the
  /// very beginning, as if it had just launched.
  void _onVerticalSwipe(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (velocity.abs() < 250) return;
    unawaited(_restartFromScratch());
  }

  Future<void> _restartFromScratch() async {
    // Already rebooting, or the first boot has not finished yet — the app
    // is already loading from scratch, so there is nothing to restart.
    if (_restarting || _introGateVisible) return;
    _restarting = true;
    _introGateFadeTimer?.cancel();
    _introGateFadeTimer = null;
    setState(() {
      _showChrome = false;
      _showControls = false;
      _introGateMounted = true;
      _introGateVisible = true;
      _introGateShownAt = DateTime.now();
      _enjoyMounted = false;
      _enjoyShown = false;
    });
    try {
      await widget.audioService.restartFromScratch();
    } finally {
      _restarting = false;
    }
  }

  // Custom SVG path for the exact Repeat icon from the Nuxt project.
  // Frontend: `.repeat-icon { opacity: 0.4 }` / `.active { opacity: 1 }`.
  Widget _buildRepeatIcon(bool isActive) {
    return Opacity(
      opacity: isActive ? 1.0 : 0.4,
      child: SvgPicture.string(
        '''
        <svg xmlns="http://www.w3.org/2000/svg" width="25" height="25" fill="#52DCFF" class="bi bi-arrow-repeat" viewBox="0 0 16 16">
            <path d="M11.534 7h3.932a.25.25 0 0 1 .192.41l-1.966 2.36a.25.25 0 0 1-.384 0l-1.966-2.36a.25.25 0 0 1 .192-.41zm-11 2h3.932a.25.25 0 0 0 .192-.41L2.692 6.23a.25.25 0 0 0-.384 0L.342 8.59A.25.25 0 0 0 .534 9z" />
            <path fill-rule="evenodd" d="M8 3c-1.552 0-2.94.707-3.857 1.818a.5.5 0 1 1-.771-.636A6.002 6.002 0 0 1 13.917 7H12.9A5.002 5.002 0 0 0 8 3zM3.1 9a5.002 5.002 0 0 0 8.757 2.182.5.5 0 1 1 .771.636A6.002 6.002 0 0 1 2.083 9H3.1z" />
        </svg>
        ''',
        width: 25,
        height: 25,
      ),
    );
  }

  Widget _buildDefaultCoverBrand() {
    return Stack(
      fit: StackFit.expand,
      children: [
        Image.asset(
          'assets/images/background-dance-1.jpg',
          fit: BoxFit.cover,
        ),
        Align(
          // Frontend: `.back-logo { top: 71%; transform: translateY(-50%) }`.
          alignment: const Alignment(0, 0.42),
          child: IgnorePointer(
            child: SizedBox(
              width: 220,
              child: Text(
                'DANCE BABY RADIO',
                textAlign: TextAlign.center,
                style: GoogleFonts.daysOne(
                  fontSize: 20,
                  color: const Color(0xFFD8F6FF),
                  shadows: const [
                    Shadow(
                      color: Color(0xFF2B3D3C),
                      offset: Offset(5, 10),
                      blurRadius: 2,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      extendBody: true,
      extendBodyBehindAppBar: true,
      body: ListenableBuilder(
        listenable: widget.audioService,
        builder: (context, child) {
          final activeTrack = widget.audioService.activeTrack;
          final isPlaying = widget.audioService.isPlaying;
          final isLoading = widget.audioService.isLoading;
          final isRepeat = widget.audioService.isRepeat;
          final volume = widget.audioService.volume;
          final currentTime = widget.audioService.currentTime;
          final duration = widget.audioService.duration;
          final isLiveMode = widget.audioService.isLiveMode;

          // Check if video should be shown
          final shouldShowVideo = activeTrack != null &&
              (activeTrack.genre.contains('electronic') ||
                  activeTrack.genre.contains('relax'));

          return Stack(
            children: [
              // Video sits behind and blends through the dimmed cover for
              // electronic/relax, matching the mobile frontend layering.
              Positioned.fill(
                child: VideoBackground(shouldShow: shouldShowVideo),
              ),

              // Full-screen stretched cover — fills edge-to-edge (top/bottom
              // included). Dark translucent layer keeps it atmospheric while
              // allowing the video to show through.
              Positioned.fill(
                child: Opacity(
                  opacity: shouldShowVideo ? 0.46 : 0.58,
                  child: ColorFiltered(
                    colorFilter: const ColorFilter.mode(
                      Color(0x66000000),
                      BlendMode.srcATop,
                    ),
                    child: AnimatedSwitcher(
                      duration: const Duration(seconds: 1),
                      child: activeTrack?.cover.isNotEmpty == true
                          ? SizedBox.expand(
                              key: ValueKey(activeTrack!.cover),
                              child: CachedNetworkImage(
                                imageUrl: activeTrack.cover,
                                fit: BoxFit.fill,
                                width: double.infinity,
                                height: double.infinity,
                                alignment: Alignment.center,
                                placeholder: (context, url) => Image.asset(
                                  'assets/images/background-dance-1.jpg',
                                  fit: BoxFit.fill,
                                  width: double.infinity,
                                  height: double.infinity,
                                  alignment: Alignment.center,
                                ),
                                errorWidget: (context, url, error) =>
                                    Image.asset(
                                  'assets/images/background-dance-1.jpg',
                                  fit: BoxFit.fill,
                                  width: double.infinity,
                                  height: double.infinity,
                                  alignment: Alignment.center,
                                ),
                              ),
                            )
                          : Image.asset(
                              'assets/images/background-dance-1.jpg',
                              key: const ValueKey('default_bg'),
                              fit: BoxFit.fill,
                              width: double.infinity,
                              height: double.infinity,
                              alignment: Alignment.center,
                            ),
                    ),
                  ),
                ),
              ),

              const Positioned.fill(
                child: Opacity(
                  opacity: 0.5,
                  child: StarsBackground(),
                ),
              ),

              // LED light-dance equalizer (mirrors Nuxt LedLights) — sits
              // above stars, below chrome, and ignores pointer events.
              Positioned.fill(
                child: LedLightsBackground(
                  audioService: widget.audioService,
                ),
              ),

              // Captures empty-page taps and swipes; interactive controls
              // are painted later in this Stack and therefore win hit
              // testing. Horizontal swipe: next track. Vertical swipe:
              // reload the app from the very beginning.
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: _onBackgroundTap,
                  onHorizontalDragEnd: _onHorizontalSwipe,
                  onVerticalDragEnd: _onVerticalSwipe,
                ),
              ),

              // Playlist mode badge
              if (widget.audioService.isPlaylistMode)
                Positioned(
                  top: MediaQuery.of(context).padding.top + 52,
                  left: 16,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.45),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                          color: AppColors.primary.withOpacity(0.35)),
                    ),
                    child: Text(
                      '♪ ${widget.audioService.activePlaybackPlaylist?.name ?? 'Playlist'}',
                      style: const TextStyle(
                        color: AppColors.primary,
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),

              // 5. Main Player Box (Center)
              Center(
                child: Transform.translate(
                  offset: const Offset(0, -27.5),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24.0),
                    child: Stack(
                      alignment: Alignment.center,
                      clipBehavior: Clip.none,
                      children: [
                        // Animated Controls (Repeat on Right, Volume on Left)
                        // They slide out from behind the Player Card
                        AnimatedPositioned(
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeInOut,
                          // Both positions are inside the Stack's hit-test
                          // bounds. Previously these controls were painted at
                          // top:-45, visible but impossible to tap.
                          top: _showControls ? 5 : 60,
                          left: 0,
                          right: 0,
                          child: IgnorePointer(
                            ignoring: !_showControls,
                            child: AnimatedOpacity(
                              duration: const Duration(milliseconds: 300),
                              opacity: _showControls ? 1.0 : 0.0,
                              child: SizedBox(
                                width: 300,
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    // Volume Slider (Left side, NO speaker icon)
                                    Container(
                                      width: 100,
                                      height: 40,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF10191A)
                                            .withOpacity(0.78),
                                        borderRadius: BorderRadius.circular(30),
                                      ),
                                      alignment: Alignment.center,
                                      child: SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          activeTrackColor:
                                              const Color(0xFF58D1EF),
                                          inactiveTrackColor: Colors.white24,
                                          thumbColor: const Color(0xFF4E4E4E),
                                          trackHeight: 5.0,
                                          thumbShape:
                                              const RoundSliderThumbShape(
                                            enabledThumbRadius: 7.0,
                                          ),
                                          overlayShape:
                                              SliderComponentShape.noOverlay,
                                        ),
                                        child: Slider(
                                          value: volume,
                                          min: 0.0,
                                          max: 1.0,
                                          onChanged:
                                              widget.audioService.setVolume,
                                        ),
                                      ),
                                    ),

                                    Row(
                                      children: [
                                        // Playlist button + menu
                                        PlaylistSelector(
                                          authService: widget.authService,
                                          audioService: widget.audioService,
                                          playlistService:
                                              widget.playlistService,
                                          isOpen: _isPlaylistOpen,
                                          onOpenChanged: (open) {
                                            setState(() {
                                              _isPlaylistOpen = open;
                                              if (open) {
                                                _isGenreOpen = false;
                                                _showControls = true;
                                              }
                                            });
                                          },
                                        ),
                                        // Repeat is hidden in live mode (Nuxt also
                                        // hides it): the shared broadcast station is
                                        // not ours to loop, so there is no per-listener
                                        // repeat on air. Mirror the GENRE / Next `v-show`.
                                        if (!isLiveMode) ...[
                                          const SizedBox(width: 8),
                                          // Repeat — frontend: square 44×44, radius 7px;
                                          // active = icon opacity 1 + soft shadow (not neon blast)
                                          GestureDetector(
                                            onTap: () async {
                                              await widget.audioService
                                                  .toggleRepeat();
                                              if (!mounted) return;
                                              final on =
                                                  widget.audioService.isRepeat;
                                              // Nuxt toggleRepeat() copy.
                                              AppToast.info(
                                                this.context,
                                                on
                                                    ? 'This track will repeat when it ends.'
                                                    : 'Repeat off — next track will play as usual.',
                                                title: on
                                                    ? 'Repeat on'
                                                    : 'Repeat off',
                                              );
                                            },
                                            behavior: HitTestBehavior.opaque,
                                            child: AnimatedContainer(
                                              duration: const Duration(
                                                  milliseconds: 180),
                                              width: 44,
                                              height: 44,
                                              decoration: BoxDecoration(
                                                color: const Color(0xEB0A161A),
                                                borderRadius:
                                                    BorderRadius.circular(7),
                                                boxShadow: isRepeat
                                                    ? [
                                                        BoxShadow(
                                                          color: const Color(
                                                            0xFF52DCFF,
                                                          ).withOpacity(0.2),
                                                          blurRadius: 8,
                                                          offset: const Offset(
                                                              0, 2),
                                                        ),
                                                      ]
                                                    : null,
                                              ),
                                              alignment: Alignment.center,
                                              child: _buildRepeatIcon(isRepeat),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),

                        // Player Card
                        Padding(
                          // Reserve real layout space for the controls so they
                          // remain tappable while visually sliding from behind
                          // the card.
                          padding: const EdgeInsets.only(top: 55),
                          child: GestureDetector(
                            onTap: _revealChrome,
                            child: Container(
                              width: 300,
                              padding:
                                  const EdgeInsets.fromLTRB(18, 40, 18, 18),
                              decoration: BoxDecoration(
                                color:
                                    const Color(0xFF0C0C0C).withOpacity(0.64),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(
                                  color: const Color(0xFF003E47),
                                  width: 1,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: const Color(0xFF111A1E)
                                        .withOpacity(0.8),
                                    blurRadius: 30,
                                  ),
                                ],
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  // Cover Image / Play Button. Only the centered
                                  // play area owns the playback tap; tapping the
                                  // poster around it reaches the card and toggles
                                  // the sliding details, as on mobile web.
                                  Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      // Cover Image
                                      Container(
                                        width: 240,
                                        height: 240,
                                        decoration: BoxDecoration(
                                          borderRadius:
                                              BorderRadius.circular(20),
                                          boxShadow: isPlaying
                                              ? [
                                                  BoxShadow(
                                                    color:
                                                        const Color(0xFF84F3FF)
                                                            .withOpacity(0.16),
                                                    blurRadius: 12,
                                                    spreadRadius: 4,
                                                  ),
                                                ]
                                              : [],
                                        ),
                                        child: ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(20),
                                          child: activeTrack
                                                      ?.cover.isNotEmpty ==
                                                  true
                                              ? CachedNetworkImage(
                                                  imageUrl: activeTrack!.cover,
                                                  fit: BoxFit.cover,
                                                  placeholder: (context, url) =>
                                                      _buildDefaultCoverBrand(),
                                                  errorWidget: (context, url,
                                                          error) =>
                                                      _buildDefaultCoverBrand(),
                                                )
                                              : _buildDefaultCoverBrand(),
                                        ),
                                      ),

                                      // Ripple Loading Spinner
                                      if (isLoading)
                                        const SpinKitRipple(
                                          color: Color(0xFF64EEFF),
                                          size: 150,
                                        ),

                                      // Play Button Overlay (when paused and not loading).
                                      // Hidden while audio is running; while paused
                                      // the circle stays clearly visible over the cover.
                                      if (!isLoading)
                                        GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () {
                                            _revealChrome();
                                            widget.audioService.playMusic();
                                          },
                                          child: Opacity(
                                            opacity: isPlaying ? 0 : 0.92,
                                            child: Container(
                                              width: 150,
                                              height: 150,
                                              decoration: BoxDecoration(
                                                color: const Color(
                                                  0xFF10191A,
                                                ).withOpacity(0.78),
                                                shape: BoxShape.circle,
                                              ),
                                              alignment: Alignment.center,
                                              child: Padding(
                                                padding: const EdgeInsets.only(
                                                  left: 6,
                                                ),
                                                child: _RightTriangle(
                                                  width: 28,
                                                  height: 38,
                                                  color: const Color(
                                                    0xFF52DCFF,
                                                  ).withOpacity(0.7),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 16),

                                  // Seek Slider — commit on finger-up only
                                  // (Nuxt: isSeeking + seek on change), so a
                                  // drag cannot race into the next track.
                                  // Live radio follows the station clock, so the
                                  // track timeline is not shown there.
                                  if (!isLiveMode)
                                    SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          activeTrackColor:
                                              const Color(0xFF58D1EF),
                                          inactiveTrackColor: Colors.white24,
                                          thumbColor: const Color(0xFF4E4E4E),
                                          trackHeight: 4.0,
                                          thumbShape:
                                              const RoundSliderThumbShape(
                                            enabledThumbRadius: 8.0,
                                          ),
                                        ),
                                        child: Slider(
                                          value: () {
                                            final maxSecs = duration.inSeconds >
                                                    0
                                                ? duration.inSeconds.toDouble()
                                                : 1.0;
                                            final raw = _isScrubbing
                                                ? _scrubSeconds
                                                : currentTime.inSeconds
                                                    .toDouble();
                                            return raw.clamp(0.0, maxSecs);
                                          }(),
                                          min: 0.0,
                                          max: duration.inSeconds > 0
                                              ? duration.inSeconds.toDouble()
                                              : 1.0,
                                          onChangeStart: (val) {
                                            setState(() {
                                              _isScrubbing = true;
                                              _scrubSeconds = val;
                                            });
                                          },
                                          onChanged: (val) {
                                            setState(() => _scrubSeconds = val);
                                          },
                                          onChangeEnd: (val) {
                                            setState(() {
                                              _isScrubbing = false;
                                              _scrubSeconds = val;
                                            });
                                            widget.audioService.seek(
                                              Duration(seconds: val.toInt()),
                                            );
                                          },
                                        ),
                                      ),

                                  // Mobile frontend keeps metadata collapsed on
                                  // first render (`max-h-0`) and slides it open
                                  // when the player body is tapped.
                                  ClipRect(
                                    child: AnimatedSize(
                                      duration: const Duration(seconds: 1),
                                      curve: Curves.easeInOut,
                                      alignment: Alignment.topCenter,
                                      child: _showControls
                                          ? Padding(
                                              padding: const EdgeInsets.only(
                                                left: 8,
                                                right: 8,
                                                top: 8,
                                              ),
                                              child: Row(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                mainAxisAlignment:
                                                    MainAxisAlignment
                                                        .spaceBetween,
                                                children: [
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          activeTrack?.title ??
                                                              'Dance Baby Radio',
                                                          style:
                                                              const TextStyle(
                                                            color: Color(
                                                                0xFF23C1D2),
                                                            fontSize: 12,
                                                            fontWeight:
                                                                FontWeight.bold,
                                                          ),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                        ),
                                                        Text(
                                                          activeTrack?.artist ??
                                                              '',
                                                          style: TextStyle(
                                                            color: const Color(
                                                              0xFF23C1D2,
                                                            ).withOpacity(0.7),
                                                            fontSize: 10,
                                                          ),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Text(
                                                    '${_formatDuration(currentTime)} / '
                                                    '${_formatDuration(duration)}',
                                                    style: TextStyle(
                                                      color: Colors.white
                                                          .withOpacity(0.6),
                                                      fontSize: 9,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            )
                                          : const SizedBox(
                                              width: double.infinity,
                                              height: 0,
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // 6. Genre — Nuxt `v-show="!isLiveMode"`: hidden only in live
              // mode (a playlist is still a valid shuffle source); slides in
              // from the left edge with the chrome.
              if (!isLiveMode)
                AnimatedPositioned(
                  duration: _chromeDuration,
                  curve: _chromeCurve,
                  bottom: 27 + MediaQuery.of(context).padding.bottom,
                  left: _showChrome ? 20 : -120,
                  child: IgnorePointer(
                    ignoring: !_showChrome,
                    child: GenreSelector(
                      audioService: widget.audioService,
                      isOpen: _isGenreOpen,
                      onToggle: () {
                        setState(() {
                          _isGenreOpen = !_isGenreOpen;
                          if (_isGenreOpen) _isPlaylistOpen = false;
                        });
                      },
                    ),
                  ),
                ),

              // 7. Next — Nuxt `v-show="!isLiveMode"`: the shared live
              // station is not ours to skip, so the button disappears in live
              // mode. Slides in from the right edge with the chrome.
              if (!isLiveMode)
                AnimatedPositioned(
                  duration: _chromeDuration,
                  curve: _chromeCurve,
                  bottom: 27 + MediaQuery.of(context).padding.bottom,
                  right: _showChrome ? 20 : -120,
                  child: IgnorePointer(
                    ignoring: !_showChrome,
                    child: GestureDetector(
                      onTapDown: (_) => setState(() => _isNextPressed = true),
                      onTapUp: (_) => setState(() => _isNextPressed = false),
                      onTapCancel: () => setState(() => _isNextPressed = false),
                      onTap: () {
                        // Block further presses while the upcoming track's fate
                        // is still undecided.
                        if (widget.audioService.isNextLoading) return;
                        _closeOverlayMenus();
                        widget.audioService.playNextMusic(fromUser: true);
                      },
                      child: AnimatedOpacity(
                        duration: const Duration(milliseconds: 180),
                        opacity: widget.audioService.isNextLoading
                            ? 1
                            : (_isNextPressed ? 1 : 0.7),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          width: 91,
                          height: 89,
                          decoration: BoxDecoration(
                            color: const Color(0xEB0A161A),
                            borderRadius: BorderRadius.circular(7),
                            boxShadow: (_isNextPressed ||
                                    widget.audioService.isNextLoading)
                                ? [
                                    BoxShadow(
                                      color: const Color(
                                        0xFF52DCFF,
                                      ).withOpacity(0.22),
                                      blurRadius: 10,
                                      offset: const Offset(0, 2),
                                    ),
                                  ]
                                : null,
                          ),
                          alignment: Alignment.center,
                          child: widget.audioService.isNextLoading
                              ? const SpinKitRipple(
                                  color: Color(0xFF64EEFF),
                                  size: 44,
                                )
                              : Padding(
                                  padding: const EdgeInsets.only(left: 3),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      _RightTriangle(
                                        width: 12,
                                        height: 16,
                                        color: const Color(0xFF52DCFF)
                                            .withOpacity(
                                          _isNextPressed ? 1 : 0.7,
                                        ),
                                      ),
                                      const SizedBox(width: 3),
                                      _RightTriangle(
                                        width: 12,
                                        height: 16,
                                        color: const Color(0xFF52DCFF)
                                            .withOpacity(
                                          _isNextPressed ? 1 : 0.7,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                        ),
                      ),
                    ),
                  ),
                ),

              // Header — slides in from top (login / account menu)
              AppHeader(
                authService: widget.authService,
                audioService: widget.audioService,
                playlistService: widget.playlistService,
                dismissToken: _headerDismissToken,
                visible: _showChrome,
                onChromeTap: _revealChrome,
              ),

              // Intro gate — the native twin of the web's WelcomeModal
              // LOADING screen. It covers header, chrome and player alike,
              // so the very first thing the user sees is the radio already
              // playing. Browsers need the "Let's GO" tap to unlock audio;
              // here initialize() goes on air by itself and the cover fades
              // out the moment the first track is audible.
              //
              // The keys on these two Positioneds are load-bearing, and
              // they must sit HERE, on the Stack's direct children. The
              // previous fix put the key on EnjoyMusicExplosion itself —
              // one level too deep, so it did nothing: 650 ms after the
              // gate releases, its Positioned is removed from this Stack,
              // and Flutter matches unkeyed children by position. The
              // explosion's Positioned slid into the gate's old slot, its
              // whole subtree (including the blast's AnimationController)
              // was thrown away and mounted fresh — the blast played
              // twice. Keyed Positioneds are matched by key, so the
              // explosion's state survives the gate's removal.
              if (_introGateMounted)
                Positioned.fill(
                  key: const ValueKey('intro-gate'),
                  child: IgnorePointer(
                    child: AnimatedOpacity(
                      opacity: _introGateVisible ? 1 : 0,
                      duration: _introGateFade,
                      curve: Curves.easeOut,
                      child: const WelcomeGate(),
                    ),
                  ),
                ),

              // Enjoy Music explosion — same blast as the web "Let's GO"
              // welcome (v3): mist bursts out, the text zooms in from
              // far away, then zooms forward out of the frame while
              // fading. Music is already playing under it.
              if (_enjoyMounted)
                Positioned.fill(
                  key: const ValueKey('enjoy-music-explosion'),
                  child: EnjoyMusicExplosion(
                    onFinished: () {
                      if (!mounted) return;
                      setState(() => _enjoyMounted = false);
                    },
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
