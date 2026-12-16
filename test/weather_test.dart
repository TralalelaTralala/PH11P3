import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:weather_app/api/api_clients.dart';
import 'package:weather_app/api/demo_weather_server.dart';
import 'package:weather_app/data/repositories.dart';
import 'package:weather_app/state/providers.dart';

/// Мінімальний json-server-auth у памʼяті.
class FakeJsonServer implements HttpClientAdapter {
  final users = <Map<String, dynamic>>[];
  final favorites = <Map<String, dynamic>>[];
  int _fav = 0;

  ResponseBody _r(Object body, int status) => ResponseBody.fromString(
    jsonEncode(body),
    status,
    headers: {
      Headers.contentTypeHeader: ['application/json'],
    },
  );

  String _token(int id) =>
      'x.${base64Url.encode(utf8.encode(jsonEncode({'sub': '$id', 'exp': DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600})))}.y';

  int? _user(RequestOptions o) {
    final h = o.headers['Authorization'] as String?;
    if (h == null) return null;
    final p = jsonDecode(
      utf8.decode(
        base64Url.decode(base64Url.normalize(h.substring(7).split('.')[1])),
      ),
    );
    return int.parse(p['sub'] as String);
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    final data = o.data is Map
        ? Map<String, dynamic>.from(o.data as Map)
        : <String, dynamic>{};
    switch ((o.method, o.uri.path)) {
      case ('POST', '/register'):
        if (users.any((u) => u['email'] == data['email'])) {
          return _r('Email already exists', 400);
        }
        final u = {
          'id': users.length + 1,
          'email': data['email'],
          'name': data['name'],
        };
        users.add({...u, 'password': data['password']});
        return _r({'accessToken': _token(u['id'] as int), 'user': u}, 201);
      case ('POST', '/login'):
        final u = users.where((u) => u['email'] == data['email']).firstOrNull;
        if (u == null) return _r('Cannot find user', 400);
        if (u['password'] != data['password']) {
          return _r('Incorrect password', 400);
        }
        return _r({
          'accessToken': _token(u['id'] as int),
          'user': {...u}..remove('password'),
        }, 200);
    }
    final uid = _user(o);
    if (uid == null) return _r('Missing authorization header', 401);
    if (o.uri.path == '/favorites' && o.method == 'GET') {
      final mine = favorites.where((f) => f['userId'] == uid).toList();
      // Як справжній json-server-auth: порожній список -> 403.
      if (mine.isEmpty) {
        return _r(
          'Private resource access: entity must have a reference to the owner id',
          403,
        );
      }
      return _r(mine, 200);
    }
    if (o.uri.path == '/favorites' && o.method == 'POST') {
      if (data['userId'] != uid) {
        return _r(
          'Private resource access: entity must have a reference to the owner id',
          403,
        );
      }
      final f = {...data, 'id': ++_fav};
      favorites.add(f);
      return _r(f, 201);
    }
    if (o.method == 'DELETE') {
      favorites.removeWhere(
        (f) => '/favorites/${f['id']}' == o.uri.path && f['userId'] == uid,
      );
      return _r({}, 200);
    }
    return _r({}, 404);
  }

  @override
  void close({bool force = false}) {}
}

Future<(AppConfig, SessionStore, OfflineCache)> deps() async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  return (AppConfig(prefs), SessionStore(prefs), OfflineCache(prefs));
}

