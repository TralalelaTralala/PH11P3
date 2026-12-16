import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api/api_clients.dart';
import 'data/repositories.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'state/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('uk');
  final prefs = await SharedPreferences.getInstance();

  final config = AppConfig(prefs);
  final session = SessionStore(prefs);
  final cache = OfflineCache(prefs);

  late final AuthProvider auth;
  final serverDio = createServerDio(
    config,
    session,
    onUnauthorized: () {
      if (auth.loggedIn) {
        auth.logout(reason: 'Сесія завершилась, увійдіть знову');
      }
    },
  );
  auth = AuthProvider(AuthRepository(serverDio), session);
  final weatherRepo = WeatherRepository(createWeatherDio(config), cache);
  final favorites = FavoritesProvider(
    FavoritesRepository(serverDio, cache),
    weatherRepo,
  );

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: config),
        ChangeNotifierProvider.value(value: auth),
        ChangeNotifierProvider.value(value: favorites),
        Provider.value(value: weatherRepo),
      ],
      child: const WeatherApp(),
    ),
  );
}

class WeatherApp extends StatelessWidget {
  const WeatherApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Погода',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0277BD)),
      useMaterial3: true,
    ),
    home: Consumer<AuthProvider>(
      builder: (_, auth, _) =>
          auth.loggedIn ? const HomeScreen() : const LoginScreen(),
    ),
  );
}
