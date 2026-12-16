import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// Демо-сервер OpenWeatherMap (поки ключ не активний / його немає).
/// Відповідає тим самим JSON, що й справжній API:
///   /data/2.5/weather, /data/2.5/forecast, /geo/1.0/direct.
class DemoWeatherServer implements HttpClientAdapter {
  DemoWeatherServer({this.latency = const Duration(milliseconds: 350)});
  final Duration latency;

  /// name, uk, country, lat, lon, середня t° у грудні
  static const cities = <(String, String, String, double, double, double)>[
    ('Kyiv', 'Київ', 'UA', 50.45, 30.52, -1),
    ('Lviv', 'Львів', 'UA', 49.84, 24.03, -1.5),
    ('Odesa', 'Одеса', 'UA', 46.48, 30.72, 3),
    ('Kharkiv', 'Харків', 'UA', 49.99, 36.23, -3),
    ('Dnipro', 'Дніпро', 'UA', 48.46, 35.05, -1),
    ('Zaporizhzhia', 'Запоріжжя', 'UA', 47.84, 35.14, 0),
    ('Vinnytsia', 'Вінниця', 'UA', 49.23, 28.47, -2),
    ('Ivano-Frankivsk', 'Івано-Франківськ', 'UA', 48.92, 24.71, -2),
    ('Uzhhorod', 'Ужгород', 'UA', 48.62, 22.29, 1),
    ('Chernivtsi', 'Чернівці', 'UA', 48.29, 25.94, -1),
    ('Ternopil', 'Тернопіль', 'UA', 49.55, 25.59, -2),
    ('Lutsk', 'Луцьк', 'UA', 50.75, 25.34, -1.5),
    ('Rivne', 'Рівне', 'UA', 50.62, 26.25, -1.5),
    ('Poltava', 'Полтава', 'UA', 49.59, 34.55, -2.5),
    ('Chernihiv', 'Чернігів', 'UA', 51.50, 31.29, -2.5),
    ('Sumy', 'Суми', 'UA', 50.91, 34.80, -3.5),
    ('Mykolaiv', 'Миколаїв', 'UA', 46.97, 31.99, 2),
    ('Zhytomyr', 'Житомир', 'UA', 50.25, 28.66, -2),
    ('Cherkasy', 'Черкаси', 'UA', 49.44, 32.06, -1.5),
    ('Khmelnytskyi', 'Хмельницький', 'UA', 49.42, 26.99, -2),
    ('Warsaw', 'Варшава', 'PL', 52.23, 21.01, 0),
    ('Krakow', 'Краків', 'PL', 50.06, 19.94, 0),
    ('Berlin', 'Берлін', 'DE', 52.52, 13.40, 2),
    ('Prague', 'Прага', 'CZ', 50.08, 14.44, 1),
    ('Vienna', 'Відень', 'AT', 48.21, 16.37, 2),
    ('Paris', 'Париж', 'FR', 48.86, 2.35, 6),
    ('London', 'Лондон', 'GB', 51.51, -0.13, 7),
    ('Rome', 'Рим', 'IT', 41.90, 12.50, 10),
    ('Barcelona', 'Барселона', 'ES', 41.39, 2.17, 12),
    ('Lisbon', 'Лісабон', 'PT', 38.72, -9.14, 13),
    ('Istanbul', 'Стамбул', 'TR', 41.01, 28.98, 9),
    ('Oslo', 'Осло', 'NO', 59.91, 10.75, -3),
    ('New York', 'Нью-Йорк', 'US', 40.71, -74.01, 3),
    ('Tokyo', 'Токіо', 'JP', 35.68, 139.69, 8),
  ];

  static const _conds = [
    (800, 'Clear', 'чисте небо', '01'),
    (801, 'Clouds', 'невелика хмарність', '02'),
    (803, 'Clouds', 'хмарно', '04'),
    (804, 'Clouds', 'суцільна хмарність', '04'),
    (600, 'Snow', 'невеликий сніг', '13'),
    (500, 'Rain', 'невеликий дощ', '10'),
    (701, 'Mist', 'туман', '50'),
  ];

  static int _seed(String s) =>
      s.codeUnits.fold(17, (a, c) => (a * 31 + c) & 0x7fffffff);

  (String, String, String, double, double, double)? _find(String q) {
    final name = q.split(',').first.trim().toLowerCase();
    for (final c in cities) {
      if (c.$1.toLowerCase() == name || c.$2.toLowerCase() == name) return c;
    }
    return null;
  }

