import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../models/genre.dart';
import '../services/audio_service.dart';
import 'app_toast.dart';

class GenreSelector extends StatefulWidget {
  final AudioService audioService;
  final bool isOpen;
  final VoidCallback onToggle;

  const GenreSelector({
    Key? key,
    required this.audioService,
    required this.isOpen,
    required this.onToggle,
  }) : super(key: key);

  @override
  _GenreSelectorState createState() => _GenreSelectorState();
}

class _GenreSelectorState extends State<GenreSelector> {
  final LayerLink _layerLink = LayerLink();
  OverlayEntry? _overlayEntry;

  @override
  void initState() {
    super.initState();
    if (widget.isOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showOverlay());
    }
  }

  @override
  void didUpdateWidget(covariant GenreSelector oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isOpen == oldWidget.isOpen) return;
    if (widget.isOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showOverlay());
    } else {
      _hideOverlay();
    }
  }

  void _showOverlay() {
    if (!mounted || _overlayEntry != null || !widget.isOpen) return;
    _overlayEntry = OverlayEntry(
      builder: (context) => Positioned.fill(
        child: Stack(
          children: [
            // Mobile frontend closes the menu when the rest of the page is
            // tapped. The popup itself sits above this barrier and keeps taps.
            GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: widget.onToggle,
              child: const SizedBox.expand(),
            ),
            CompositedTransformFollower(
              link: _layerLink,
              showWhenUnlinked: false,
              targetAnchor: Alignment.topLeft,
              followerAnchor: Alignment.bottomLeft,
              // Mirrors the frontend's zero-height anchor and
              // `.genre-list { left: 5px; bottom: 25px; }`.
              offset: const Offset(62, 15),
              child: Material(
                type: MaterialType.transparency,
                child: _GenreMenu(audioService: widget.audioService),
              ),
            ),
          ],
        ),
      ),
    );
    Overlay.of(context).insert(_overlayEntry!);
  }

  void _hideOverlay() {
    _overlayEntry?.remove();
    _overlayEntry = null;
  }

  @override
  void dispose() {
    _hideOverlay();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _layerLink,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onToggle,
        child: Container(
          width: 88,
          height: 88,
          decoration: BoxDecoration(
            color: const Color(0xEB0A161A),
            borderRadius: BorderRadius.circular(7),
          ),
          alignment: Alignment.center,
          child: Text(
            'GENRE',
            style: GoogleFonts.daysOne(
              fontSize: 10,
              color: const Color(0xFF84F3FF).withOpacity(
                widget.isOpen ? 1 : 0.6,
              ),
              shadows: widget.isOpen
                  ? [
                      Shadow(
                        color: const Color(0xFF84F3FF).withOpacity(0.35),
                        blurRadius: 6,
                      ),
                    ]
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _GenreRow extends StatelessWidget {
  final Genre genre;
  final VoidCallback onTap;

  const _GenreRow({required this.genre, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = genre.active
        ? const Color(0xFF84F3FF)
        : const Color(0xFF84F3FF).withOpacity(0.5);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: SizedBox(
          width: double.infinity,
          child: Text(
            genre.text,
            style: TextStyle(
              fontSize: 13,
              color: color,
              shadows: genre.active
                  ? [
                      Shadow(
                        color: const Color(0xFF84F3FF).withOpacity(0.55),
                        blurRadius: 7,
                      ),
                    ]
                  : null,
            ),
          ),
        ),
      ),
    );
  }
}

class _GenreMenu extends StatefulWidget {
  final AudioService audioService;

  const _GenreMenu({required this.audioService});

  @override
  State<_GenreMenu> createState() => _GenreMenuState();
}

class _GenreMenuState extends State<_GenreMenu> {
  String? _expandedGenre;

  AudioService get audioService => widget.audioService;

  void _setExpandedGenre(String? genre) {
    if (!mounted || _expandedGenre == genre) return;
    setState(() => _expandedGenre = genre);
  }

  void _toggleExpandedGenre(String genre) {
    _setExpandedGenre(_expandedGenre == genre ? null : genre);
  }

  void _toggleGenre(BuildContext context, Genre genre, {Genre? parent}) {
    final hasChildren = genre.children.isNotEmpty;
    final turningOff = genre.active;
    final broadGenreFallback = !hasChildren &&
        turningOff &&
        parent != null &&
        parent.active &&
        !parent.children.any((child) => child.active);
    final name = genre.text.isNotEmpty ? genre.text : genre.genre;

    audioService.toggleGenre(genre);
    if (broadGenreFallback) {
      final parentName = parent.text.isNotEmpty ? parent.text : parent.genre;
      AppToast.info(
        context,
        "You'll hear all $parentName tracks.",
        title: 'Genre',
        highlight: parentName,
      );
    } else {
      AppToast.info(
        context,
        turningOff
            ? "You won't hear $name in upcoming tracks."
            : "You'll also hear $name.",
        title: 'Genre',
        highlight: name,
      );
    }
  }

  Widget _buildGenreGroup(BuildContext context, Genre genre) {
    final hasChildren = genre.children.isNotEmpty;
    final expanded = _expandedGenre == genre.genre;

    return MouseRegion(
      onEnter: hasChildren ? (_) => _setExpandedGenre(genre.genre) : null,
      onExit: hasChildren
          ? (_) {
              if (_expandedGenre == genre.genre) _setExpandedGenre(null);
            }
          : null,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: _GenreRow(
                  genre: genre,
                  onTap: () => _toggleGenre(context, genre),
                ),
              ),
              if (hasChildren)
                SizedBox(
                  width: 32,
                  height: 32,
                  child: IconButton(
                    tooltip: expanded
                        ? 'Collapse ${genre.text} sub-genres'
                        : 'Expand ${genre.text} sub-genres',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    onPressed: () => _toggleExpandedGenre(genre.genre),
                    icon: AnimatedRotation(
                      turns: expanded ? 0.5 : 0,
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeInOut,
                      child: Icon(
                        Icons.chevron_right,
                        size: 20,
                        color: const Color(0xFF84F3FF)
                            .withValues(alpha: genre.active ? 1 : 0.5),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          if (hasChildren)
            ClipRect(
              child: AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeInOut,
                alignment: Alignment.topCenter,
                child: expanded
                    ? Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: Color(0x4784F3FF),
                                width: 1,
                              ),
                            ),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.only(left: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                for (final child in genre.children)
                                  _GenreRow(
                                    genre: child,
                                    onTap: () => _toggleGenre(
                                      context,
                                      child,
                                      parent: genre,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      )
                    : const SizedBox(width: double.infinity, height: 0),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: audioService,
      builder: (context, child) {
        return Container(
          width: 200,
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
          decoration: BoxDecoration(
            color: const Color(0xFF10191A).withOpacity(0.593),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final genre in audioService.genres)
                _buildGenreGroup(context, genre),
            ],
          ),
        );
      },
    );
  }
}
