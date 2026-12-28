import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:svyaz/main.dart';
import 'package:svyaz/model.dart';
import 'package:svyaz/platform.dart';
import 'package:svyaz/widgets.dart';

import 'sample.dart';

/// Снимки экранов, чтобы сверить их с демо: flutter test --update-goldens test/screens_test.dart
void main() {
  setUpAll(() async {
    final root = Platform.environment['FLUTTER_ROOT'];
    final dir = Directory('$root/bin/cache/artifacts/material_fonts');
    final loader = FontLoader('Roboto');
    for (final f in dir.listSync().whereType<File>().where((f) => RegExp(r'[Rr]oboto-(Regular|Medium)\.ttf$').hasMatch(f.path))) {
      loader.addFont(f.readAsBytes().then((b) => ByteData.sublistView(b)));
    }
    await loader.load();
  });

  Future<void> shot(WidgetTester tester, String name, AppData data, [Future<void> Function()? steps]) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(Phone.channel, (c) async => c.method == 'calls'
        ? [
            for (final (n, k) in [('14', 11), ('15', 6)])
              for (var i = 0; i < k; i++) {'number': '+993000000${n}1', 'name': 'Контакт $n'},
          ]
        : null);
    phoneScreen(tester);
    await tester.pumpWidget(SvyazApp(data: data));
    await tester.pumpAndSettle();
    await steps?.call();
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
  }

  Finder cell(String label) => find.byWidgetPredicate((w) => w is Cell && w.label == label);
  Future<void> hold(WidgetTester tester, Finder f) async {
    final g = await tester.startGesture(tester.getCenter(f));
    await tester.pump(const Duration(milliseconds: 2100));
    await g.up();
    await tester.pumpAndSettle();
  }

  testWidgets('продвинутый', (t) => shot(t, 'advanced', sample(), () => t.tap(find.text('Избранное'))));
  testWidgets('упрощённый', (t) => shot(t, 'simple', sample()..view = AppView.simple, () => t.tap(find.text('Избранное'))));
  testWidgets('одна страница', (t) {
    final d = sample()..view = AppView.page;
    for (var i = 14; i <= 24; i++) {
      d.contacts.add(Contact(id: i, name: 'Контакт $i', tab: 3, phones: i.isEven ? ['1', '2'] : ['1']));
    }
    return shot(t, 'page', d);
  });
  testWidgets('плюс', (t) => shot(t, 'page_plus', sample()..view = AppView.page));
  testWidgets('виды в настройках', (t) => shot(t, 'views', sample()..view = AppView.page, () async {
        await hold(t, cell('Держи 2 секунды: настройки'));
        await t.tap(find.text('Вид экрана'));
      }));
  testWidgets('редактура с панели', (t) => shot(t, 'edit_page', sample()..view = AppView.page, () => hold(t, cell('Звонок: Контакт 2'))));
  testWidgets('редактура', (t) => shot(t, 'edit', sample(), () => hold(t, cell('Звонок: Контакт 2'))));
  testWidgets('редактура ниже', (t) => shot(t, 'edit_bottom', sample(), () async {
        await hold(t, cell('Звонок: Контакт 2'));
        await t.ensureVisible(cell('Удалить контакт'));
      }));
  testWidgets('новый', (t) => shot(t, 'new', sample(), () => t.tap(find.bySemanticsLabel('Новый контакт'))));
  testWidgets('порядок', (t) => shot(t, 'order', sample(), () async {
        await t.tap(find.text('Избранное'));
        await t.pumpAndSettle();
        await t.tap(find.text('Изменить порядок'));
      }));
  testWidgets('настройки', (t) => shot(t, 'settings', sample(), () => t.tap(find.bySemanticsLabel('Настройки'))));
  testWidgets('частые', (t) => shot(t, 'frequent', sample()..lastSuggest = 0));
  testWidgets('пусто', (t) => shot(t, 'empty', AppData()..lastSuggest = DateTime.now().millisecondsSinceEpoch));
}
