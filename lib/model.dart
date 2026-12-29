import 'dart:convert';

/// Значок справа от имени: вид связи и куда он ведёт.
/// value: 'n1' — первый номер, 'n2' — второй, иначе свой номер или адрес.
class Channel {
  Channel(this.kind, this.value);

  String kind;
  String value;

  Channel copy() => Channel(kind, value);

  Map<String, dynamic> toJson() => {'k': kind, 'v': value};

  static Channel fromJson(Map<String, dynamic> j) => Channel(j['k'] as String, j['v'] as String? ?? '');
}

/// Все виды связи в порядке, утверждённом в демо.
const channelKinds = ['sms', 'wa', 'tg', 'imo', 'mail', 'ig', 'fb', 'vid', 'map', 'web'];

const channelIcons = {
  'sms': 'message',
  'wa': 'brand-whatsapp',
  'tg': 'brand-telegram',
  'imo': 'message-circle',
  'mail': 'mail',
  'ig': 'brand-instagram',
  'fb': 'brand-facebook',
  'vid': 'video',
  'map': 'map-pin',
  'web': 'world',
};

/// Виды связи, которые работают по номеру телефона.
const phoneKinds = {'sms', 'wa', 'tg', 'imo', 'vid'};

class Contact {
  Contact({required this.id, this.name = '', this.role = '', this.tab = 0, List<String>? phones, List<Channel>? channels})
      : phones = phones ?? [],
        channels = channels ?? [];

  int id;
  String name;
  String role;

  /// 0 — уровень 2, 1 — уровень 3, 2 — родные, 3 — другое.
  int tab;
  List<String> phones;
  List<Channel> channels;

  Contact copy() => Contact(
        id: id,
        name: name,
        role: role,
        tab: tab,
        phones: [...phones],
        channels: [for (final c in channels) c.copy()],
      );

  /// Номер или адрес, на который ведёт значок.
  String target(Channel c) {
    if (c.value == 'n1') return phones.isEmpty ? '' : phones.first;
    if (c.value == 'n2') return phones.length > 1 ? phones[1] : (phones.isEmpty ? '' : phones.first);
    return c.value.trim();
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'role': role,
        'tab': tab,
        'phones': phones,
        'channels': [for (final c in channels) c.toJson()],
      };

  static Contact fromJson(Map<String, dynamic> j) => Contact(
        id: j['id'] as int,
        name: j['name'] as String? ?? '',
        role: j['role'] as String? ?? '',
        tab: ((j['tab'] as int?) ?? 3).clamp(0, 3),
        phones: [for (final p in (j['phones'] as List? ?? const [])) '$p'].take(2).toList(),
        channels: [
          for (final c in (j['channels'] as List? ?? const []))
            if (channelKinds.contains((c as Map)['k'])) Channel.fromJson(c.cast<String, dynamic>()),
        ],
      );
}

enum AppView { advanced, simple, page }

class AppData {
  AppData({List<Contact>? contacts, List<int>? favorites, List<String>? declined})
      : contacts = contacts ?? [],
        favorites = favorites ?? [],
        declined = declined ?? [];

  List<Contact> contacts;

  /// Кто в избранном.
  List<int> favorites;

  /// Порядок людей, один для всех видов экрана. Пустой — сначала избранное, потом остальные.
  List<int> order = [];

  /// Номера (последние 8 цифр), которые больше не предлагать.
  List<String> declined;
  AppView view = AppView.advanced;
  int rows = 8;

  /// Сколько держать трубку, чтобы перенести человека, миллисекунды.
  int hold = 1000;

  /// Сколько ждать второго тапа по трубке, миллисекунды.
  int gap = 300;

  /// Сколько раз потереть экран, чтобы открыть настройки.
  int rub = 5;
  String lang = 'ru';
  bool suggest = true;
  int lastSuggest = 0;

  Contact? byId(int id) {
    for (final c in contacts) {
      if (c.id == id) return c;
    }
    return null;
  }

  int nextId() => contacts.fold(0, (m, c) => c.id > m ? c.id : m) + 1;

  /// Все люди в общем порядке, новые в конце.
  List<Contact> get people => [
        for (final id in {...(order.isEmpty ? favorites : order), for (final c in contacts) c.id})
          ?byId(id),
      ];

  List<Contact> get favoriteContacts => people.where((c) => favorites.contains(c.id)).toList();

  /// Закрепляет порядок после любой правки: удалённые уходят, новые встают в конец.
  void sync() {
    order = [for (final c in people) c.id];
    favorites = [for (final c in favoriteContacts) c.id];
  }

  /// Ставит перечисленных людей в этом порядке на их же места, остальные не двигаются.
  void arrange(List<int> ids) {
    var n = 0;
    order = [for (final c in people) ids.contains(c.id) ? ids[n++] : c.id];
  }

