import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:svyaz/model.dart';

/// Те же условные люди, что в демо: вкладка, сколько номеров, сколько значков.
AppData sample() {
  const rows = [(0, 2, 6), (0, 2, 4), (0, 2, 10), (0, 1, 3), (0, 2, 2), (1, 2, 5), (1, 1, 4), (2, 2, 4), (2, 1, 3), (2, 2, 6), (3, 2, 2), (3, 1, 1), (3, 2, 4)];
  return AppData(
    contacts: [
      for (final (i, r) in rows.indexed)
        Contact(
          id: i + 1,
          name: 'Контакт ${i + 1}',
          role: r.$1 < 2 ? 'Должность' : '',
          tab: r.$1,
          phones: [for (var p = 1; p <= r.$2; p++) '+993 00 000${'${i + 1}'.padLeft(2, '0')}$p'],
          channels: [for (final k in channelKinds.take(r.$3)) Channel(k, phoneKinds.contains(k) ? 'n1' : '')],
        ),
    ],
    favorites: [2, 3, 8, 7, 1, 9, 6, 4, 5, 10],
  )..lastSuggest = DateTime.now().millisecondsSinceEpoch;
}

/// Экран Redmi Note 12 Pro+ без системных полос, как в утверждённом демо.
void phoneScreen(WidgetTester tester, {double width = 1080 / 2.75, double height = 727}) {
  tester.view.devicePixelRatio = 2.75;
  tester.view.physicalSize = Size(width * 2.75, height * 2.75);
  addTearDown(tester.view.reset);
}
