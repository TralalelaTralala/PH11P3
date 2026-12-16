import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'demo_weather_server.dart';

/// Помилка з повідомленням для користувача.
class AppError implements Exception {
  final String message;
  final bool offline;
  final int? status;
  const AppError(this.message, {this.offline = false, this.status});
  @override
  String toString() => message;

  /// Централізоване перетворення DioException.
  factory AppError.from(Object e, {String service = 'Сервер'}) {
    if (e is AppError) return e;
    if (e is DioException) {
      if (e.error is AppError) return e.error as AppError;
      switch (e.type) {
        case DioExceptionType.connectionError:
        case DioExceptionType.connectionTimeout:
        case DioExceptionType.receiveTimeout:
        case DioExceptionType.sendTimeout:
          return AppError(
            '$service недоступний: немає зʼєднання',
            offline: true,
          );
        case DioExceptionType.badResponse:
          final code = e.response?.statusCode ?? 0;
          final body = e.response?.data;
          final msg = body is String
              ? body
              : (body is Map ? '${body['message'] ?? ''}' : '');
          return switch (code) {
            400 when msg.isNotEmpty => AppError(_translate(msg), status: code),
            401 when service == 'OpenWeatherMap' => const AppError(
              'OpenWeatherMap: недійсний або ще не активований API-ключ',
              status: 401,
            ),
            401 || 403 => AppError(
              msg.contains('expired')
                  ? 'Сесія завершилась, увійдіть знову'
                  : 'Потрібна авторизація',
              status: code,
            ),
            404 => const AppError('Місто не знайдено', status: 404),
            429 => const AppError(
              'Забагато запитів, спробуйте за хвилину',
              status: 429,
            ),
            >= 500 => AppError(
              '$service: помилка сервера ($code)',
              status: code,
            ),
            _ => AppError('$service: помилка запиту ($code)', status: code),
          };
        default:
          return AppError('$service: ${e.message ?? 'невідома помилка'}');
      }
    }
    if (e is FormatException || e is TypeError) {
      return const AppError('Некоректна відповідь сервера');
    }
    return AppError('$e');
  }

  static String _translate(String m) => switch (m) {
    'Email already exists' => 'Користувач з таким email вже існує',
    'Cannot find user' => 'Користувача не знайдено',
    'Incorrect password' => 'Невірний пароль',
    'Password is too short' => 'Пароль закороткий (мінімум 4 символи)',
    'Email format is invalid' => 'Некоректний email',
    'Email and password are required' => 'Вкажіть email і пароль',
    _ => m,
  };
}

/// Конфігурація: URL json-server і ключ OWM (не в коді: --dart-define або налаштування).
class AppConfig extends ChangeNotifier {
  final SharedPreferences prefs;
  AppConfig(this.prefs);

  static const _defServer = String.fromEnvironment(
    'JSON_SERVER_URL',
    defaultValue: 'http://localhost:3030',
  );
  static const _defKey = String.fromEnvironment('OWM_KEY');

  String get serverUrl => prefs.getString('serverUrl') ?? _defServer;
  String? get owmKey {
    final k = prefs.getString('owmKey') ?? _defKey;
    return k.isEmpty ? null : k;
  }

  /// Демо-погода: немає ключа або увімкнено вручну.
  bool get demoWeather => prefs.getBool('demoWeather') ?? owmKey == null;

  /// Імітація офлайну (для перевірки кешу без вимикання Wi-Fi).
  bool simulateOffline = false;

  Future<void> setServerUrl(String v) async {
    await prefs.setString('serverUrl', v.trim());
    notifyListeners();
  }

  Future<void> setOwmKey(String v) async {
    v.trim().isEmpty
        ? await prefs.remove('owmKey')
        : await prefs.setString('owmKey', v.trim());
    notifyListeners();
  }

  Future<void> setDemoWeather(bool v) async {
    await prefs.setBool('demoWeather', v);
    notifyListeners();
  }

  void setOffline(bool v) {
    simulateOffline = v;
    notifyListeners();
  }
}

/// Відхиляє всі запити, коли увімкнено імітацію офлайну.
class OfflineInterceptor extends Interceptor {
  final AppConfig config;
  OfflineInterceptor(this.config);

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    if (config.simulateOffline) {
      return handler.reject(
        DioException(
          requestOptions: options,
          type: DioExceptionType.connectionError,
          message: 'offline',
        ),
      );
    }
    handler.next(options);
  }
}

/// Справжній OpenWeatherMap або демо-сервер (той самий формат JSON).
class _WeatherAdapter implements HttpClientAdapter {
  final AppConfig config;
  final HttpClientAdapter real = Dio().httpClientAdapter;
  final HttpClientAdapter demo;
  _WeatherAdapter(this.config, this.demo);

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) => config.demoWeather
      ? demo.fetch(o, body, cancel)
      : real.fetch(o, body, cancel);

  @override
  void close({bool force = false}) {}
}

/// Dio для OpenWeatherMap: ключ додається інтерсептором.
Dio createWeatherDio(AppConfig config, {HttpClientAdapter? demo}) {
  final dio = Dio(
    BaseOptions(
      baseUrl: 'https://api.openweathermap.org',
      connectTimeout: const Duration(seconds: 8),
      receiveTimeout: const Duration(seconds: 10),
    ),
  );
  dio.httpClientAdapter = _WeatherAdapter(config, demo ?? DemoWeatherServer());
  dio.interceptors.addAll([
    OfflineInterceptor(config),
    InterceptorsWrapper(
      onRequest: (o, h) {
        o.queryParameters['appid'] = config.owmKey ?? 'DEMO';
        o.queryParameters.putIfAbsent('units', () => 'metric');
        o.queryParameters.putIfAbsent('lang', () => 'ua');
        h.next(o);
      },
    ),
  ]);
  return dio;
}

/// Сховище сесії (JWT від json-server-auth + користувач).
class SessionStore {
  final SharedPreferences prefs;
  SessionStore(this.prefs);

  String? get token => prefs.getString('session.token');
  Map<String, dynamic>? get userJson {
    final s = prefs.getString('session.user');
    return s == null ? null : jsonDecode(s) as Map<String, dynamic>;
  }

  Future<void> save(String token, String userJson) async {
    await prefs.setString('session.token', token);
    await prefs.setString('session.user', userJson);
  }

  Future<void> clear() async {
    await prefs.remove('session.token');
    await prefs.remove('session.user');
  }
}

/// Dio для json-server: base URL з конфігу, Bearer-токен, 401 -> вихід.
Dio createServerDio(
  AppConfig config,
  SessionStore session, {
  required void Function() onUnauthorized,
}) {
  final dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 5),
      receiveTimeout: const Duration(seconds: 8),
      headers: {'Content-Type': 'application/json'},
    ),
  );
  dio.interceptors.addAll([
    OfflineInterceptor(config),
    InterceptorsWrapper(
      onRequest: (o, h) {
        o.baseUrl = config.serverUrl;
        final t = session.token;
        if (t != null &&
            !o.path.startsWith('/login') &&
            !o.path.startsWith('/register')) {
          o.headers['Authorization'] = 'Bearer $t';
        }
        h.next(o);
      },
      onError: (e, h) {
        final p = e.requestOptions.path;
        if (e.response?.statusCode == 401 &&
            !p.startsWith('/login') &&
            !p.startsWith('/register')) {
          onUnauthorized();
        }
        h.next(e);
      },
    ),
  ]);
  return dio;
}
