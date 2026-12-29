import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'icons.dart';
import 'l10n.dart';
import 'metrics.dart';
import 'model.dart';
import 'platform.dart';
import 'widgets.dart';

/// Итог редактуры: сохранить человека или удалить.
class EditResult {
  EditResult.save(this.contact, {required this.favorite}) : deleted = false;
  EditResult.delete(this.contact)
      : deleted = true,
        favorite = false;

  final Contact contact;
  final bool favorite;
  final bool deleted;
}

class EditPage extends StatefulWidget {
  const EditPage({super.key, required this.contact, required this.isNew, required this.favorite, required this.m, required this.lang, required this.advanced});

  final Contact contact;
  final bool isNew;
  final bool favorite;
  final Metrics m;
  final String lang;

  /// В «Плитках» и на «Панели» раздел значков открывается кнопкой.
  final bool advanced;

  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  late final Contact _c = widget.contact.copy();
  late bool _favorite = widget.favorite;
  late final TextEditingController _name = TextEditingController(text: _c.name);
  late final TextEditingController _role = TextEditingController(text: _c.role);
  late final TextEditingController _phone1 = TextEditingController(text: _c.phones.firstOrNull ?? '');
  late final TextEditingController _phone2 = TextEditingController(text: _c.phones.length > 1 ? _c.phones[1] : '');
  late bool _second = _c.phones.length > 1;
  final Map<Channel, TextEditingController> _values = {};
  final _scroll = ScrollController();
  late final String _before = _snapshot();
  String? _nameError, _phoneError;
  late bool _icons = widget.advanced;

  String t(String key) => tr(widget.lang, key);
  Metrics get m => widget.m;

  @override
  void initState() {
    super.initState();
    _before; // запомнить исходное состояние до первых правок
  }

  @override
  void dispose() {
    for (final c in [_name, _role, _phone1, _phone2, ..._values.values]) {
      c.dispose();
    }
    _scroll.dispose();
    super.dispose();
  }

  /// Человек так, как он выглядит сейчас в полях.
  Contact _draft() {
    final second = _phone2.text.trim();
    return _c.copy()
      ..name = _name.text.trim()
      ..role = _role.text.trim()
      ..phones = [
        if (_phone1.text.trim().isNotEmpty) _phone1.text.trim(),
        if (_second && second.isNotEmpty) second,
      ];
  }

  String _snapshot() => jsonEncode([_draft().toJson(), _favorite]);

  Future<void> _leave() async {
    if (_snapshot() == _before) {
      Navigator.pop(context);
      return;
    }
    final save = await ask(context, text: t('unsaved'), yes: t('save'), no: t('drop'));
    if (!mounted || save == null) return;
    save ? _save() : Navigator.pop(context);
  }

  void _save() {
    final c = _draft();
    setState(() {
      _nameError = c.name.isEmpty ? t('needName') : null;
      _phoneError = c.phones.isEmpty ? t('needPhone') : null;
    });
    if (_nameError != null || _phoneError != null) {
      _scroll.animateTo(0, duration: const Duration(milliseconds: 200), curve: Curves.easeOut);
      return;
    }
    if (c.phones.length < 2) {
      for (final x in c.channels) {
        if (x.value == 'n2') x.value = 'n1';
      }
    }
    Navigator.pop(context, EditResult.save(c, favorite: _favorite));
  }

  Future<void> _delete() async {
    final yes = await ask(context, text: '${_name.text.trim()}\n${t('deleteAsk')}', yes: t('deleteYes'), no: t('cancel'), danger: true);
    if (yes == true && mounted) Navigator.pop(context, EditResult.delete(widget.contact));
  }

  Future<void> _pick() async {
    final p = await Phone.pickPhone();
    if (p == null || !mounted) return;
    setState(() {
      _name.text = p.name;
      _phone1.text = p.phone;
      _nameError = _phoneError = null;
    });
  }

  /// Только номер: имя и второй номер остаются как были.
  Future<void> _pickInto(TextEditingController phone) async {
    final p = await Phone.pickPhone();
    if (p == null || !mounted) return;
    setState(() {
      phone.text = p.phone;
      if (_name.text.trim().isEmpty) {
        _name.text = p.name;
        _nameError = null;
      }
      _phoneError = null;
    });
  }

