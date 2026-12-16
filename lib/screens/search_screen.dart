import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_clients.dart';
import '../data/repositories.dart';
import '../models/models.dart';
import '../state/providers.dart';
import 'city_details_screen.dart';

/// Пошук міст (OpenWeatherMap Geocoding API) з додаванням в улюблені.
class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  List<CitySuggestion> _results = [];
  AppError? _error;
  bool _loading = false;
  int _seq = 0;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String q) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _search(q));
  }

  Future<void> _search(String q) async {
    final my = ++_seq;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await context.read<WeatherRepository>().search(q);
      if (my == _seq && mounted) setState(() => _results = r);
    } catch (e) {
      if (my == _seq && mounted) setState(() => _error = AppError.from(e));
    } finally {
      if (my == _seq && mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggle(CitySuggestion s) async {
    final fav = context.read<FavoritesProvider>();
    try {
      final existing = fav.find(s.name, s.country);
      if (existing != null) {
        await fav.remove(existing);
        _snack('«${s.localName}» видалено з улюблених');
      } else {
        await fav.add(s);
        _snack('«${s.localName}» додано в улюблені');
      }
    } catch (e) {
      _snack(AppError.from(e).message, error: true);
    }
  }

  void _snack(String t, {bool error = false}) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(t),
        backgroundColor: error ? Colors.red.shade700 : null,
        duration: const Duration(seconds: 2),
      ),
    );

  @override
  Widget build(BuildContext context) {
    final fav = context.watch<FavoritesProvider>();
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _ctrl,
          autofocus: true,
          onChanged: _onChanged,
          decoration: const InputDecoration(
            hintText: 'Назва міста (Львів, Berlin…)',
            border: InputBorder.none,
          ),
        ),
      ),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(),
          if (_error != null)
            ListTile(
              leading: const Icon(Icons.error_outline, color: Colors.red),
              title: Text(_error!.message),
            ),
          if (!_loading &&
              _error == null &&
              _results.isEmpty &&
              _ctrl.text.trim().length >= 2)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Нічого не знайдено'),
            ),
          if (_ctrl.text.trim().length < 2)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Введіть щонайменше 2 літери'),
            ),
          Expanded(
            child: ListView(
              children: [
                for (final s in _results)
                  ListTile(
                    leading: CircleAvatar(child: Text(s.country)),
                    title: Text(
                      s.localName == s.name
                          ? s.name
                          : '${s.localName} (${s.name})',
                    ),
                    subtitle: Text(
                      '${s.lat.toStringAsFixed(2)}, ${s.lon.toStringAsFixed(2)}',
                    ),
                    trailing: IconButton(
                      tooltip: fav.isFavorite(s.name, s.country)
                          ? 'Прибрати з улюблених'
                          : 'Додати в улюблені',
                      icon: Icon(
                        fav.isFavorite(s.name, s.country)
                            ? Icons.favorite
                            : Icons.favorite_border,
                        color: Colors.red,
                      ),
                      onPressed: () => _toggle(s),
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CityDetailsScreen(
                          name: s.name,
                          localName: s.localName,
                          country: s.country,
                          suggestion: s,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
