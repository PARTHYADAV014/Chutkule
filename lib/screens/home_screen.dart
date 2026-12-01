import 'package:flutter/material.dart';

import '../data/joke_item.dart';
import '../data/jokes_repository.dart';
import '../storage/portal_prefs.dart';
import 'joke_reader_screen.dart';
import 'web_portal_screen.dart';

/// Warm, clean reading home for the "500 Family Chutkule" book.
///
/// The search box doubles as the portal trigger: when the typed text equals the
/// saved access code the app clears the field, closes the keyboard and opens the
/// portal. Any other text filters the catalogue live.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> with WidgetsBindingObserver {
  final TextEditingController _searchController = TextEditingController();
  final JokesRepository _repo = JokesRepository.instance;
  final PortalPrefs _prefs = PortalPrefs.instance;

  String _accessPin = PortalPrefs.defaultAccessPin;
  String _keyword = '';
  String? _selectedCategory;
  bool _favoritesOnly = false;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadAll();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _searchController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshAccessPin();
    }
  }

  Future<void> _loadAll() async {
    await _repo.load();
    final String pin = await _prefs.accessPin();
    if (!mounted) {
      return;
    }
    setState(() {
      _accessPin = pin;
      _loading = false;
    });
  }

  /// Re-reads the access code every time the screen becomes visible again.
  Future<void> _refreshAccessPin() async {
    final String pin = await _prefs.accessPin();
    if (!mounted) {
      return;
    }
    setState(() => _accessPin = pin);
  }

  void _onSearchChanged(String value) {
    if (value.trim() == _accessPin) {
      _searchController.clear();
      FocusScope.of(context).unfocus();
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => const WebPortalScreen()),
      );
      return;
    }
    setState(() => _keyword = value);
  }

  void _openJoke(JokeItem joke) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => JokeReaderScreen(initialIndex: _repo.indexOfId(joke.id)),
      ),
    );
  }

  List<JokeItem> get _visibleJokes => _repo.filter(
        category: _selectedCategory,
        favoritesOnly: _favoritesOnly,
        keyword: _keyword,
      );

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final List<JokeItem> jokes = _visibleJokes;

    return Scaffold(
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _Header(
              title: '500 Family Chutkule',
              subtitle: '100% Parivarik aur Mazedaar Chutkule',
              controller: _searchController,
              onChanged: _onSearchChanged,
              readCount: _repo.readCount,
              total: _repo.totalCount,
              colors: colors,
            ),
            _CategoryStrip(
              categories: _repo.categories,
              total: _repo.totalCount,
              favoriteCount: _repo.favoriteCount,
              selectedCategory: _selectedCategory,
              favoritesOnly: _favoritesOnly,
              onSelectAll: () => setState(() {
                _selectedCategory = null;
                _favoritesOnly = false;
              }),
              onSelectFavorites: () => setState(() {
                _selectedCategory = null;
                _favoritesOnly = true;
              }),
              onSelectCategory: (String category) => setState(() {
                _selectedCategory = category;
                _favoritesOnly = false;
              }),
              colors: colors,
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : jokes.isEmpty
                      ? _EmptyState(colors: colors)
                      : ListView.builder(
                          padding: const EdgeInsets.fromLTRB(14, 6, 14, 24),
                          itemCount: jokes.length,
                          itemBuilder: (BuildContext context, int index) {
                            final JokeItem joke = jokes[index];
                            return _JokePreviewCard(
                              joke: joke,
                              isFavorite: _repo.isFavorite(joke.id),
                              isRead: _repo.isRead(joke.id),
                              onTap: () => _openJoke(joke),
                            );
                          },
                        ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.title,
    required this.subtitle,
    required this.controller,
    required this.onChanged,
    required this.readCount,
    required this.total,
    required this.colors,
  });

  final String title;
  final String subtitle;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final int readCount;
  final int total;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(30),
                ),
                child: Text(
                  'Read: $readCount / $total',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          TextField(
            controller: controller,
            onChanged: onChanged,
            autocorrect: false,
            enableSuggestions: false,
            enableIMEPersonalizedLearning: false,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: 'Search chutkule or category...',
              prefixIcon: const Icon(Icons.search_rounded),
              filled: true,
              fillColor: const Color(0xFFFFFBF3),
              contentPadding: const EdgeInsets.symmetric(vertical: 4),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryStrip extends StatelessWidget {
  const _CategoryStrip({
    required this.categories,
    required this.total,
    required this.favoriteCount,
    required this.selectedCategory,
    required this.favoritesOnly,
    required this.onSelectAll,
    required this.onSelectFavorites,
    required this.onSelectCategory,
    required this.colors,
  });

  final List<String> categories;
  final int total;
  final int favoriteCount;
  final String? selectedCategory;
  final bool favoritesOnly;
  final VoidCallback onSelectAll;
  final VoidCallback onSelectFavorites;
  final ValueChanged<String> onSelectCategory;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    final bool allSelected = selectedCategory == null && !favoritesOnly;
    return SizedBox(
      height: 46,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 14),
        children: <Widget>[
          _chip(
            label: 'All ($total)',
            selected: allSelected,
            onTap: onSelectAll,
          ),
          _chip(
            label: 'Favorites ($favoriteCount)',
            selected: favoritesOnly,
            onTap: onSelectFavorites,
          ),
          for (final String category in categories)
            _chip(
              label: category,
              selected: selectedCategory == category,
              onTap: () => onSelectCategory(category),
            ),
        ],
      ),
    );
  }

  Widget _chip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Padding(
      padding: const EdgeInsets.only(right: 8, top: 6, bottom: 6),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        labelStyle: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: selected ? colors.onPrimary : colors.onSurface,
        ),
        selectedColor: colors.primary,
        backgroundColor: colors.primaryContainer.withValues(alpha: 0.5),
        side: BorderSide(color: colors.primary.withValues(alpha: 0.25)),
        showCheckmark: false,
      ),
    );
  }
}

class _JokePreviewCard extends StatelessWidget {
  const _JokePreviewCard({
    required this.joke,
    required this.isFavorite,
    required this.isRead,
    required this.onTap,
  });

  final JokeItem joke;
  final bool isFavorite;
  final bool isRead;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      elevation: 1,
      color: const Color(0xFFFFFBF3),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.primary.withValues(alpha: 0.12)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                decoration: BoxDecoration(
                  color: colors.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '#${joke.id}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: colors.onPrimaryContainer,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      joke.category,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: colors.primary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      joke.text.replaceAll('\n', '  '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 14, height: 1.35),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                children: <Widget>[
                  Icon(
                    isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    size: 18,
                    color: isFavorite ? colors.primary : colors.outline,
                  ),
                  const SizedBox(height: 6),
                  Icon(
                    isRead ? Icons.check_circle_rounded : Icons.circle_outlined,
                    size: 16,
                    color: isRead ? colors.primary : colors.outline,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.colors});

  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.sentiment_satisfied_alt_rounded,
                size: 60, color: colors.primary),
            const SizedBox(height: 12),
            const Text(
              'Koi chutkula nahi mila',
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            const SizedBox(height: 6),
            Text(
              'Doosra shabd try kijiye ya category badal dijiye.',
              textAlign: TextAlign.center,
              style: TextStyle(color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