  Widget _book(TextEditingController phone, String title) => SizedBox(
        width: 40,
        child: FrameButton(m: m, icon: 'address-book', label: '${t('phoneBook')}: $title', color: AppColors.blue, onTap: () => _pickInto(phone)),
      );

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (did, _) {
          if (!did) _leave();
        },
        child: Scaffold(
          body: SafeArea(
            child: Column(children: [
              Container(
                height: 52,
                padding: const EdgeInsets.only(right: 8),
                decoration: const BoxDecoration(color: AppColors.panel, border: Border(bottom: BorderSide(color: AppColors.line))),
                child: Row(children: [
                  Semantics(
                    button: true,
                    label: t('cancel'),
                    child: InkWell(
                      onTap: _leave,
                      child: const SizedBox(width: 48, height: 52, child: Center(child: LineIcon('arrow-left', size: 22, color: AppColors.text))),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      t(widget.isNew ? 'newContact' : 'edit'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: AppColors.text),
                    ),
                  ),
                  BarButton(t('save'), accent: true, onTap: _save),
                ]),
              ),
              Expanded(
                child: SingleChildScrollView(
                  controller: _scroll,
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 24),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: _fields()),
                ),
              ),
            ]),
          ),
        ),
      );

  List<Widget> _fields() {
    const gap = SizedBox(height: Metrics.side);
    final draft = _draft();
    return [
      SectionTitle(t('preview'), top: 6),
      IgnorePointer(
        child: ExcludeSemantics(
          child: widget.advanced
              ? PersonCard(contact: draft, m: m, lang: widget.lang, actions: null)
              : TileRow(people: [draft], m: m, lang: widget.lang, actions: null),
        ),
      ),
      SectionTitle(t('person')),
      if (widget.isNew) ...[FrameButton(m: m, icon: 'address-book', text: t('phoneBook'), onTap: _pick), gap],
      _input(_name, t('name'), key: const Key('name'), onChanged: () => _nameError = null),
      gap,
      _input(_role, t('role'), key: const Key('role')),
      if (_nameError != null) _error(_nameError!),
      SectionTitle(t('phones')),
      Row(children: [
        Expanded(child: _input(_phone1, t('phone1'), key: const Key('phone1'), phone: true, onChanged: () => _phoneError = null)),
        const SizedBox(width: Metrics.side),
        _book(_phone1, t('phone1')),
      ]),
      gap,
      if (_second)
        Row(children: [
          Expanded(child: _input(_phone2, t('phone2'), key: const Key('phone2'), phone: true)),
          const SizedBox(width: Metrics.side),
          _book(_phone2, t('phone2')),
          const SizedBox(width: Metrics.side),
          SizedBox(
            width: 40,
            child: FrameButton(
              m: m,
              icon: 'x',
              label: '${t('remove')}: ${t('phone2')}',
              onTap: () => setState(() {
                _second = false;
                _phone2.clear();
                for (final x in _c.channels) {
                  if (x.value == 'n2') x.value = 'n1';
                }
              }),
            ),
          ),
        ])
      else
        FrameButton(m: m, icon: 'plus', text: t('secondPhone'), onTap: () => setState(() => _second = true)),
      if (_phoneError != null) _error(_phoneError!),
      SectionTitle(t('tab')),
      for (var r = 0; r < 2; r++) ...[
        Row(children: [
          for (var i = 0; i < 2; i++) ...[
            if (i > 0) const SizedBox(width: Metrics.side),
            Expanded(
              child: FrameButton(m: m, text: t('tab${r * 2 + i}'), selected: _c.tab == r * 2 + i, onTap: () => setState(() => _c.tab = r * 2 + i)),
            ),
          ],
        ]),
        gap,
      ],
      FrameButton(m: m, icon: 'star', text: t('showFavorite'), selected: _favorite, onTap: () => setState(() => _favorite = !_favorite)),
      if (!widget.advanced) ...[
        const SizedBox(height: 20),
        FrameButton(m: m, text: t('moreIcons'), selected: _icons, onTap: () => setState(() => _icons = !_icons)),
      ],
      if (_icons) ...[
        SectionTitle(t('icons')),
        for (var r = 0; r < 2; r++) ...[
          if (r > 0) gap,
          Row(children: [
            for (var i = 0; i < 5; i++) ...[
              if (i > 0) const SizedBox(width: Metrics.side),
              Expanded(child: _toggle(channelKinds[r * 5 + i])),
            ],
          ]),
        ],
        if (_c.channels.isNotEmpty) SectionTitle(t('targets')),
        for (var i = 0; i < _c.channels.length; i++) ...[if (i > 0) gap, _channelRow(i)],
      ],
      if (!widget.isNew) ...[
        const SizedBox(height: 26),
        FrameButton(m: m, icon: 'trash', text: t('delete'), color: AppColors.red, onTap: _delete),
      ],
    ];
  }

  Widget _toggle(String kind) => FrameButton(
        m: m,
        icon: channelIcons[kind],
        label: t(kind),
        selected: _c.channels.any((x) => x.kind == kind),
        onTap: () => setState(() {
          final had = _c.channels.length;
          _c.channels.removeWhere((x) => x.kind == kind);
          if (_c.channels.length == had) _c.channels.add(Channel(kind, phoneKinds.contains(kind) ? 'n1' : ''));
        }),
      );

  Widget _channelRow(int i) {
    final x = _c.channels[i];
    final byPhone = phoneKinds.contains(x.kind);
    final own = !byPhone || (x.value != 'n1' && x.value != 'n2');
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SizedBox(
        width: 32,
        height: m.cell,
        child: Center(child: LineIcon(channelIcons[x.kind]!, size: m.icon, color: AppColors.muted, stroke: Metrics.stroke)),
      ),
      const SizedBox(width: Metrics.side),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (byPhone) _source(x, own),
          if (byPhone && own) const SizedBox(height: Metrics.side),
          if (own)
            _input(
              _values.putIfAbsent(x, () => TextEditingController(text: x.value)),
              byPhone ? '+993' : t('${x.kind}Hint'),
              key: Key('value-${x.kind}'),
              phone: byPhone,
              onChanged: () => x.value = _values[x]!.text,
            ),
        ]),
      ),
      const SizedBox(width: Metrics.side),
      SizedBox(
        width: 40,
        child: FrameButton(
          m: m,
          icon: 'arrow-up',
          label: '${t('up')}: ${t(x.kind)}',
          onTap: i == 0
              ? null
              : () => setState(() {
                    _c.channels.removeAt(i);
                    _c.channels.insert(i - 1, x);
                  }),
        ),
      ),
      const SizedBox(width: Metrics.side),
      SizedBox(
        width: 40,
        child: FrameButton(m: m, icon: 'x', label: '${t('remove')}: ${t(x.kind)}', onTap: () => setState(() => _c.channels.remove(x))),
      ),
    ]);
  }

  /// Какой номер открывает мессенджер.
  Widget _source(Channel x, bool own) => Container(
        height: m.cell,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(m.radius),
          border: Border.all(width: m.border, color: AppColors.frame),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: own ? '' : x.value,
            isExpanded: true,
            isDense: true,
            dropdownColor: AppColors.panel,
            iconSize: 0,
            style: const TextStyle(fontFamily: 'Roboto', fontSize: 15, color: AppColors.text),
            items: [
              DropdownMenuItem(value: 'n1', child: Text('${t(x.kind)}: ${t('phone1')}', overflow: TextOverflow.ellipsis)),
              if (_second || x.value == 'n2')
                DropdownMenuItem(value: 'n2', child: Text('${t(x.kind)}: ${t('phone2')}', overflow: TextOverflow.ellipsis)),
              DropdownMenuItem(value: '', child: Text('${t(x.kind)}: ${t('otherNumber')}', overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (v) => setState(() {
              x.value = v!;
              _values.remove(x)?.dispose();
            }),
          ),
        ),
      );

  Widget _error(String text) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(text, style: const TextStyle(fontSize: 13, color: AppColors.red)),
      );

  Widget _input(TextEditingController controller, String hint, {Key? key, bool phone = false, VoidCallback? onChanged}) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(m.radius),
      borderSide: BorderSide(width: m.border, color: AppColors.frame),
    );
    return SizedBox(
      height: m.cell,
      child: TextField(
        key: key,
        controller: controller,
        keyboardType: phone ? TextInputType.phone : TextInputType.text,
        textCapitalization: phone || hint == t('mailHint') ? TextCapitalization.none : TextCapitalization.sentences,
        textAlignVertical: TextAlignVertical.center,
        style: inputStyle,
        strutStyle: const StrutStyle(fontSize: 15, height: 1.2, forceStrutHeight: true),
        onChanged: (_) => setState(() => onChanged?.call()),
        decoration: InputDecoration(
          isDense: true,
          hintText: hint,
          hintStyle: hintStyle,
          contentPadding: inputPadding(context, m.cell, 12),
          enabledBorder: border,
          focusedBorder: border.copyWith(borderSide: BorderSide(width: m.border, color: AppColors.blue)),
        ),
      ),
    );
  }
}