  Map<String, dynamic> _point(
    (String, String, String, double, double, double) c,
    DateTime t,
  ) {
    final r = Random(_seed('${c.$1}${t.year}${t.month}${t.day}${t.hour}'));
    final daily = sin((t.hour - 9) / 24 * 2 * pi) * 3;
    final dayShift = sin(t.day / 3) * 2.5;
    final temp = double.parse(
      (c.$6 + daily + dayShift + r.nextDouble() * 2 - 1).toStringAsFixed(1),
    );
    var cond = _conds[r.nextInt(_conds.length)];
    if (cond.$2 == 'Snow' && temp > 2) cond = _conds[5];
    if (cond.$2 == 'Rain' && temp < -1) cond = _conds[4];
    final night = t.hour < 7 || t.hour >= 17;
    return {
      'dt': t.millisecondsSinceEpoch ~/ 1000,
      'main': {
        'temp': temp,
        'feels_like': double.parse(
          (temp - 1.5 - r.nextDouble() * 2).toStringAsFixed(1),
        ),
        'temp_min': temp - 1.2,
        'temp_max': temp + 1.3,
        'pressure': 1003 + r.nextInt(22),
        'humidity': 62 + r.nextInt(33),
      },
      'weather': [
        {
          'id': cond.$1,
          'main': cond.$2,
          'description': cond.$3,
          'icon': '${cond.$4}${night ? 'n' : 'd'}',
        },
      ],
      'wind': {
        'speed': double.parse((1 + r.nextDouble() * 7).toStringAsFixed(1)),
        'deg': r.nextInt(360),
      },
      'pop': cond.$2 == 'Snow' || cond.$2 == 'Rain'
          ? 0.4 + r.nextDouble() * .5
          : r.nextDouble() * .2,
      'dt_txt': t.toIso8601String().replaceFirst('T', ' ').substring(0, 19),
    };
  }

  (int, Object) _handle(RequestOptions o) {
    final p = o.uri.path;
    final q = o.queryParameters['q'] as String? ?? '';
    if (p.endsWith('/geo/1.0/direct')) {
      final s = q.split(',').first.trim().toLowerCase();
      final limit = int.tryParse('${o.queryParameters['limit'] ?? 5}') ?? 5;
      final found = cities
          .where(
            (c) =>
                s.isNotEmpty &&
                (c.$1.toLowerCase().startsWith(s) ||
                    c.$2.toLowerCase().startsWith(s)),
          )
          .take(limit);
      return (
        200,
        [
          for (final c in found)
            {
              'name': c.$1,
              'local_names': {'uk': c.$2, 'en': c.$1},
              'lat': c.$4,
              'lon': c.$5,
              'country': c.$3,
            },
        ],
      );
    }
    final c = _find(q);
    if (c == null) return (404, {'cod': '404', 'message': 'city not found'});
    final now = DateTime.now();
    if (p.endsWith('/weather')) {
      final today = DateTime(now.year, now.month, now.day);
      return (
        200,
        {
          ..._point(c, now),
          'coord': {'lat': c.$4, 'lon': c.$5},
          'name': c.$1,
          'sys': {
            'country': c.$3,
            'sunrise':
                today
                    .add(const Duration(hours: 7, minutes: 52))
                    .millisecondsSinceEpoch ~/
                1000,
            'sunset':
                today
                    .add(const Duration(hours: 16, minutes: 4))
                    .millisecondsSinceEpoch ~/
                1000,
          },
          'cod': 200,
        },
      );
    }
    if (p.endsWith('/forecast')) {
      final start = DateTime(
        now.year,
        now.month,
        now.day,
        (now.hour ~/ 3 + 1) * 3,
      );
      return (
        200,
        {
          'cod': '200',
          'cnt': 40,
          'list': [
            for (var i = 0; i < 40; i++)
              _point(c, start.add(Duration(hours: 3 * i))),
          ],
          'city': {
            'name': c.$1,
            'country': c.$3,
            'coord': {'lat': c.$4, 'lon': c.$5},
          },
        },
      );
    }
    return (404, {'message': 'not found'});
  }

  @override
  Future<ResponseBody> fetch(
    RequestOptions o,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    await Future<void>.delayed(latency);
    final (status, data) = _handle(o);
    return ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json; charset=utf-8'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
