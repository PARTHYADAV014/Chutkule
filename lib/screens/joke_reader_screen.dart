import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/joke_item.dart';
import '../data/jokes_repository.dart';
import 'home_screen.dart';

/// Comfortable, distraction-free joke reader.
///
/// Swipe left/right (or use the Previous / Next buttons) to move through the
/// book. When [isAlibiMode] is true the reader opens on a realistic mid-book
/// joke so the session looks like genuine reading.
class JokeReaderScreen extends StatefulWidget {
  const JokeReaderScreen({
    super.key,
    this.initialIndex = 0,
    this.isAlibiMode = false,
  });

  /// Index inside [allJokes] to open first.
  final int initialIndex;

  /// When true, opens on a random mid-book joke and shows a reading badge.
  final bool isAlibiMode;

  @override
  State<JokeReaderScreen> createState() => _JokeReaderScreenState();
}

class _JokeReaderScreenState extends State<JokeReaderScreen>
    with WidgetsBindingObserver {
  static const MethodChannel _guard =
      MethodChannel('com.desi.parivarik_chutkule/system_guard');

  static const double _minFontSize = 14.0;
  static const double _maxFontSize = 34.0;

  final JokesRepository _repo = JokesRepository.instance;
  late final PageController _controller;

  int _index = 0;
  double _fontSize = 20.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    _index = widget.isAlibiMode
        ? 75 + math.Random().nextInt(346)
        : widget.initialIndex.clamp(0, _repo.totalCount - 1);
    _controller = PageController(initialPage: _index);

    _repo.markRead(_repo.jokeAt(_index).id);

    // If the app is already in the foreground, release the guard once the
    // first frame is comfortably on screen.
    if (WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      _releaseGuardSoon();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _releaseGuardSoon();
    }
  }

  /// Calls the native guard after a short delay, ignoring platforms without it.
  void _releaseGuardSoon() {
    Future<void>.delayed(const Duration(milliseconds: 350), () async {
      try {
        await _guard.invokeMethod<void>('setSecureFlag', false);
      } catch (_) {
        // Native handler is optional; ignore when it is not available.
      }
    });
  }

  void _onPageChanged(int page) {
    setState(() => _index = page);
    _repo.markRead(_repo.jokeAt(page).id);
  }

  void _goTo(int page) {
    final int safe = page.clamp(0, _repo.totalCount - 1);
    if (safe == _index) {
      return;
    }
    _controller.animateToPage(
      safe,
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
    );
  }

  void _changeFontSize(double delta) {
    setState(() {
      _fontSize = (_fontSize + delta).clamp(_minFontSize, _maxFontSize);
    });
  }

  Future<void> _toggleFavorite() async {
    final JokeItem joke = _repo.jokeAt(_index);
    final bool nowFavorite = await _repo.toggleFavorite(joke.id);
    if (!mounted) {
      return;
    }
    setState(() {});
    _showToast(
      nowFavorite
          ? 'Chutkula favorites mein add ho gaya'
          : 'Favorites se hata diya',
    );
  }

  Future<void> _copyJoke() async {
    final JokeItem joke = _repo.jokeAt(_index);
    final String share = 'Chutkula #${joke.id} (${joke.category})\n'
        '${joke.text}\n\n'
        '— 500 Family Chutkule';
    await Clipboard.setData(ClipboardData(text: share));
    if (!mounted) {
      return;
    }
    _showToast('Chutkula copy ho gaya');
  }

  /// Lightweight, self-dismissing toast drawn on the overlay.
  void _showToast(String message) {
    final OverlayState? overlay = Overlay.maybeOf(context);
    if (overlay == null) {
      return;
    }
    final OverlayEntry entry = OverlayEntry(
      builder: (BuildContext overlayContext) {
        return Positioned(
          left: 24,
          right: 24,
          bottom: 96,
          child: IgnorePointer(
            child: Center(
              child: Material(
                color: Colors.transparent,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xE63E2A15),
                    borderRadius: BorderRadius.circular(24),
                  ),
                  child: Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
    overlay.insert(entry);
    Future<void>.delayed(const Duration(milliseconds: 1600), () {
      if (entry.mounted) {
        entry.remove();
      }
    });
  }

  void _goHome() {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(builder: (_) => const HomeScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final JokeItem joke = _repo.jokeAt(_index);
    final bool isFavorite = _repo.isFavorite(joke.id);

    return PopScope(
      canPop: Navigator.canPop(context),
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop) {
          _goHome();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Chutkule Reader'),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_rounded),
            tooltip: 'Ghar',
            onPressed: _goHome,
          ),
          actions: <Widget>[
            IconButton(
              tooltip: 'Chhota font',
              onPressed: () => _changeFontSize(-2),
              icon: const Text('A-', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
            IconButton(
              tooltip: 'Bada font',
              onPressed: () => _changeFontSize(2),
              icon: const Text('A+', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ],
        ),
        body: Column(
          children: <Widget>[
            if (widget.isAlibiMode)
              Container(
                width: double.infinity,
                color: colors.primaryContainer,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Text(
                  'Reading #${_index + 1} of 500',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _repo.totalCount,
                onPageChanged: _onPageChanged,
                itemBuilder: (BuildContext context, int index) {
                  return _JokePage(
                    joke: _repo.jokeAt(index),
                    fontSize: _fontSize,
                  );
                },
              ),
            ),
            _BottomBar(
              index: _index,
              total: _repo.totalCount,
              isFavorite: isFavorite,
              colors: colors,
              onPrevious: () => _goTo(_index - 1),
              onNext: () => _goTo(_index + 1),
              onToggleFavorite: _toggleFavorite,
              onCopy: _copyJoke,
            ),
          ],
        ),
      ),
    );
  }
}

/// Single swipeable page holding one joke.
class _JokePage extends StatelessWidget {
  const _JokePage({required this.joke, required this.fontSize});

  final JokeItem joke;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      child: Card(
        elevation: 2,
        color: const Color(0xFFFFFBF3),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: colors.primary.withValues(alpha: 0.18)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Chutkula #${joke.id} / 500',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.primary,
                      ),
                    ),
                  ),
                  _CategoryPill(category: joke.category),
                ],
              ),
              const SizedBox(height: 20),
              Text(
                joke.text,
                style: TextStyle(
                  fontSize: fontSize,
                  height: 1.5,
                  fontWeight: FontWeight.w500,
                  color: const Color(0xFF3E2A15),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CategoryPill extends StatelessWidget {
  const _CategoryPill({required this.category});

  final String category;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: colors.primaryContainer,
        borderRadius: BorderRadius.circular(30),
      ),
      child: Text(
        category,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: colors.onPrimaryContainer,
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.index,
    required this.total,
    required this.isFavorite,
    required this.colors,
    required this.onPrevious,
    required this.onNext,
    required this.onToggleFavorite,
    required this.onCopy,
  });

  final int index;
  final int total;
  final bool isFavorite;
  final ColorScheme colors;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToggleFavorite;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final bool atStart = index <= 0;
    final bool atEnd = index >= total - 1;
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(
          color: const Color(0xFFFFF7E8),
          border: Border(top: BorderSide(color: colors.primary.withValues(alpha: 0.15))),
        ),
        child: Row(
          children: <Widget>[
            OutlinedButton.icon(
              onPressed: atStart ? null : onPrevious,
              icon: const Icon(Icons.chevron_left_rounded),
              label: const Text('Previous'),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Favourite',
              onPressed: onToggleFavorite,
              icon: Icon(
                isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                color: colors.primary,
              ),
            ),
            IconButton(
              tooltip: 'Copy',
              onPressed: onCopy,
              icon: const Icon(Icons.content_copy_rounded),
            ),
            const Spacer(),
            OutlinedButton.icon(
              onPressed: atEnd ? null : onNext,
              icon: const Icon(Icons.chevron_right_rounded),
              label: const Text('Next'),
            ),
          ],
        ),
      ),
    );
  }
}
