double _d(Object? v) => v is num ? v.toDouble() : double.tryParse('$v') ?? 0;

/// Користувач json-server-auth.
class AppUser {
  final int id;
  final String email;
  final String name;
  const AppUser({required this.id, required this.email, required this.name});

  factory AppUser.fromJson(Map<String, dynamic> j) => AppUser(
    id: (j['id'] as num).toInt(),
    email: j['email'] as String,
    name: (j['name'] as String?) ?? (j['email'] as String).split('@').first,
  );

  Map<String, dynamic> toJson() => {'id': id, 'email': email, 'name': name};
}

/// Улюблене місто (колекція /favorites у json-server, привʼязана до userId).
class FavoriteCity {
  final int? id;
  final int userId;
  final String name;
  final String localName;
  final String country;
  final double lat;
  final double lon;
  final DateTime addedAt;

  const FavoriteCity({
    this.id,
    required this.userId,
    required this.name,
    required this.localName,
    required this.country,
    required this.lat,
    required this.lon,
    required this.addedAt,
  });

  /// Запит до OpenWeatherMap: q=Lviv,UA
  String get query => '$name,$country';
  String get key => '${name.toLowerCase()},${country.toLowerCase()}';

  factory FavoriteCity.fromJson(Map<String, dynamic> j) => FavoriteCity(
    id: (j['id'] as num?)?.toInt(),
    userId: (j['userId'] as num).toInt(),
    name: j['name'] as String,
    localName: (j['localName'] as String?) ?? j['name'] as String,
    country: j['country'] as String,
    lat: _d(j['lat']),
    lon: _d(j['lon']),
    addedAt: DateTime.tryParse(j['addedAt'] as String? ?? '') ?? DateTime.now(),
  );

  Map<String, dynamic> toJson() => {
    'id': ?id,
    'userId': userId,
    'name': name,
    'localName': localName,
    'country': country,
    'lat': lat,
    'lon': lon,
    'addedAt': addedAt.toIso8601String(),
  };
}

/// Результат пошуку міста (OpenWeatherMap Geocoding API /geo/1.0/direct).
class CitySuggestion {
  final String name;
  final String localName;
  final String country;
  final String? state;
  final double lat;
  final double lon;

  const CitySuggestion(
    this.name,
    this.localName,
    this.country,
    this.state,
    this.lat,
    this.lon,
  );

  factory CitySuggestion.fromJson(Map<String, dynamic> j) {
    final local = (j['local_names'] as Map<String, dynamic>?)?['uk'] as String?;
    return CitySuggestion(
      j['name'] as String,
      local ?? j['name'] as String,
      j['country'] as String,
      j['state'] as String?,
      _d(j['lat']),
      _d(j['lon']),
    );
  }

  FavoriteCity toFavorite(int userId) => FavoriteCity(
    userId: userId,
    name: name,
    localName: localName,
    country: country,
    lat: lat,
    lon: lon,
    addedAt: DateTime.now(),
  );
}

/// Поточна погода (GET /weather?q={city}).
class WeatherNow {
  final String city;
  final double temp;
  final double feelsLike;
  final double tempMin;
  final double tempMax;
  final int humidity;
  final int pressure;
  final double wind;
  final String description;
  final String icon;
  final DateTime time;
  final DateTime? sunrise;
  final DateTime? sunset;

  const WeatherNow({
    required this.city,
    required this.temp,
    required this.feelsLike,
    required this.tempMin,
    required this.tempMax,
    required this.humidity,
    required this.pressure,
    required this.wind,
    required this.description,
    required this.icon,
    required this.time,
    this.sunrise,
    this.sunset,
  });

  static DateTime? _ts(Object? v) => v == null
      ? null
      : DateTime.fromMillisecondsSinceEpoch((v as num).toInt() * 1000);

  factory WeatherNow.fromJson(Map<String, dynamic> j) {
    final w = (j['weather'] as List).first as Map<String, dynamic>;
    final m = j['main'] as Map<String, dynamic>;
    final sys = j['sys'] as Map<String, dynamic>? ?? {};
    return WeatherNow(
      city: j['name'] as String,
      temp: _d(m['temp']),
      feelsLike: _d(m['feels_like']),
      tempMin: _d(m['temp_min'] ?? m['temp']),
      tempMax: _d(m['temp_max'] ?? m['temp']),
      humidity: (m['humidity'] as num).toInt(),
      pressure: (m['pressure'] as num).toInt(),
      wind: _d((j['wind'] as Map<String, dynamic>)['speed']),
      description: w['description'] as String,
      icon: w['icon'] as String,
      time: _ts(j['dt'])!,
      sunrise: _ts(sys['sunrise']),
      sunset: _ts(sys['sunset']),
    );
  }
}

/// Точка прогнозу (крок 3 години).
class ForecastPoint {
  final DateTime time;
  final double temp;
  final String description;
  final String icon;
  final int pop; // імовірність опадів, %
  const ForecastPoint(
    this.time,
    this.temp,
    this.description,
    this.icon,
    this.pop,
  );

  factory ForecastPoint.fromJson(Map<String, dynamic> j) {
    final w = (j['weather'] as List).first as Map<String, dynamic>;
    return ForecastPoint(
      DateTime.fromMillisecondsSinceEpoch((j['dt'] as num).toInt() * 1000),
      _d((j['main'] as Map<String, dynamic>)['temp']),
      w['description'] as String,
      w['icon'] as String,
      ((_d(j['pop'])) * 100).round(),
    );
  }
}

/// 5-денний прогноз (GET /forecast?q={city}).
class Forecast {
  final String city;
  final List<ForecastPoint> points;
  const Forecast(this.city, this.points);

  factory Forecast.fromJson(Map<String, dynamic> j) =>
      Forecast((j['city'] as Map<String, dynamic>)['name'] as String, [
        for (final p in j['list'] as List)
          ForecastPoint.fromJson(p as Map<String, dynamic>),
      ]);

  /// По днях: дата, мін, макс, іконка в середині дня, макс. імовірність опадів.
  List<(DateTime, double, double, String, int)> get daily {
    final byDay = <DateTime, List<ForecastPoint>>{};
    for (final p in points) {
      byDay
          .putIfAbsent(
            DateTime(p.time.year, p.time.month, p.time.day),
            () => [],
          )
          .add(p);
    }
    return [
      for (final e in byDay.entries)
        (
          e.key,
          e.value.map((p) => p.temp).reduce((a, b) => a < b ? a : b),
          e.value.map((p) => p.temp).reduce((a, b) => a > b ? a : b),
          (e.value.firstWhere(
            (p) => p.time.hour >= 12,
            orElse: () => e.value.last,
          )).icon,
          e.value.map((p) => p.pop).reduce((a, b) => a > b ? a : b),
        ),
    ];
  }
}

/// Дані з позначкою: з мережі чи з офлайн-кешу, і коли збережені.
class Cached<T> {
  final T data;
  final DateTime savedAt;
  final bool fromCache;
  const Cached(this.data, this.savedAt, {this.fromCache = false});
}