  Map<String, dynamic> toJson() => {
        'format': 1,
        'contacts': [for (final c in contacts) c.toJson()],
        'favorites': [for (final c in favoriteContacts) c.id],
        'order': [for (final c in people) c.id],
        'declined': declined,
        'view': view.name,
        'rows': rows,
        'hold': hold,
        'gap': gap,
        'rub': rub,
        'lang': lang,
        'suggest': suggest,
        'lastSuggest': lastSuggest,
      };

  String encode() => const JsonEncoder.withIndent(' ').convert(toJson());

  /// Бросает FormatException, если это не файл приложения.
  static AppData decode(String text) {
    final Object? raw = jsonDecode(text);
    if (raw is! Map || raw['format'] != 1 || raw['contacts'] is! List) {
      throw const FormatException('not a backup');
    }
    final j = raw.cast<String, dynamic>();
    try {
      final contacts = [for (final c in j['contacts'] as List) Contact.fromJson((c as Map).cast<String, dynamic>())];
      final ids = {for (final c in contacts) c.id};
      if (ids.length != contacts.length) throw const FormatException('duplicate id');
      return AppData(
        contacts: contacts,
        favorites: {
          for (final i in (j['favorites'] as List? ?? const []))
            if (ids.contains(i)) i as int,
        }.toList(),
        declined: [for (final d in (j['declined'] as List? ?? const [])) '$d'],
      )
        ..view = AppView.values.asNameMap()[j['view']] ?? AppView.advanced
        ..order = [...(j['order'] as List? ?? const []).whereType<int>()]
        ..rows = ((j['rows'] as int?) ?? 8).clamp(3, 9)
        ..hold = ((j['hold'] as int?) ?? 1000).clamp(300, 2000)
        ..gap = ((j['gap'] as int?) ?? 300).clamp(200, 600)
        ..rub = ((j['rub'] as int?) ?? 5).clamp(2, 12)
        ..lang = j['lang'] as String? ?? 'ru'
        ..suggest = j['suggest'] as bool? ?? true
        ..lastSuggest = j['lastSuggest'] as int? ?? 0
        ..sync();
    } on TypeError {
      throw const FormatException('broken backup');
    }
  }
}

/// Последние 8 цифр: так совпадают +993…, 8… и короткая запись номера.
String phoneKey(String phone) {
  final d = phone.replaceAll(RegExp(r'\D'), '');
  return d.length > 8 ? d.substring(d.length - 8) : d;
}

/// Номер в международном виде без плюса, для WhatsApp и Telegram.
String internationalPhone(String phone) {
  final d = phone.replaceAll(RegExp(r'\D'), '');
  if (phone.trim().startsWith('+')) return d;
  if (d.startsWith('00')) return d.substring(2);
  if (d.length == 8) return '993$d';
  if (d.length == 9 && d.startsWith('8')) return '993${d.substring(1)}';
  return d;
}

/// Кому часто звонят.
class Frequent {
  Frequent({required this.name, required this.phone, required this.calls, this.contactId});

  final String name;
  final String phone;
  final int calls;

  /// null, если человека ещё нет в приложении.
  final int? contactId;

  String get key => phoneKey(phone);
}

/// Отбирает, кого предложить: не из избранного и не отклонённых раньше.
List<Frequent> pickFrequent(AppData data, List<Map<Object?, Object?>> calls, {int min = 3, int limit = 6}) {
  final count = <String, int>{};
  final phones = <String, String>{};
  final names = <String, String>{};
  for (final c in calls) {
    final number = '${c['number'] ?? ''}';
    final key = phoneKey(number);
    if (key.length < 5) continue;
    count[key] = (count[key] ?? 0) + 1;
    phones.putIfAbsent(key, () => number);
    final name = '${c['name'] ?? ''}'.trim();
    if (name.isNotEmpty) names.putIfAbsent(key, () => name);
  }
  final owner = <String, Contact>{};
  for (final c in data.contacts) {
    for (final p in c.phones) {
      owner.putIfAbsent(phoneKey(p), () => c);
    }
  }
  final known = <int, Frequent>{};
  final result = <Frequent>[];
  count.forEach((key, n) {
    if (data.declined.contains(key)) return;
    final c = owner[key];
    if (c != null) {
      if (data.favorites.contains(c.id)) return;
      final old = known[c.id];
      known[c.id] = Frequent(name: c.name, phone: phones[key]!, calls: n + (old?.calls ?? 0), contactId: c.id);
    } else if (names[key] case final name?) {
      result.add(Frequent(name: name, phone: phones[key]!, calls: n));
    }
  });
  result.addAll(known.values);
  result.removeWhere((f) => f.calls < min);
  result.sort((a, b) => b.calls.compareTo(a.calls));
  return result.take(limit).toList();
}
