import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_clients.dart';

/// Налаштування: адреса json-server, ключ OpenWeatherMap, демо-погода.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  Future<void> _edit(
    BuildContext context,
    String title,
    String initial,
    Future<void> Function(String) save, {
    bool secret = false,
  }) async {
    final ctrl = TextEditingController(text: secret ? '' : initial);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: ctrl,
          obscureText: secret,
          decoration: InputDecoration(
            border: const OutlineInputBorder(),
            helperText: secret ? 'Порожнє поле - видалити ключ' : null,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Скасувати'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text),
            child: const Text('Зберегти'),
          ),
        ],
      ),
    );
    if (v != null) await save(v);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.watch<AppConfig>();
    final key = c.owmKey;
    return Scaffold(
      appBar: AppBar(title: const Text('Налаштування')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: const Text('json-server'),
              subtitle: Text(c.serverUrl),
              trailing: const Icon(Icons.edit),
              onTap: () => _edit(
                context,
                'Адреса json-server',
                c.serverUrl,
                c.setServerUrl,
              ),
            ),
          ),
          Card(
            child: ListTile(
              leading: const Icon(Icons.key),
              title: const Text('OpenWeatherMap API key'),
              subtitle: Text(
                key == null
                    ? 'Немає ключа'
                    : '${key.substring(0, 3)}••••${key.substring(key.length - 3)}',
              ),
              trailing: const Icon(Icons.edit),
              onTap: () => _edit(
                context,
                'OpenWeatherMap API key',
                '',
                c.setOwmKey,
                secret: true,
              ),
            ),
          ),
          Card(
            child: SwitchListTile(
              title: const Text('Демо-погода'),
              subtitle: const Text(
                'Відповіді у форматі OpenWeatherMap без справжнього ключа',
              ),
              value: c.demoWeather,
              onChanged: c.setDemoWeather,
            ),
          ),
          Card(
            child: SwitchListTile(
              title: const Text('Імітувати офлайн'),
              subtitle: const Text(
                'Усі запити падають - видно кеш з часом збереження',
              ),
              value: c.simulateOffline,
              onChanged: c.setOffline,
            ),
          ),
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text(
              'Ключ і адресу також можна передати при запуску: '
              'flutter run --dart-define-from-file=keys.local.json (файл у .gitignore).',
              style: TextStyle(fontSize: 12, color: Colors.grey),
            ),
          ),
        ],
      ),
    );
  }
}
