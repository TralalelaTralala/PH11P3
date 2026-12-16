import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_clients.dart';
import '../models/models.dart';
import '../state/providers.dart';
import '../widgets/common.dart';
import 'city_details_screen.dart';
import 'search_screen.dart';
import 'settings_screen.dart';

/// Головний екран: улюблені міста + поточна погода по всіх.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() => context.read<FavoritesProvider>().load(
    context.read<AuthProvider>().user!.id,
  );

  Future<void> _open(FavoriteCity c) => Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => CityDetailsScreen(
        name: c.name,
        localName: c.localName,
        country: c.country,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final fav = context.watch<FavoritesProvider>();
    final config = context.watch<AppConfig>();
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Мої міста'),
            Text(
              auth.user?.name ?? '',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: config.simulateOffline
                ? 'Увімкнути мережу'
                : 'Офлайн-режим (тест)',
            icon: Icon(
              config.simulateOffline ? Icons.wifi_off : Icons.wifi,
              color: config.simulateOffline ? Colors.red : null,
            ),
            onPressed: () {
              config.setOffline(!config.simulateOffline);
              _load();
            },
          ),
          IconButton(
            tooltip: 'Оновити',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
          IconButton(
            tooltip: 'Налаштування',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SettingsScreen()),
            ),
          ),
          IconButton(
            tooltip: 'Вийти',
            icon: const Icon(Icons.logout),
            onPressed: () {
              fav.clear();
              auth.logout();
            },
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SearchScreen()),
          );
        },
        icon: const Icon(Icons.search),
        label: const Text('Знайти місто'),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
          children: [
            if (config.demoWeather)
              Container(
                padding: const EdgeInsets.all(8),
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: const Text(
                  'Погода: демо-сервер у форматі OpenWeatherMap (ключ не активний)',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 12),
                ),
              ),
            if (fav.listFromCache && fav.listSavedAt != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: OfflineBadge(fav.listSavedAt!),
              ),
            if (fav.error != null)
              Card(
                color: Colors.red.shade50,
                child: ListTile(
                  leading: Icon(
                    fav.error!.offline ? Icons.cloud_off : Icons.error_outline,
                    color: Colors.red,
                  ),
                  title: Text(fav.error!.message),
                  trailing: TextButton(
                    onPressed: _load,
                    child: const Text('Повторити'),
                  ),
                ),
              ),
            if (fav.loading && fav.cities.isEmpty)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (!fav.loading && fav.cities.isEmpty && fav.error == null)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Column(
                  children: [
                    Icon(Icons.location_city, size: 64, color: Colors.grey),
                    SizedBox(height: 8),
                    Text(
                      'Додайте улюблені міста через пошук',
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
            for (final c in fav.cities) _cityCard(c, fav.weather[c.key]),
          ],
        ),
      ),
    );
  }

  Widget _cityCard(FavoriteCity c, CityWeather? s) {
    final w = s?.weather?.data;
    final code = w?.icon ?? '04d';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(c),
        child: Container(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                weatherColor(code).withValues(alpha: .18),
                Colors.transparent,
              ],
              begin: Alignment.centerLeft,
              end: Alignment.centerRight,
            ),
          ),
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Icon(weatherIcon(code), size: 44, color: weatherColor(code)),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      c.localName,
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      s?.error != null && w == null
                          ? s!.error!.message
                          : w == null
                          ? 'Завантаження…'
                          : '${w.description} · ${fmtTemp(w.tempMin)} / ${fmtTemp(w.tempMax)}',
                      style: TextStyle(
                        color: s?.error != null && w == null
                            ? Colors.red
                            : null,
                      ),
                    ),
                    if (s?.weather?.fromCache == true) ...[
                      const SizedBox(height: 4),
                      OfflineBadge(s!.weather!.savedAt, compact: true),
                    ],
                  ],
                ),
              ),
              if (s?.loading == true && w == null)
                const SizedBox(
                  width: 24,
                  height: 24,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              else if (w != null)
                Text(
                  fmtTemp(w.temp),
                  style: const TextStyle(
                    fontSize: 34,
                    fontWeight: FontWeight.w300,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
