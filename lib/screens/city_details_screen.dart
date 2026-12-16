import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../api/api_clients.dart';
import '../data/repositories.dart';
import '../models/models.dart';
import '../state/providers.dart';
import '../widgets/common.dart';

/// Деталі міста: поточна погода + 5-денний прогноз (з офлайн-кешем).
class CityDetailsScreen extends StatefulWidget {
  final String name;
  final String localName;
  final String country;
  final CitySuggestion? suggestion;
  const CityDetailsScreen({
    super.key,
    required this.name,
    required this.localName,
    required this.country,
    this.suggestion,
  });

  @override
  State<CityDetailsScreen> createState() => _CityDetailsScreenState();
}

class _CityDetailsScreenState extends State<CityDetailsScreen> {
  late Future<(Cached<WeatherNow>, Cached<Forecast>)> _future = _fetch();

  String get _q => '${widget.name},${widget.country}';

  Future<(Cached<WeatherNow>, Cached<Forecast>)> _fetch() async {
    final repo = context.read<WeatherRepository>();
    final r = await Future.wait([repo.current(_q), repo.forecast(_q)]);
    return (r[0] as Cached<WeatherNow>, r[1] as Cached<Forecast>);
  }

  Future<void> _toggleFavorite() async {
    final fav = context.read<FavoritesProvider>();
    final existing = fav.find(widget.name, widget.country);
    try {
      if (existing != null) {
        await fav.remove(existing);
      } else {
        final s =
            widget.suggestion ??
            CitySuggestion(
              widget.name,
              widget.localName,
              widget.country,
              null,
              0,
              0,
            );
        await fav.add(s);
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(AppError.from(e).message),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final isFav = context.watch<FavoritesProvider>().isFavorite(
      widget.name,
      widget.country,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.localName),
        actions: [
          IconButton(
            tooltip: isFav ? 'Прибрати з улюблених' : 'Додати в улюблені',
            icon: Icon(
              isFav ? Icons.favorite : Icons.favorite_border,
              color: Colors.red,
            ),
            onPressed: _toggleFavorite,
          ),
        ],
      ),
      body: FutureBuilder<(Cached<WeatherNow>, Cached<Forecast>)>(
        future: _future,
        builder: (context, s) {
          if (s.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (s.hasError) {
            final e = AppError.from(s.error!);
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      e.offline ? Icons.cloud_off : Icons.error_outline,
                      size: 64,
                      color: Colors.red.shade300,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      e.offline
                          ? '${e.message}.\nДля цього міста ще немає збережених даних.'
                          : e.message,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton.tonalIcon(
                      onPressed: () => setState(() => _future = _fetch()),
                      icon: const Icon(Icons.refresh),
                      label: const Text('Спробувати ще'),
                    ),
                  ],
                ),
              ),
            );
          }
          final (now, fc) = s.data!;
          final w = now.data;
          final offline = now.fromCache || fc.fromCache;
          return RefreshIndicator(
            onRefresh: () async {
              setState(() => _future = _fetch());
              await _future;
            },
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                if (offline)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: OfflineBadge(fc.savedAt),
                  ),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          weatherColor(w.icon).withValues(alpha: .35),
                          weatherColor(w.icon).withValues(alpha: .05),
                        ],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                    ),
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Icon(
                              weatherIcon(w.icon),
                              size: 72,
                              color: weatherColor(w.icon),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    fmtTemp(w.temp),
                                    style: const TextStyle(
                                      fontSize: 52,
                                      fontWeight: FontWeight.w300,
                                    ),
                                  ),
                                  Text(
                                    w.description,
                                    style: const TextStyle(fontSize: 16),
                                  ),
                                  Text(
                                    'Відчувається як ${fmtTemp(w.feelsLike)}',
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 18,
                          runSpacing: 6,
                          children: [
                            _stat(
                              Icons.thermostat,
                              'Мін / макс',
                              '${fmtTemp(w.tempMin)} / ${fmtTemp(w.tempMax)}',
                            ),
                            _stat(
                              Icons.water_drop_outlined,
                              'Вологість',
                              '${w.humidity}%',
                            ),
                            _stat(Icons.air, 'Вітер', '${w.wind} м/с'),
                            _stat(Icons.speed, 'Тиск', '${w.pressure} гПа'),
                            if (w.sunrise != null)
                              _stat(
                                Icons.wb_twilight,
                                'Схід',
                                DateFormat('HH:mm').format(w.sunrise!),
                              ),
                            if (w.sunset != null)
                              _stat(
                                Icons.nights_stay_outlined,
                                'Захід',
                                DateFormat('HH:mm').format(w.sunset!),
                              ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerRight,
                          child: Text(
                            '${now.fromCache ? 'Збережено' : 'Оновлено'}: ${savedLabel(now.savedAt)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 12, 4, 6),
                  child: Text(
                    'Найближчі 24 години',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                SizedBox(
                  height: 116,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: 8,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (_, i) {
                      final p = fc.data.points[i];
                      return Container(
                        width: 68,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: weatherColor(p.icon).withValues(alpha: .1),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              DateFormat('HH:mm').format(p.time),
                              style: const TextStyle(fontSize: 12),
                            ),
                            Icon(
                              weatherIcon(p.icon),
                              color: weatherColor(p.icon),
                            ),
                            Text(
                              fmtTemp(p.temp),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              '${p.pop}%',
                              style: const TextStyle(
                                fontSize: 10,
                                color: Colors.blueGrey,
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const Padding(
                  padding: EdgeInsets.fromLTRB(4, 14, 4, 6),
                  child: Text(
                    'Прогноз на 5 днів',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                Card(
                  child: Column(
                    children: [
                      for (final d in fc.data.daily)
                        ListTile(
                          leading: Icon(
                            weatherIcon(d.$4),
                            color: weatherColor(d.$4),
                          ),
                          title: Text(
                            toBeginningOfSentenceCase(
                              DateFormat('EEEE, d MMM', 'uk').format(d.$1),
                            ),
                          ),
                          subtitle: d.$5 >= 30 ? Text('опади ${d.$5}%') : null,
                          trailing: Text(
                            '${fmtTemp(d.$2)}  ${fmtTemp(d.$3)}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _stat(IconData icon, String label, String value) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: Colors.blueGrey),
          const SizedBox(width: 3),
          Text(
            label,
            style: const TextStyle(fontSize: 11, color: Colors.blueGrey),
          ),
        ],
      ),
      Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
    ],
  );
}
