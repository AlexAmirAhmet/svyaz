import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:svyaz/icon_paths.dart';
import 'package:svyaz/icons.dart';
import 'package:svyaz/l10n.dart';
import 'package:svyaz/main.dart';
import 'package:svyaz/metrics.dart';
import 'package:svyaz/model.dart';
import 'package:svyaz/platform.dart';
import 'package:svyaz/rub.dart';
import 'package:svyaz/widgets.dart';

import 'sample.dart';

final calls = <MethodCall>[];
Map<String, Object? Function(Object?)> answers = {};

Iterable<Object?> sent(String method) => calls.where((c) => c.method == method).map((c) => c.arguments);

AppData saved() => AppData.decode(sent('save').last! as String);

Future<void> start(WidgetTester tester, AppData data, {bool broken = false}) async {
  phoneScreen(tester);
  await tester.pumpWidget(SvyazApp(data: data, broken: broken));
  await tester.pumpAndSettle();
}

Finder cell(String label) => find.byWidgetPredicate((w) => w is Cell && w.label == label);

Future<void> hold(WidgetTester tester, Finder f, Duration time) async {
  final g = await tester.startGesture(tester.getCenter(f));
  await tester.pump(time);
  await g.up(timeStamp: time);
  await tester.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    calls.clear();
    answers = {'call': (_) => true, 'open': (_) => 'ok', 'calls': (_) => <Object?>[]};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(Phone.channel, (c) async {
      calls.add(c);
      return answers[c.method]?.call(c.arguments);
    });
  });

  test('все значки рисуются в поле 24×24', () {
    iconPaths.forEach((name, paths) {
      for (final p in paths) {
        for (final line in parseSvgPath(p).computeMetrics()) {
          for (var at = 0.0; at <= line.length; at += 0.5) {
            final o = line.getTangentForOffset(at)!.position;
            expect(o.dx >= 1 && o.dy >= 1 && o.dx <= 23 && o.dy <= 23, isTrue, reason: '$name $o');
          }
        }
      }
    });
    expect(channelIcons.values.every(iconPaths.containsKey), isTrue);
  });

  test('у каждого текста четыре перевода', () {
    allTexts.forEach((key, list) {
      expect(list.length, 4, reason: key);
      expect(list.every((x) => x.trim().isNotEmpty), isTrue, reason: key);
    });
  });

  test('сетка совпадает с числами демо', () {
    final m = Metrics.of(height: 727, rows: 8, pixelRatio: 2.75);
    expect(m.cell, closeTo(35.2, 0.06));
    expect(m.font, closeTo(13.6467, 0.01));
    expect(m.icon, closeTo(19.9827, 0.01));
    expect(m.radius, closeTo(10.7224, 0.01));
    expect(m.border, closeTo(1.818, 0.001));
  });

  test('номера приводятся к международному виду', () {
    expect(internationalPhone('+993 10 000001'), '99310000001');
    expect(internationalPhone('8 10 000001'), '99310000001');
    expect(internationalPhone('10000001'), '99310000001');
    expect(internationalPhone('00993 10 000001'), '99310000001');
    expect(phoneKey('+993 10 000001'), phoneKey('8 10 000001'));
  });

  test('копия читается обратно без потерь, чужой файл отклоняется', () {
    final d = sample()
      ..view = AppView.page
      ..rows = 6
      ..declined.add('12345678');
    expect(AppData.decode(d.encode()).encode(), d.encode());
    for (final bad in ['', '{}', '[]', '{"format":1,"contacts":[{"id":"x"}]}', '{"format":1,"contacts":[{"id":1},{"id":1}]}']) {
      expect(() => AppData.decode(bad), throwsFormatException, reason: bad);
    }
  });

  test('частые: без избранных, отклонённых, редких и безымянных', () {
    final d = AppData(
      contacts: [Contact(id: 1, name: 'А', phones: ['+993 00 000001']), Contact(id: 2, name: 'Б', phones: ['+993 00 000002', '+993 00 000003'])],
      favorites: [1],
      declined: ['00000004'],
    );
    List<Map<Object?, Object?>> n(String number, int times, [String? name]) => List.filled(times, {'number': number, 'name': name});
    final list = pickFrequent(d, [
      ...n('+99300000001', 9), ...n('800000002', 2), ...n('00000003', 2), ...n('+99300000004', 9, 'Г'),
      ...n('+99300000005', 5, 'Д'), ...n('+99300000006', 2, 'Е'), ...n('+99300000007', 9), ...n('', 9, 'Скрытый'),
    ]);
    expect([for (final f in list) '${f.name}${f.calls}${f.contactId}'], ['Д5null', 'Б42']);
  });

  testWidgets('тап звонит, два тапа — SMS, короткое удержание ничего не делает, 2 секунды — редактура', (tester) async {
    await start(tester, sample());
    final name = cell('Звонок: Контакт 1');
    await tester.tap(name);
    await tester.pump(const Duration(milliseconds: 400));
    expect(sent('call'), ['+993 00 000011']);

    calls.clear();
    await tester.tap(name);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(name);
    await tester.pumpAndSettle();
    expect(sent('call'), isEmpty);
    expect((sent('open').single! as Map)['kind'], 'sms');

    calls.clear();
    await hold(tester, name, const Duration(milliseconds: 1200));
    expect(calls, isEmpty);
    expect(find.text('Редактура'), findsNothing);

    await hold(tester, name, const Duration(milliseconds: 2100));
    expect(sent('call'), isEmpty);
    expect(find.text('Редактура'), findsOneWidget);
  });

  testWidgets('вторая трубка звонит на второй номер, значок открывает мессенджер', (tester) async {
    await start(tester, sample());
    await tester.tap(cell('Звонок: Контакт 1, Номер 2'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(sent('call'), ['+993 00 000012']);
    await tester.tap(cell('WhatsApp: Контакт 1'));
    await tester.pumpAndSettle();
    expect(sent('open').last, {'kind': 'wa', 'target': '+993 00 000011', 'digits': '99300000011'});
  });

  testWidgets('вкладки листаются свайпом и дугой по кругу, прокрутка их не переключает', (tester) async {
    await start(tester, sample());
    String tab() => tester.widgetList<Semantics>(find.byType(Semantics)).where((s) => s.properties.selected == true).length.toString();
    expect(tab(), '1');
    Future<void> swipe(Offset d) async {
      await tester.dragFrom(const Offset(190, 500), d);
      await tester.pumpAndSettle();
    }

    await swipe(const Offset(150, -200));
    expect(find.text('Контакт 6'), findsOneWidget); // уровень 3
    await swipe(const Offset(-150, 180));
    expect(find.text('Контакт 1'), findsOneWidget);
    await swipe(const Offset(-150, 0));
    expect(find.text('Изменить порядок'), findsOneWidget); // по кругу на избранное
    await swipe(const Offset(10, -300));
    await swipe(const Offset(10, 300));
    expect(find.text('Изменить порядок'), findsOneWidget);
    await swipe(const Offset(150, 0));
    expect(find.text('Контакт 1'), findsOneWidget);
    expect(sent('call'), isEmpty);
  });

  testWidgets('новый контакт: проверка полей, книга, сохранение', (tester) async {
    answers['pickPhone'] = (_) => {'name': 'Контакт 16', 'phone': '+993 00 000161'};
    await start(tester, AppData()..lastSuggest = DateTime.now().millisecondsSinceEpoch);
    await tester.tap(find.text('Добавить человека'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('Впиши имя'), findsOneWidget);
    expect(find.text('Нужен хотя бы один номер'), findsOneWidget);
    await tester.tap(find.text('Взять из телефонной книги'));
    await tester.pumpAndSettle();
    await tester.tap(cell('Показывать в избранном'));
    await tester.pump();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    final d = saved();
    expect(d.contacts.single.name, 'Контакт 16');
    expect(d.contacts.single.phones, ['+993 00 000161']);
    expect(d.favorites, [d.contacts.single.id]);
    expect(find.text('Контакт 16'), findsOneWidget);
  });

  testWidgets('редактура: значки, порядок, второй номер, выход с вопросом, удаление', (tester) async {
    await start(tester, sample());
    Future<void> openFirst() => hold(tester, cell('Звонок: Контакт 1'), const Duration(milliseconds: 2100));
    Future<void> press(Finder f) async {
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    await openFirst();
    await tester.enterText(find.byKey(const Key('name')), 'Контакт 1а');
    await press(cell('Убрать: Номер 2'));
    await press(cell('SMS'));
    await press(cell('Сайт'));
    await tester.ensureVisible(find.byKey(const Key('value-web')));
    await tester.enterText(find.byKey(const Key('value-web')), 'example.com');
    await press(cell('Выше: Сайт'));
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    var c = saved().byId(1)!;
    expect(c.name, 'Контакт 1а');
    expect(c.phones.length, 1);
    expect([for (final x in c.channels) x.kind], ['wa', 'tg', 'imo', 'mail', 'web', 'ig']);
    expect(c.channels[4].value, 'example.com');

    await hold(tester, cell('Звонок: Контакт 1а'), const Duration(milliseconds: 2100));
    await tester.enterText(find.byKey(const Key('name')), 'Другое имя');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Есть несохранённые изменения'), findsOneWidget);
    await tester.tap(find.text('Не сохранять'));
    await tester.pumpAndSettle();
    expect(find.text('Контакт 1а'), findsOneWidget);

    await hold(tester, cell('Звонок: Контакт 1а'), const Duration(milliseconds: 2100));
    await press(cell('Удалить контакт'));
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(saved().byId(1), isNull);
    expect(saved().favorites.contains(1), isFalse);
  });

  testWidgets('панель: звонок сразу, удержание имени — редактура, раннее отпускание — ничего', (tester) async {
    await start(tester, sample()..view = AppView.page);
    final name = cell('Звонок: Контакт 2');
    await tester.tap(name);
    await tester.pump();
    expect(sent('call').length, 1);
    await hold(tester, name, const Duration(milliseconds: 1200));
    expect(sent('call').length, 1);
    expect(find.text('Редактура'), findsNothing);
    await hold(tester, name, const Duration(milliseconds: 2100));
    expect(find.text('Редактура'), findsOneWidget);
    expect(cell('WhatsApp'), findsNothing);
    final more = cell('Мессенджеры и другие значки');
    await tester.ensureVisible(more);
    await tester.pumpAndSettle();
    await tester.tap(more);
    await tester.pumpAndSettle();
    await tester.ensureVisible(cell('Сайт'));
    await tester.pumpAndSettle();
    await tester.tap(cell('Сайт'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('name')), 'Коротко');
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(saved().byId(2)!.name, 'Коротко');
    expect(saved().byId(2)!.channels.last.kind, 'web');
    expect(cell('Звонок: Коротко'), findsOneWidget);
  });

  testWidgets('панель: плюс только на удержание, сдвигается и исчезает на последнем месте', (tester) async {
    answers['pickPhone'] = (_) => {'name': 'Новый', 'phone': '+993 00 000161'};
    final plus = cell('Новый контакт');
    await start(tester, sample()
      ..view = AppView.page
      ..rows = 5);
    expect(sent('call'), isEmpty);
    await tester.tap(plus);
    await tester.pumpAndSettle();
    expect(find.text('Взять из телефонной книги'), findsNothing);
    for (var n = 14; n <= 15; n++) {
      final place = tester.getRect(plus);
      await hold(tester, plus, const Duration(milliseconds: 2100));
      await tester.tap(find.text('Взять из телефонной книги'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      expect(saved().contacts.length, n);
      expect(tester.getTopLeft(cell('Звонок: Новый').last), place.topLeft);
    }
    expect(plus, findsNothing);
    await hold(tester, cell('Звонок: Новый').last, const Duration(milliseconds: 2100));
    await tester.ensureVisible(cell('Удалить контакт'));
    await tester.pumpAndSettle();
    await tester.tap(cell('Удалить контакт'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(plus, findsOneWidget);
  });

  testWidgets('панель без людей начинается с плюса, виды спрятаны в настройках', (tester) async {
    await start(tester, AppData()
      ..view = AppView.page
      ..lastSuggest = DateTime.now().millisecondsSinceEpoch);
    expect(tester.getTopLeft(cell('Новый контакт')), const Offset(Metrics.padding, Metrics.padding));
    await hold(tester, cell('Держи 2 секунды: настройки'), const Duration(milliseconds: 2100));
    expect(find.text('Рядов вниз'), findsOneWidget);
    expect(find.text('Плитки'), findsNothing);
    await tester.tap(find.text('Вид экрана'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Плитки'));
    await tester.pumpAndSettle();
    expect(saved().view, AppView.simple);
    expect(find.text('Рядов вниз'), findsNothing);
    expect(find.text('Карточки'), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Поиск по всем'), findsOneWidget);
  });

  testWidgets('панель: трубка звонит после паузы, два тапа — SMS, пауза настраивается', (tester) async {
    await start(tester, sample()
      ..view = AppView.page
      ..gap = 500);
    final phone = cell('Звонок: Контакт 2, Номер 2');
    await tester.tap(phone);
    await tester.pump(const Duration(milliseconds: 450));
    expect(sent('call'), isEmpty);
    await tester.pump(const Duration(milliseconds: 60));
    expect(sent('call'), ['+993 00 000022']);
    calls.clear();
    await tester.tap(phone);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(phone);
    await tester.pump(const Duration(seconds: 1));
    expect(sent('call'), isEmpty);
    expect((sent('open').single! as Map)['target'], '+993 00 000022');
  });

  testWidgets('панель: подержал трубку и перенёс, порядок один для всех видов', (tester) async {
    await start(tester, sample()..view = AppView.page);
    final before = [for (final c in sample().people) c.id];
    final target = tester.getCenter(cell('Звонок: Контакт ${before[8]}'));
    final from = cell('Звонок: Контакт ${before[1]}, Номер 1');

    // отпустил раньше времени — ничего
    await hold(tester, from, const Duration(milliseconds: 800));
    await tester.pump(const Duration(seconds: 1));
    expect(calls, isEmpty);

    final g = await tester.startGesture(tester.getCenter(from));
    await tester.pump(const Duration(milliseconds: 1050));
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(Offset.lerp(tester.getCenter(from), target, i / 10)!);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    final want = [...before]
      ..removeAt(1)
      ..insert(8, before[1]);
    expect([for (final c in saved().people) c.id], want);
    expect(tester.getCenter(cell('Звонок: Контакт ${before[1]}')), target);
    expect(saved().favorites, [for (final id in want) if (sample().favorites.contains(id)) id]);
    await tester.pump(const Duration(seconds: 1));
    expect(sent('call'), isEmpty);
    expect(find.text('Настройки'), findsNothing);

    // перенос прервали — порядок прежний
    calls.clear();
    final g2 = await tester.startGesture(tester.getCenter(from));
    await tester.pump(const Duration(milliseconds: 1050));
    await g2.moveTo(const Offset(40, 40));
    await tester.pump();
    await g2.cancel();
    await tester.pumpAndSettle();
    expect(sent('save'), isEmpty);
  });

  test('потирание: запись владельца — пять раз', () {
    const record = '122,329,0 129,316,16 136,305,24 145,294,32 156,284,40 167,273,48 179,263,56 191,253,65 201,245,77 211,237,85 218,231,93 222,228,101 225,226,109 221,232,141 210,245,149 195,261,158 177,280,166 159,302,174 142,326,182 128,349,190 118,367,198 113,379,206 108,389,214 107,394,222 115,391,247 127,379,255 140,365,263 157,348,271 174,326,279 194,306,291 213,290,299 231,276,307 247,264,315 261,255,323 271,248,331 277,244,340 267,249,380 252,259,388 233,273,396 211,292,404 189,314,412 170,339,421 154,362,429 142,382,437 134,399,445 128,411,453 127,417,461 134,410,489 145,395,497 160,374,505 179,351,514 204,325,522 233,300,530 264,278,538 295,259,546 324,244,554 348,232,562 364,224,570 378,220,578 386,218,586';
    final points = [for (final p in record.split(' ')) [for (final n in p.split(',')) int.parse(n)]];
    int count(int until) {
      final rub = RubCounter(Offset(points[0][0].toDouble(), points[0][1].toDouble()), Duration.zero);
      for (final p in points.where((p) => p[2] <= until)) {
        rub.move(Offset(p[0].toDouble(), p[1].toDouble()), Duration(milliseconds: p[2]));
      }
      return rub.count;
    }

    expect(count(9999), 5);
    expect(count(461), 4);
    expect(count(101), 1);
  });

  testWidgets('потирание открывает настройки во всех видах и ничего не нажимает', (tester) async {
    for (final view in AppView.values) {
      for (final (times, opens) in [(4, false), (5, true)]) {
        calls.clear();
        phoneScreen(tester);
        await tester.pumpWidget(SvyazApp(key: UniqueKey(), data: sample()..view = view));
        await tester.pumpAndSettle();
        final g = await tester.startGesture(tester.getCenter(cell('Звонок: Контакт 2, Номер 1')));
        for (var n = 0; n < times; n++) {
          for (var i = 0; i < 10; i++) {
            await g.moveBy(Offset(n.isEven ? 6 : -6, n.isEven ? -2 : 2));
            await tester.pump(const Duration(milliseconds: 16));
          }
        }
        await g.up();
        await tester.pumpAndSettle();
        await tester.pump(const Duration(seconds: 1));
        expect(find.text('Жесты'), opens ? findsOneWidget : findsNothing, reason: '$view $times');
        expect(sent('call'), isEmpty);
        expect(sent('open'), isEmpty);
      }
    }
  });

  test('старая копия без порядка: сначала избранное, потом остальные', () {
    final j = jsonDecode(sample().encode()) as Map<String, dynamic>
      ..remove('order')
      ..remove('hold')
      ..remove('gap')
      ..remove('rub');
    final d = AppData.decode(jsonEncode(j));
    expect(d.order, [2, 3, 8, 7, 1, 9, 6, 4, 5, 10, 11, 12, 13]);
    expect([d.hold, d.gap, d.rub], [1000, 300, 5]);
  });

  testWidgets('второй номер берётся из телефонной книги, имя не меняется', (tester) async {
    answers['pickPhone'] = (_) => {'name': 'Другое имя', 'phone': '+993 00 000999'};
    await start(tester, sample()..view = AppView.page);
    await hold(tester, cell('Звонок: Контакт 4'), const Duration(milliseconds: 2100));
    expect(cell('Взять из телефонной книги: Номер 2'), findsNothing);
    await tester.tap(cell('Второй номер'));
    await tester.pumpAndSettle();
    await tester.tap(cell('Взять из телефонной книги: Номер 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(saved().byId(4)!.name, 'Контакт 4');
    expect(saved().byId(4)!.phones, ['+993 00 000041', '+993 00 000999']);
  });

  testWidgets('порядок избранного и поиск', (tester) async {
    await start(tester, sample());
    await tester.tap(find.text('Избранное'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Изменить порядок'));
    await tester.pumpAndSettle();
    final before = sample().favorites;
    await tester.tap(find.bySemanticsLabel('Ниже: Контакт ${before.first}'));
    await tester.pumpAndSettle();
    expect(saved().favorites.take(2), [before[1], before[0]]);
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('search')), 'контакт 13');
    await tester.pumpAndSettle();
    expect(find.text('Контакт 13'), findsOneWidget);
    expect(find.text('Контакт 2'), findsNothing);
  });

  testWidgets('раз в неделю предлагает частых, отказ запоминается', (tester) async {
    List<Object?> n(String number, int times, String name) => List.filled(times, {'number': number, 'name': name});
    answers['calls'] = (_) => [...n('+99300000141', 8, 'Контакт 14'), ...n('+99300000151', 5, 'Контакт 15')];
    await start(tester, sample()..lastSuggest = 0);
    expect(find.text('Ты часто им звонишь'), findsOneWidget);
    await tester.tap(find.text('Не надо').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    final d = saved();
    expect(d.contacts.last.name, 'Контакт 14');
    expect(d.favorites.last, d.contacts.last.id);
    expect(d.declined, ['00000151']);
    expect(d.lastSuggest, greaterThan(0));
  });

  testWidgets('нет доступа к журналу — больше не спрашивает само', (tester) async {
    answers['calls'] = (_) => null;
    await start(tester, sample()..lastSuggest = 0);
    expect(saved().suggest, isFalse);
  });

  testWidgets('копия: сохранить, восстановить с вопросом, плохой файл не портит данные', (tester) async {
    String? file;
    answers['saveFile'] = (a) {
      file = (a! as Map)['text'] as String;
      return true;
    };
    answers['openFile'] = (_) => file;
    await start(tester, sample());
    await tester.tap(find.bySemanticsLabel('Настройки'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить в файл'));
    await tester.pumpAndSettle();
    expect(AppData.decode(file!).contacts.length, 13);

    file = 'мусор';
    calls.clear();
    await tester.tap(find.text('Восстановить из файла'));
    await tester.pumpAndSettle();
    expect(sent('save'), isEmpty);
    expect(find.text('Это не файл резервной копии'), findsOneWidget);

    file = AppData(contacts: [Contact(id: 5, name: 'Один', phones: ['1'])]).encode();
    await tester.tap(find.text('Восстановить из файла'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Заменить'));
    await tester.pumpAndSettle();
    expect(saved().contacts.single.name, 'Один');
  });

  testWidgets('испорченный файл данных не перезаписывается', (tester) async {
    await start(tester, AppData(), broken: true);
    expect(find.textContaining('Не удалось прочитать'), findsOneWidget);
    expect(sent('save'), isEmpty);
  });

  testWidgets('все языки и виды помещаются на узком экране', (tester) async {
    for (final lang in languages.keys) {
      for (final view in AppView.values) {
        phoneScreen(tester, width: 320, height: 600);
        await tester.pumpWidget(SvyazApp(key: UniqueKey(), data: sample()
          ..lang = lang
          ..view = view));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '$lang $view');
      }
    }
  });
}
