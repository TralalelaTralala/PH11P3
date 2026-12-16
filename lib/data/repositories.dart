import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api/api_clients.dart';
import '../models/models.dart';

/// Офлайн-кеш: JSON відповіді + час збереження.
class OfflineCache {
  final SharedPreferences prefs;
  OfflineCache(this.prefs);

  Future<void> put(String key, Object? json) => prefs.setString(
    'offline.$key',
    jsonEncode({'savedAt': DateTime.now().toIso8601String(), 'data': json}),
  );

  (Object?, DateTime)? get(String key) {
    final s = prefs.getString('offline.$key');
    if (s == null) return null;
    final m = jsonDecode(s) as Map<String, dynamic>;
    return (m['data'], DateTime.parse(m['savedAt'] as String));
  }
}

/// Погода: спершу мережа, при помилці - останні збережені дані.
class WeatherRepository {
  final Dio dio;
  final OfflineCache cache;
  WeatherRepository(this.dio, this.cache);

  Future<Cached<T>> _networkFirst<T>(
    String key,
    Future<Map<String, dynamic>> Function() fetch,
    T Function(Map<String, dynamic>) parse,
  ) async {
    try {
      final json = await fetch();
      final data = parse(json);
      await cache.put(key, json);
      return Cached(data, DateTime.now());
    } catch (e) {
      final err = AppError.from(e, service: 'OpenWeatherMap');
      final c = cache.get(key);
      // Кеш показуємо лише коли проблема зі звʼязком, а не «місто не знайдено».
      if (c != null &&
          (err.offline || (err.status ?? 0) >= 500 || err.status == 401)) {
        return Cached(
          parse(c.$1 as Map<String, dynamic>),
          c.$2,
          fromCache: true,
        );
      }
      throw err;
    }
  }

  /// GET /data/2.5/weather?q={city}
  Future<Cached<WeatherNow>> current(String city) => _networkFirst(
    'weather.${city.toLowerCase()}',
    () async => (await dio.get<Map<String, dynamic>>(
      '/data/2.5/weather',
      queryParameters: {'q': city},
    )).data!,
    WeatherNow.fromJson,
  );

  /// GET /data/2.5/forecast?q={city}
  Future<Cached<Forecast>> forecast(String city) => _networkFirst(
    'forecast.${city.toLowerCase()}',
    () async => (await dio.get<Map<String, dynamic>>(
      '/data/2.5/forecast',
      queryParameters: {'q': city},
    )).data!,
    Forecast.fromJson,
  );

  /// Пошук міст: GET /geo/1.0/direct?q=&limit=5
  Future<List<CitySuggestion>> search(String q) async {
    if (q.trim().length < 2) return [];
    try {
      final r = await dio.get<List<dynamic>>(
        '/geo/1.0/direct',
        queryParameters: {'q': q.trim(), 'limit': 6},
      );
      // Geocoding повертає дублікати (місто і область) - лишаємо унікальні.
      final seen = <String>{};
      return [
        for (final c in r.data!)
          if (seen.add('${(c as Map)['name']}|${c['country']}'))
            CitySuggestion.fromJson(c as Map<String, dynamic>),
      ];
    } catch (e) {
      throw AppError.from(e, service: 'OpenWeatherMap');
    }
  }
}

/// Авторизація через json-server-auth: POST /register, POST /login.
class AuthRepository {
  final Dio dio;
  AuthRepository(this.dio);

  Future<(String token, AppUser user)> _auth(
    String path,
    Map<String, dynamic> body,
  ) async {
    try {
      final r = await dio.post<Map<String, dynamic>>(path, data: body);
      return (
        r.data!['accessToken'] as String,
        AppUser.fromJson(r.data!['user'] as Map<String, dynamic>),
      );
    } catch (e) {
      throw AppError.from(e, service: 'json-server');
    }
  }

  Future<(String, AppUser)> login(String email, String password) => _auth(
    '/login',
    {'email': email.trim().toLowerCase(), 'password': password},
  );

  Future<(String, AppUser)> register(
    String name,
    String email,
    String password,
  ) => _auth('/register', {
    'email': email.trim().toLowerCase(),
    'password': password,
    'name': name.trim(),
  });
}

/// Улюблені міста користувача в json-server (/favorites, доступ лише власнику).
class FavoritesRepository {
  final Dio dio;
  final OfflineCache cache;
  FavoritesRepository(this.dio, this.cache);

  /// GET /favorites?userId= ; офлайн - список з кешу.
  Future<Cached<List<FavoriteCity>>> list(int userId) async {
    final key = 'favorites.$userId';
    List<FavoriteCity> parse(Object? j) => [
      for (final f in j as List)
        FavoriteCity.fromJson(f as Map<String, dynamic>),
    ];
    try {
      final r = await dio.get<List<dynamic>>(
        '/favorites',
        queryParameters: {'userId': userId, '_sort': 'addedAt'},
      );
      await cache.put(key, r.data);
      return Cached(parse(r.data), DateTime.now());
    } catch (e) {
      // Особливість json-server-auth (маршрут 600): для користувача без
      // жодного запису GET повертає 403 «Private resource access» замість [].
      if (e is DioException &&
          e.response?.statusCode == 403 &&
          '${e.response?.data}'.contains('owner id')) {
        await cache.put(key, []);
        return Cached(<FavoriteCity>[], DateTime.now());
      }
      final err = AppError.from(e, service: 'json-server');
      final c = cache.get(key);
      if (err.offline && c != null) {
        return Cached(parse(c.$1), c.$2, fromCache: true);
      }
      throw err;
    }
  }

  /// POST /favorites
  Future<FavoriteCity> add(FavoriteCity city) async {
    try {
      final r = await dio.post<Map<String, dynamic>>(
        '/favorites',
        data: city.toJson(),
      );
      final created = FavoriteCity.fromJson(r.data!);
      await _updateCache(created.userId, (list) => [...list, created.toJson()]);
      return created;
    } catch (e) {
      throw AppError.from(e, service: 'json-server');
    }
  }

  /// DELETE /favorites/{id}
  Future<void> remove(FavoriteCity city) async {
    try {
      await dio.delete<dynamic>('/favorites/${city.id}');
      await _updateCache(
        city.userId,
        (list) => list.where((f) => (f as Map)['id'] != city.id).toList(),
      );
    } catch (e) {
      throw AppError.from(e, service: 'json-server');
    }
  }

  /// Write-through: офлайн-список міст завжди відповідає останнім змінам.
  Future<void> _updateCache(
    int userId,
    List<dynamic> Function(List<dynamic>) change,
  ) async {
    final key = 'favorites.$userId';
    final current = (cache.get(key)?.$1 as List<dynamic>?) ?? <dynamic>[];
    await cache.put(key, change(current));
  }
}
