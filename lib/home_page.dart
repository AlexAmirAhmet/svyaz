import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'edit_page.dart';
import 'frequent_sheet.dart';
import 'icons.dart';
import 'l10n.dart';
import 'metrics.dart';
import 'model.dart';
import 'platform.dart';
import 'settings_page.dart';
import 'widgets.dart';

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.data, required this.broken});

  final AppData data;

  /// Файл с контактами не прочитался. Пока человек не восстановит копию, ничего не записываем.
  final bool broken;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with WidgetsBindingObserver {
  late AppData _data = widget.data;
  late bool _broken = widget.broken;
  final _search = TextEditingController();
  final _scroll = ScrollController();
  int _tab = 0;
  int _dir = 0;
  bool _ordering = false;
  bool _suggesting = false;
  Offset? _swipeStart;
  int _pointers = 0;

  static const week = Duration(days: 7);

  String t(String key) => tr(_data.lang, key);
  String get _query => _search.text.trim().toLowerCase();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _weekly());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _weekly();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _store() async {
    if (_broken) return;
    try {
      await Phone.save(_data.encode());
    } catch (_) {
      if (mounted) showNote(context, t('failed'));
    }
  }

  void _change(VoidCallback f) {
    setState(f);
    unawaited(_store());
  }

  // ---- Звонки и другие приложения ----

  Future<void> _call(Contact c, int i) async {
    if (c.phones.length <= i) return;
    if (!await Phone.call(c.phones[i]) && mounted) showNote(context, t('noApp'));
  }

  Future<void> _open(String kind, String target) async {
    if (target.isEmpty) {
      showNote(context, t('noTarget'));
      return;
    }
    final r = await Phone.open(kind, target);
    if (!mounted || r == OpenResult.ok) return;
    showNote(context, t(r == OpenResult.appOnly ? 'copied' : 'noApp'));
  }

  late final _actions = PersonActions(
    onCall: _call,
    onSms: (c, i) {
      if (c.phones.length > i) _open('sms', c.phones[i]);
    },
    onEdit: _edit,
    onChannel: (c, x) => _open(x.kind, c.target(x)),
  );

  // На «Одной странице» тап звонит сразу, без ожидания второго.
  late final _pageActions = PersonActions(onCall: _call, onSms: null, onEdit: null, onChannel: null);

  // ---- Редактура ----

  Metrics _metrics(BuildContext context) {
    final safe = MediaQuery.viewPaddingOf(context);
    return Metrics.of(
      height: MediaQuery.sizeOf(context).height - safe.top - safe.bottom,
      rows: _data.rows,
      pixelRatio: MediaQuery.devicePixelRatioOf(context),
    );
  }

  Future<void> _edit(Contact? c) async {
    FocusManager.instance.primaryFocus?.unfocus();
    final isNew = c == null;
    final contact = c ?? Contact(id: _data.nextId(), tab: _tab < 4 ? _tab : 3, channels: [Channel('sms', 'n1')]);
    final result = await Navigator.push<EditResult>(
      context,
      MaterialPageRoute(
        builder: (_) => EditPage(
          contact: contact,
          isNew: isNew,
          favorite: isNew ? _tab == 4 : _data.favorites.contains(contact.id),
          m: _metrics(context),
          lang: _data.lang,
          advanced: _data.view == AppView.advanced,
        ),
      ),
    );
    if (result == null || !mounted) return;
    final saved = result.contact;
    _change(() {
      if (result.deleted) {
        _data.contacts.removeWhere((x) => x.id == saved.id);
        _data.favorites.remove(saved.id);
        return;
      }
      final at = _data.contacts.indexWhere((x) => x.id == saved.id);
      at < 0 ? _data.contacts.add(saved) : _data.contacts[at] = saved;
      if (!result.favorite) {
        _data.favorites.remove(saved.id);
      } else if (!_data.favorites.contains(saved.id)) {
        _data.favorites.add(saved.id);
      }
      _search.clear();
      if (_tab != 4 || !result.favorite) _tab = saved.tab;
    });
  }

  // ---- Частые контакты ----

  Future<void> _weekly() async {
    if (_suggesting || _broken || !_data.suggest || !mounted) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    final last = DateTime.fromMillisecondsSinceEpoch(_data.lastSuggest);
    if (DateTime.now().difference(last) < week) return;
    await _suggest(quiet: true);
  }

  Future<void> _suggest({bool quiet = false}) async {
    if (_suggesting) return;
    _suggesting = true;
    try {
      final calls = await Phone.calls(week.inDays);
      if (!mounted) return;
      if (calls == null) {
        // Не дал доступ — не спрашиваем каждую неделю, вернуть можно в настройках.
        if (quiet) {
          _change(() => _data.suggest = false);
        } else {
          showNote(context, t('noCallLog'));
        }
        return;
      }
      final list = pickFrequent(_data, calls);
      _change(() => _data.lastSuggest = DateTime.now().millisecondsSinceEpoch);
      if (list.isEmpty) {
        if (!quiet) showNote(context, t('frequentNone'));
        return;
      }
      final choice = await showFrequentSheet(context, list, _data.lang);
      if (!mounted || choice == null || choice.isEmpty) return;
      _change(() {
        var added = false;
        choice.forEach((f, add) {
          if (!add) {
            _data.declined.add(f.key);
            return;
          }
          var id = f.contactId;
          if (id == null) {
            id = _data.nextId();
            _data.contacts.add(Contact(id: id, name: f.name, tab: 3, phones: [f.phone], channels: [Channel('sms', 'n1')]));
          }
          if (!_data.favorites.contains(id)) _data.favorites.add(id);
          added = true;
        });
        if (added) {
          _tab = 4;
          _search.clear();
        }
      });
    } finally {
      _suggesting = false;
    }
  }

  // ---- Настройки ----

  Future<void> _settings() async {
    FocusManager.instance.primaryFocus?.unfocus();
    await Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsPage(
          data: () => _data,
          metrics: _metrics,
          onChange: _change,
          onSuggest: _suggest,
          onRestore: (d) {
            _broken = false;
            _change(() {
              _data = d..lang = _data.lang;
              _tab = 0;
              _ordering = false;
              _search.clear();
            });
          },
        ),
      ),
    );
  }

  Future<void> _pageSheet() => showModalBottomSheet<void>(
        context: context,
        backgroundColor: AppColors.panel,
        barrierColor: Colors.transparent,
        builder: (sheet) => StatefulBuilder(builder: (sheet, refresh) {
          final m = _metrics(context);
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                ViewPicker(
                  m: m,
                  lang: _data.lang,
                  view: _data.view,
                  onPick: (v) {
                    Navigator.pop(sheet);
                    _change(() => _data.view = v);
                  },
                ),
                RowsSlider(
                  rows: _data.rows,
                  lang: _data.lang,
                  onChanged: (v) {
                    _change(() => _data.rows = v);
                    refresh(() {});
                  },
                ),
                FrameButton(
                  m: m,
                  icon: 'settings',
                  text: t('allSettings'),
                  onTap: () {
                    Navigator.pop(sheet);
                    _settings();
                  },
                ),
              ]),
            ),
          );
        }),
      );

  // ---- Вкладки ----

  void _go(int tab, {int dir = 0}) {
    setState(() {
      _tab = tab;
      _dir = dir;
      _ordering = false;
      _search.clear();
    });
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// Вправо и по дуге вверх-вправо — следующая вкладка, влево и вниз-влево — предыдущая, по кругу.
  void _swipeEnd(PointerUpEvent e) {
    _pointers--;
    final start = _swipeStart;
    _swipeStart = null;
    if (start == null || _ordering || _query.isNotEmpty) return;
    final d = e.position - start;
    if (d.dx.abs() < 55 || d.dy.abs() >= 1.7 * d.dx.abs()) return;
    final dir = d.dx > 0 ? 1 : -1;
    _go((_tab + dir + 5) % 5, dir: dir);
  }

  // ---- Экран ----

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: !_ordering && _query.isEmpty,
        onPopInvokedWithResult: (did, _) {
          if (!did) {
            setState(() {
              _ordering = false;
              _search.clear();
            });
          }
        },
        child: Scaffold(
          resizeToAvoidBottomInset: _data.view != AppView.page,
          body: SafeArea(child: _data.view == AppView.page && _data.contacts.isNotEmpty ? _page() : _list()),
        ),
      );

  Widget _page() {
    final m = _metrics(context);
    final people = _data.pageContacts.take(_data.rows * 3).toList();
    return Padding(
      padding: const EdgeInsets.fromLTRB(Metrics.padding, Metrics.padding, Metrics.padding, 0),
      child: Column(children: [
        Expanded(
          child: SingleChildScrollView(
            // прокрутка нужна только экранам, где 18-точечные поля не помещаются
            child: Column(children: [
              for (var r = 0; r * 3 < people.length; r++) ...[
                if (r > 0) const SizedBox(height: Metrics.rowGap),
                TileRow(people: people.skip(r * 3).take(3).toList(), m: m, lang: _data.lang, actions: _pageActions),
              ],
            ]),
          ),
        ),
        SizedBox(height: Metrics.stripHeight, child: HoldStrip(text: t('holdHint'), onHold: _pageSheet)),
      ]),
    );
  }

  Widget _list() {
    final m = _metrics(context);
    return Column(children: [
      _header(),
      Expanded(
        child: Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: (e) {
            _pointers++;
            _swipeStart = _pointers == 1 ? e.position : null;
          },
          onPointerUp: _swipeEnd,
          onPointerCancel: (_) {
            _pointers--;
            _swipeStart = null;
          },
          child: TweenAnimationBuilder<double>(
            key: ValueKey(_tab),
            tween: Tween(begin: _dir == 0 || MediaQuery.disableAnimationsOf(context) ? 0 : -60.0 * _dir, end: 0),
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOut,
            builder: (_, x, child) => Transform.translate(offset: Offset(x, 0), child: child),
            child: _content(m),
          ),
        ),
      ),
    ]);
  }

  Widget _header() => Container(
        decoration: const BoxDecoration(color: AppColors.panel, border: Border(bottom: BorderSide(color: AppColors.line))),
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
            child: Row(children: [
              Expanded(
                child: SizedBox(
                  height: 36,
                  child: TextField(
                    key: const Key('search'),
                    controller: _search,
                    textAlignVertical: TextAlignVertical.center,
                    style: inputStyle,
                    strutStyle: const StrutStyle(fontSize: 15, height: 1.2, forceStrutHeight: true),
                    onChanged: (_) => setState(() => _ordering = false),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: AppColors.back,
                      hintText: t('search'),
                      hintStyle: hintStyle,
                      contentPadding: inputPadding(context, 36, 11),
                      suffixIconConstraints: const BoxConstraints.tightFor(width: 40, height: 36),
                      suffixIcon: _query.isEmpty
                          ? null
                          : Semantics(
                              button: true,
                              label: t('cancel'),
                              child: GestureDetector(
                                onTap: () => setState(_search.clear),
                                child: const Center(child: LineIcon('x', size: 18, color: AppColors.muted)),
                              ),
                            ),
                      enabledBorder: _searchBorder(AppColors.line),
                      focusedBorder: _searchBorder(AppColors.blue),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              SquareButton('plus', label: t('newContact'), onTap: () => _edit(null)),
              const SizedBox(width: 8),
              SquareButton('settings', label: t('settings'), color: AppColors.muted, onTap: _settings),
            ]),
          ),
          SizedBox(
            height: 42,
            child: Row(children: [for (var i = 0; i < 5; i++) Expanded(flex: t('tab$i').length + 3, child: _tabButton(i))]),
          ),
        ]),
      );

  OutlineInputBorder _searchBorder(Color c) =>
      OutlineInputBorder(borderRadius: BorderRadius.circular(6), borderSide: BorderSide(color: c));

  Widget _tabButton(int i) {
    final on = _query.isEmpty && _tab == i;
    return Semantics(
      selected: on,
      button: true,
      child: InkWell(
        onTap: () => _go(i),
        child: Container(
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 3),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(width: 2, color: on ? AppColors.blue : Colors.transparent))),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              t('tab$i'),
              maxLines: 1,
              textScaler: TextScaler.noScaling,
              style: TextStyle(fontSize: 12.5, color: on ? AppColors.text : AppColors.muted),
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(Metrics m) {
    if (_broken) return _message(t('loadFailed'), t('settings'), _settings);
    if (_ordering) return _orderList();
    final q = _query;
    final people = q.isNotEmpty
        ? _data.contacts.where((c) => '${c.name} ${c.role} ${c.phones.join(' ')}'.toLowerCase().contains(q)).toList()
        : _tab == 4
            ? _data.favoriteContacts
            : _data.contacts.where((c) => c.tab == _tab).toList();
    if (people.isEmpty) {
      if (q.isNotEmpty) return _message(t('nothing'));
      return _tab == 4 && _data.contacts.isNotEmpty
          ? _message(t('emptyFav'), t('add'), () => setState(() => _ordering = true))
          : _message(t('empty'), t('addPerson'), () => _edit(null));
    }
    final advanced = _data.view != AppView.simple;
    final count = advanced ? people.length : (people.length / 3).ceil();
    final head = q.isEmpty && _tab == 4 ? 1 : 0;
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(Metrics.padding, Metrics.padding, Metrics.padding, 24),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: count + head,
      itemBuilder: (_, i) {
        if (i < head) {
          return _bar('${t('count')}${people.length}', BarButton(t('changeOrder'), onTap: () => setState(() => _ordering = true)));
        }
        final k = i - head;
        return Padding(
          padding: const EdgeInsets.only(bottom: Metrics.rowGap),
          child: advanced
              ? PersonCard(contact: people[k], m: m, lang: _data.lang, actions: _actions)
              : TileRow(people: people.skip(k * 3).take(3).toList(), m: m, lang: _data.lang, actions: _actions),
        );
      },
    );
  }

  Widget _message(String text, [String? button, VoidCallback? onTap]) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, color: AppColors.muted)),
            if (button != null) ...[const SizedBox(height: 16), BarButton(button, accent: true, onTap: onTap!)],
          ]),
        ),
      );

  Widget _bar(String text, Widget button) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13, color: AppColors.muted))),
          button,
        ]),
      );

  Widget _orderList() {
    final list = _data.favoriteContacts;
    final rest = _data.contacts.where((c) => !_data.favorites.contains(c.id)).toList();
    void move(int from, int to) => _change(() {
          final ids = [for (final c in list) c.id];
          ids.insert(to, ids.removeAt(from));
          _data.favorites = ids;
        });
    Widget button(String icon, String label, Contact c, VoidCallback? onTap) => Semantics(
          button: true,
          label: '$label: ${c.name}',
          child: InkWell(
            onTap: onTap,
            child: SizedBox(width: 44, height: 44, child: Center(child: LineIcon(icon, size: 18, color: onTap == null ? AppColors.line : AppColors.muted))),
          ),
        );
    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
      children: [
        _bar(t('orderHint'), BarButton(t('done'), accent: true, onTap: () => setState(() => _ordering = false))),
        for (var i = 0; i < list.length; i++)
          Container(
            height: 46,
            margin: const EdgeInsets.only(bottom: 6),
            decoration: BoxDecoration(
              color: AppColors.panel,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: AppColors.line),
            ),
            child: Row(children: [
              SizedBox(width: 34, child: Text('${i + 1}', textAlign: TextAlign.center, style: const TextStyle(color: AppColors.muted))),
              Expanded(
                child: Text(list[i].name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14, color: AppColors.text)),
              ),
              button('arrow-up', t('up'), list[i], i == 0 ? null : () => move(i, i - 1)),
              button('arrow-down', t('down'), list[i], i == list.length - 1 ? null : () => move(i, i + 1)),
              button('x', t('remove'), list[i], () => _change(() => _data.favorites.remove(list[i].id))),
            ]),
          ),
        if (rest.isNotEmpty) ...[
          SectionTitle(t('add'), top: 14),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final c in rest) BarButton('+ ${c.name}', onTap: () => _change(() => _data.favorites.add(c.id))),
          ]),
        ],
      ],
    );
  }
}

/// Полоска внизу «Одной страницы»: держать 2 секунды.
class HoldStrip extends StatelessWidget {
  const HoldStrip({super.key, required this.text, required this.onHold});

  final String text;
  final VoidCallback onHold;

  @override
  Widget build(BuildContext context) => Cell(
        label: text,
        radius: 0,
        border: 0,
        color: Colors.transparent,
        onHold: onHold,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(
            width: 120,
            height: 3,
            margin: const EdgeInsets.only(bottom: 4),
            decoration: BoxDecoration(color: AppColors.line, borderRadius: BorderRadius.circular(2)),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(text, maxLines: 1, textScaler: TextScaler.noScaling, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
          ),
        ]),
      );
}
