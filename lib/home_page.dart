import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'edit_page.dart';
import 'frequent_sheet.dart';
import 'icons.dart';
import 'l10n.dart';
import 'metrics.dart';
import 'model.dart';
import 'platform.dart';
import 'rub.dart';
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

  RubCounter? _rub;
  int _rubPointer = -1;
  Offset _rubFrom = Offset.zero;

  /// На вкладках потирание начинается вбок, иначе это прокрутка. null — ещё не ясно.
  bool? _sideways;

  final _grid = GlobalKey();
  Offset _finger = Offset.zero;
  _Drag? _drag;

  Timer? _second;
  (int, int)? _tapped;

  static const week = Duration(days: 7);

  String t(String key) => tr(_data.lang, key);
  String get _query => _search.text.trim().toLowerCase();

  @override
  void initState() {
    super.initState();
    _data.sync();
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
    _second?.cancel();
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
    setState(() {
      f();
      _data.sync();
    });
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

  // На «Панели» тап по имени звонит сразу, 2 секунды — редактура.
  // Трубка: тап — звонок, два тапа — SMS, удержание — перенос.
  PersonActions get _pageActions => PersonActions(
        onCall: _call,
        onSms: null,
        onEdit: _edit,
        onChannel: null,
        onPhone: _phoneTap,
        onPick: _pick,
        pickTime: Duration(milliseconds: _data.hold),
      );

  void _phoneTap(Contact c, int i) {
    final again = (_second?.isActive ?? false) && _tapped == (c.id, i);
    _second?.cancel();
    if (again) {
      if (c.phones.length > i) unawaited(_open('sms', c.phones[i]));
      return;
    }
    _tapped = (c.id, i);
    _second = Timer(Duration(milliseconds: _data.gap), () {
      if (mounted) unawaited(_call(c, i));
    });
  }

  bool get _onPage => _data.view == AppView.page && !_broken;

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
    final contact = c ?? Contact(id: _data.nextId(), tab: !_onPage && _tab < 4 ? _tab : 3, channels: [Channel('sms', 'n1')]);
    final result = await Navigator.push<EditResult>(
      context,
      MaterialPageRoute(
        builder: (_) => EditPage(
          contact: contact,
          isNew: isNew,
          favorite: isNew ? !_onPage && _tab == 4 : _data.favorites.contains(contact.id),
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

  // ---- Потирание: вход в настройки ----

  void _rubStart(PointerDownEvent e) {
    if (_rub != null) return;
    _rub = RubCounter(e.position, e.timeStamp);
    _rubPointer = e.pointer;
    _rubFrom = e.position;
    _sideways = null;
  }

  /// true — натёрли сколько нужно.
  bool _rubMove(PointerMoveEvent e) {
    final rub = _rub;
    if (rub == null || e.pointer != _rubPointer) return false;
    rub.move(e.position, e.timeStamp);
    if (rub.count < _data.rub) return false;
    _rub = null;
    unawaited(HapticFeedback.mediumImpact());
    return true;
  }

  void _rubEnd(PointerEvent e) {
    if (e.pointer == _rubPointer) _rub = null;
  }

  static bool _isSide(Offset d) => d.dy.abs() < 1.7 * d.dx.abs();

  // ---- Перенос человека на «Панели» ----

  void _pick(Contact c) {
    if (_drag != null || _rub == null) return;
    final ids = [for (final p in _data.people.take(_data.rows * 3)) p.id];
    _second?.cancel();
    unawaited(HapticFeedback.mediumImpact());
    setState(() {
      _drag = _Drag(id: c.id, pointer: _rubPointer, from: _rubFrom, home: ids.indexOf(c.id), ids: ids);
      _rub = null;
    });
  }

  void _dragMove(_Drag d, double width, double height) {
    final box = _grid.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return;
    final p = box.globalToLocal(_finger);
    final col = (p.dx / (width + Metrics.side)).floor().clamp(0, 2);
    final row = (p.dy / (height + Metrics.rowGap)).floor().clamp(0, _data.rows - 1);
    final to = (row * 3 + col).clamp(0, d.ids.length - 1);
    setState(() {
      if (d.ids.indexOf(d.id) == to) return;
      d.ids
        ..remove(d.id)
        ..insert(to, d.id);
    });
  }

  void _drop(_Drag d, {required bool keep}) {
    if (!keep) {
      setState(() => _drag = null);
      return;
    }
    _change(() {
      _drag = null;
      _data.order = [...d.ids, ..._data.order.where((id) => !d.ids.contains(id))];
    });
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
    final rubbed = (_rub?.count ?? 0) > 2;
    _rubEnd(e);
    if (start == null || rubbed || _ordering || _query.isNotEmpty) return;
    final d = e.position - start;
    if (d.dx.abs() < 55 || !_isSide(d)) return;
    final dir = d.dx > 0 ? 1 : -1;
    _go((_tab + dir + 5) % 5, dir: dir);
  }

  // ---- Экран ----

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: _onPage || (!_ordering && _query.isEmpty),
        onPopInvokedWithResult: (did, _) {
          if (!did) {
            setState(() {
              _ordering = false;
              _search.clear();
            });
          }
        },
        child: Scaffold(
          resizeToAvoidBottomInset: !_onPage,
          body: SafeArea(child: _onPage ? _page() : _list()),
        ),
      );

  /// «Панель»: люди на весь экран и плюс на первом свободном месте.
  Widget _page() {
    final m = _metrics(context);
    final places = _data.rows * 3;
    final drag = _drag;
    final people = drag == null ? _data.people.take(places).toList() : [for (final id in drag.ids) ?_data.byId(id)];
    final count = people.length < places ? people.length + 1 : places;
    final height = m.cell * 2 + Metrics.inner;
    final lines = (count / 3).ceil();
    final time = MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 170);

    Widget grid(double width) {
      Offset slot(int i) => Offset(i % 3 * (width + Metrics.side), i ~/ 3 * (height + Metrics.rowGap));
      Widget place(Key key, Offset at, Widget child, {Duration? duration}) => AnimatedPositioned(
            key: key,
            duration: duration ?? time,
            curve: Curves.easeOut,
            left: at.dx,
            top: at.dy,
            width: width,
            height: height,
            child: child,
          );
      Widget person(int i) {
        final c = people[i];
        final up = c.id == drag?.id;
        return place(
          ValueKey(c.id),
          up ? slot(drag!.home) + (_finger - drag.from) : slot(i),
          Transform.scale(
            scale: up ? 1.06 : 1,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: up ? AppColors.pressed : null,
                borderRadius: BorderRadius.circular(m.radius),
              ),
              child: PersonTile(contact: c, m: m, lang: _data.lang, actions: _pageActions),
            ),
          ),
          duration: up ? Duration.zero : null,
        );
      }

      final lifted = drag == null ? -1 : people.indexWhere((c) => c.id == drag.id);
      return Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) {
          if (_drag != null) return;
          _finger = e.position;
          _rubStart(e);
        },
        onPointerMove: (e) {
          final d = _drag;
          if (d != null) {
            if (e.pointer != d.pointer) return;
            _finger = e.position;
            _dragMove(d, width, height);
            return;
          }
          if (_rubMove(e)) unawaited(_settings());
        },
        onPointerUp: (e) {
          _rubEnd(e);
          final d = _drag;
          if (d != null && e.pointer == d.pointer) _drop(d, keep: true);
        },
        onPointerCancel: (e) {
          _rubEnd(e);
          final d = _drag;
          if (d != null && e.pointer == d.pointer) _drop(d, keep: false);
        },
        child: AbsorbPointer(
          // пока человека несут, второй палец ничего не нажимает
          absorbing: drag != null,
          child: SingleChildScrollView(
            // прокрутка нужна только экранам, где 18-точечные поля не помещаются
            clipBehavior: drag == null ? Clip.hardEdge : Clip.none,
            child: SizedBox(
              height: lines * height + (lines - 1) * Metrics.rowGap,
              child: Stack(key: _grid, clipBehavior: Clip.none, children: [
                for (var i = 0; i < people.length; i++)
                  if (i != lifted) person(i),
                if (people.length < places)
                  place(
                    const ValueKey('plus'),
                    slot(people.length),
                    // удержание, чтобы не задеть случайно
                    Cell(
                      label: t('newContact'),
                      radius: m.radius,
                      border: m.border,
                      onHold: () => _edit(null),
                      child: LineIcon('plus', size: m.icon * 1.3, color: AppColors.blue, stroke: Metrics.stroke),
                    ),
                  ),
                if (lifted >= 0) person(lifted),
              ]),
            ),
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(Metrics.padding, Metrics.padding, Metrics.padding, 0),
      child: Column(children: [
        Expanded(child: LayoutBuilder(builder: (_, box) => grid(Metrics.tileWidth(box.maxWidth)))),
        SizedBox(height: Metrics.stripHeight, child: HoldStrip(text: t('holdHint'), onHold: _settings)),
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
            if (!_ordering) _rubStart(e);
          },
          onPointerMove: (e) {
            final d = e.position - _rubFrom;
            if (_rub != null && _sideways == null && d.distance > 6) _sideways = _isSide(d);
            if (_sideways == true && _rubMove(e)) {
              _swipeStart = null;
              unawaited(_settings());
            }
          },
          onPointerUp: _swipeEnd,
          onPointerCancel: (e) {
            _rubEnd(e);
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
            : _data.people.where((c) => c.tab == _tab).toList();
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
    final rest = _data.people.where((c) => !_data.favorites.contains(c.id)).toList();
    void move(int from, int to) => _change(() {
          final ids = [for (final c in list) c.id];
          ids.insert(to, ids.removeAt(from));
          _data.arrange(ids);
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

/// Человек, которого переносят на другое место.
class _Drag {
  _Drag({required this.id, required this.pointer, required this.from, required this.home, required this.ids});

  final int id;
  final int pointer;

  /// Где палец лёг на экран и на каком месте тогда стоял человек.
  final Offset from;
  final int home;

  /// Новый порядок видимых людей.
  final List<int> ids;
}

/// Полоска внизу «Панели»: держать 2 секунды.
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
