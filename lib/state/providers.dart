import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../api/api_clients.dart';
import '../data/repositories.dart';
import '../models/models.dart';

/// Авторизація (json-server-auth, JWT).
class AuthProvider extends ChangeNotifier {
  final AuthRepository repo;
  final SessionStore session;
  AuthProvider(this.repo, this.session) {
    _restore();
  }

  AppUser? user;
  bool busy = false;
  String? error;

  bool get loggedIn => user != null;

  /// Відновлення сесії, якщо токен ще дійсний.
  void _restore() {
    final t = session.token;
    final u = session.userJson;
    if (t == null || u == null) return;
    final exp = _exp(t);
    if (exp != null && DateTime.now().isAfter(exp)) {
      session.clear();
      return;
    }
    user = AppUser.fromJson(u);
  }

  static DateTime? _exp(String token) {
    try {
      final p = token.split('.')[1];
      final m = jsonDecode(
        utf8.decode(base64Url.decode(base64Url.normalize(p))),
      ) as Map<String, dynamic>;
      return DateTime.fromMillisecondsSinceEpoch(
        (m['exp'] as num).toInt() * 1000,
      );
    } catch (_) {
      return null;
    }
  }

  DateTime? get tokenExpires =>
      session.token == null ? null : _exp(session.token!);

  Future<bool> _run(Future<(String, AppUser)> Function() call) async {
    busy = true;
    error = null;
    notifyListeners();
    try {
      final (token, u) = await call();
      await session.save(token, jsonEncode(u.toJson()));
      user = u;
      return true;
    } catch (e) {
      error = AppError.from(e).message;
      return false;
    } finally {
      busy = false;
      notifyListeners();
    }
  }

  Future<bool> login(String email, String password) =>
      _run(() => repo.login(email, password));
  Future<bool> register(String name, String email, String password) =>
      _run(() => repo.register(name, email, password));

  Future<void> logout({String? reason}) async {
    await session.clear();
    user = null;
    error = reason;
    notifyListeners();
  }
}

/// Стан погоди для одного міста на головному екрані.
class CityWeather {
  Cached<WeatherNow>? weather;
  AppError? error;
  bool loading = false;
}

/// Улюблені міста + погода по всіх (dashboard).
class FavoritesProvider extends ChangeNotifier {
  final FavoritesRepository favoritesRepo;
  final WeatherRepository weatherRepo;
  FavoritesProvider(this.favoritesRepo, this.weatherRepo);

  int? userId;
  List<FavoriteCity> cities = [];
  final Map<String, CityWeather> weather = {};
  bool loading = false;
  bool listFromCache = false;
  DateTime? listSavedAt;
  AppError? error;

  bool isFavorite(String name, String country) => cities.any(
    (c) => c.name.toLowerCase() == name.toLowerCase() && c.country == country,
  );

  FavoriteCity? find(String name, String country) => cities
      .where(
        (c) =>
            c.name.toLowerCase() == name.toLowerCase() && c.country == country,
      )
      .firstOrNull;

  Future<void> load(int userId) async {
    this.userId = userId;
    loading = true;
    error = null;
    notifyListeners();
    try {
      final r = await favoritesRepo.list(userId);
      cities = r.data;
      listFromCache = r.fromCache;
      listSavedAt = r.savedAt;
    } catch (e) {
      error = AppError.from(e);
    }
    loading = false;
    notifyListeners();
    await refreshWeather();
  }

  /// Погода по всіх містах паралельно.
  Future<void> refreshWeather() async {
    await Future.wait(cities.map(_loadCity));
  }

  Future<void> _loadCity(FavoriteCity c) async {
    final s = weather.putIfAbsent(c.key, CityWeather.new)
      ..loading = true
      ..error = null;
    notifyListeners();
    try {
      // Поточна погода + прогноз (паралельно): обидва потрапляють в офлайн-кеш,
      // тож деталі будь-якого улюбленого міста відкриються і без мережі.
      final r = await Future.wait([
        weatherRepo.current(c.query),
        weatherRepo
            .forecast(c.query)
            .then<Object?>((f) => f)
            .catchError((_) => null),
      ]);
      s.weather = r.first as Cached<WeatherNow>;
    } catch (e) {
      s.error = AppError.from(e);
    }
    s.loading = false;
    notifyListeners();
  }

  Future<void> add(CitySuggestion s) async {
    final created = await favoritesRepo.add(s.toFavorite(userId!));
    cities = [...cities, created];
    notifyListeners();
    await _loadCity(created);
  }

  Future<void> remove(FavoriteCity c) async {
    await favoritesRepo.remove(c);
    cities = cities.where((x) => x.id != c.id).toList();
    weather.remove(c.key);
    notifyListeners();
  }

  void clear() {
    userId = null;
    cities = [];
    weather.clear();
    notifyListeners();
  }
}
