import 'package:flutter/services.dart';

import 'model.dart';

enum OpenResult { ok, appOnly, none }

/// Связь с телефоном. Вся работа на стороне Android, см. MainActivity.kt.
class Phone {
  static const channel = MethodChannel('svyaz');

  static Future<String?> load() => channel.invokeMethod<String>('load');

  static Future<void> save(String text) => channel.invokeMethod<void>('save', text);

  static Future<bool> call(String phone) async => await _try<bool>('call', phone) ?? false;

  static Future<OpenResult> open(String kind, String target) async {
    final answer = await _try<String>('open', {'kind': kind, 'target': target, 'digits': internationalPhone(target)});
    return switch (answer) { 'ok' => OpenResult.ok, 'app' => OpenResult.appOnly, _ => OpenResult.none };
  }

  /// Имя и номер из телефонной книги или null, если человек передумал.
  static Future<({String name, String phone})?> pickPhone() async {
    final m = await _try<Map<Object?, Object?>>('pickPhone');
    return m == null ? null : (name: '${m['name'] ?? ''}', phone: '${m['phone'] ?? ''}');
  }

  /// Исходящие звонки за [days] дней, null — нет доступа к журналу.
  static Future<List<Map<Object?, Object?>>?> calls(int days) async {
    final list = await _try<List<Object?>>('calls', days);
    return list?.cast<Map<Object?, Object?>>();
  }

  static Future<bool> saveFile(String name, String text) async =>
      await channel.invokeMethod<bool>('saveFile', {'name': name, 'text': text}) ?? false;

  static Future<String?> openFile() => channel.invokeMethod<String>('openFile');

  static Future<T?> _try<T>(String method, [Object? args]) async {
    try {
      return await channel.invokeMethod<T>(method, args);
    } on PlatformException {
      return null;
    }
  }
}