void main() {
  test('current weather and 5-day forecast in OpenWeatherMap format', () async {
    final (config, _, cache) = await deps();
    final repo = WeatherRepository(
      createWeatherDio(config, demo: DemoWeatherServer(latency: Duration.zero)),
      cache,
    );
    final now = await repo.current('Lviv,UA');
    expect(now.data.city, 'Lviv');
    expect(now.fromCache, isFalse);
    final f = await repo.forecast('Lviv,UA');
    expect(f.data.points, hasLength(40));
    expect(f.data.daily.length, inInclusiveRange(5, 6));
  });

  test('city search (geocoding) works in Ukrainian and English', () async {
    final (config, _, cache) = await deps();
    final repo = WeatherRepository(
      createWeatherDio(config, demo: DemoWeatherServer(latency: Duration.zero)),
      cache,
    );
    expect((await repo.search('Льв')).single.name, 'Lviv');
    expect((await repo.search('ber')).single.localName, 'Берлін');
    expect(await repo.search('x'), isEmpty);
  });

  test('offline: last forecast is shown from cache with timestamp', () async {
    final (config, _, cache) = await deps();
    final repo = WeatherRepository(
      createWeatherDio(config, demo: DemoWeatherServer(latency: Duration.zero)),
      cache,
    );
    final online = await repo.forecast('Odesa,UA');
    config.setOffline(true);
    final offline = await repo.forecast('Odesa,UA');
    expect(offline.fromCache, isTrue);
    expect(
      offline.savedAt.difference(online.savedAt).inSeconds.abs(),
      lessThan(2),
    );
    expect(offline.data.points.first.temp, online.data.points.first.temp);
    // Місто без кешу офлайн -> зрозуміла помилка.
    await expectLater(
      repo.current('Rome,IT'),
      throwsA(isA<AppError>().having((e) => e.offline, 'offline', isTrue)),
    );
  });

  test('unknown city -> "Місто не знайдено", not cached data', () async {
    final (config, _, cache) = await deps();
    final repo = WeatherRepository(
      createWeatherDio(config, demo: DemoWeatherServer(latency: Duration.zero)),
      cache,
    );
    await expectLater(
      repo.current('Atlantis'),
      throwsA(
        isA<AppError>().having((e) => e.message, 'm', 'Місто не знайдено'),
      ),
    );
  });

  test(
    'register, login, favorites per user (json-server), logout on 401',
    () async {
      final (config, session, cache) = await deps();
      final server = FakeJsonServer();
      var unauthorized = 0;
      final dio = createServerDio(
        config,
        session,
        onUnauthorized: () => unauthorized++,
      )..httpClientAdapter = server;
      final auth = AuthProvider(AuthRepository(dio), session);

      expect(await auth.register('Олена', 'olena@test.ua', 'secret1'), isTrue);
      expect(auth.user!.name, 'Олена');
      expect(await auth.register('X', 'olena@test.ua', 'secret1'), isFalse);
      expect(auth.error, 'Користувач з таким email вже існує');
      expect(await auth.login('olena@test.ua', 'wrong'), isFalse);
      expect(auth.error, 'Невірний пароль');
      expect(await auth.login('OLENA@test.ua', 'secret1'), isTrue);

      final weather = WeatherRepository(
        createWeatherDio(
          config,
          demo: DemoWeatherServer(latency: Duration.zero),
        ),
        cache,
      );
      final favs = FavoritesProvider(FavoritesRepository(dio, cache), weather);
      await favs.load(auth.user!.id);
      final lviv = (await weather.search('Lviv')).single;
      final kyiv = (await weather.search('Київ')).single;
      await favs.add(lviv);
      await favs.add(kyiv);
      expect(server.favorites, hasLength(2));
      expect(favs.weather['lviv,ua']!.weather!.data.city, 'Lviv');

      await favs.remove(favs.find('Lviv', 'UA')!);
      expect(server.favorites.single['name'], 'Kyiv');

      // Другий користувач не бачить міст першого.
      await auth.logout();
      await auth.register('Андрій', 'andriy@test.ua', 'secret2');
      final r = await FavoritesRepository(dio, cache).list(auth.user!.id);
      expect(r.data, isEmpty);

      await session.clear();
      await expectLater(
        FavoritesRepository(dio, cache).list(1),
        throwsA(isA<AppError>()),
      );
      expect(unauthorized, 1);
    },
  );

  test('favorites list is available offline from cache', () async {
    final (config, session, cache) = await deps();
    final server = FakeJsonServer();
    final dio = createServerDio(config, session, onUnauthorized: () {})
      ..httpClientAdapter = server;
    final auth = AuthProvider(AuthRepository(dio), session);
    await auth.register('Марія', 'maria@test.ua', 'secret3');
    final weather = WeatherRepository(
      createWeatherDio(config, demo: DemoWeatherServer(latency: Duration.zero)),
      cache,
    );
    final favs = FavoritesProvider(FavoritesRepository(dio, cache), weather);
    await favs.load(auth.user!.id);
    await favs.add((await weather.search('Odesa')).single);
    // Без повторного load: кеш списку оновлюється одразу при додаванні.

    config.setOffline(true);
    final offline = FavoritesProvider(FavoritesRepository(dio, cache), weather);
    await offline.load(auth.user!.id);
    expect(offline.listFromCache, isTrue);
    expect(offline.cities.single.name, 'Odesa');
    expect(offline.weather['odesa,ua']!.weather!.fromCache, isTrue);
    // Прогноз теж закешовано без відкриття деталей.
    final fc = await weather.forecast('Odesa,UA');
    expect(fc.fromCache, isTrue);
  });
}
