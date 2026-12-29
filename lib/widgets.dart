import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'icons.dart';
import 'l10n.dart';
import 'metrics.dart';
import 'model.dart';

/// Рамка-таблетка из демо: тап, два тапа и удержание.
class Cell extends StatefulWidget {
  const Cell({
    super.key,
    required this.child,
    required this.label,
    required this.radius,
    required this.border,
    this.color = AppColors.frame,
    this.onTap,
    this.onDoubleTap,
    this.onHold,
    this.holdFor = holdTime,
    this.selected,
  });

  final Widget child;
  final String label;
  final double radius;
  final double border;
  final Color color;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onHold;
  final Duration holdFor;
  final bool? selected;

  static const holdTime = Duration(seconds: 2);

  /// Дольше этого — уже не тап: отпустил удержание раньше времени, звонить нельзя.
  static const tapLimit = Duration(milliseconds: 600);

  @override
  State<Cell> createState() => _CellState();
}

class _CellState extends State<Cell> with SingleTickerProviderStateMixin {
  late final AnimationController _hold = AnimationController(vsync: this);
  Timer? _delay;
  bool _pressed = false;
  Duration _down = Duration.zero;
  Offset _from = Offset.zero;
  bool _short = true;

  @override
  void dispose() {
    _delay?.cancel();
    _hold.dispose();
    super.dispose();
  }

  void _start(PointerDownEvent e) {
    _down = e.timeStamp;
    _from = e.position;
    if (widget.onHold != null) {
      _delay?.cancel();
      // полоска появляется не сразу, чтобы не мелькала при тапе и потирании
      final wait = widget.holdFor * .25 < const Duration(milliseconds: 300) ? widget.holdFor * .25 : const Duration(milliseconds: 300);
      _hold.duration = widget.holdFor - wait;
      _delay = Timer(wait, () => _hold.forward(from: 0));
    }
    setState(() => _pressed = true);
  }

  void _stop() {
    _delay?.cancel();
    _hold.value = 0;
    if (mounted && _pressed) setState(() => _pressed = false);
  }

  @override
  Widget build(BuildContext context) {
    final onTap = widget.onTap, onDouble = widget.onDoubleTap, onHold = widget.onHold;
    return Semantics(
      button: true,
      selected: widget.selected,
      label: widget.label,
      onTap: onTap,
      onLongPress: onHold,
      excludeSemantics: true,
      child: Listener(
        onPointerDown: _start,
        onPointerUp: (e) {
          _short = onHold == null || e.timeStamp - _down < (widget.holdFor < Cell.tapLimit ? widget.holdFor : Cell.tapLimit);
          _stop();
        },
        onPointerCancel: (_) => _stop(),
        onPointerMove: (e) {
          if (_pressed && ((e.position - _from).distance > kTouchSlop || !(context.size?.contains(e.localPosition) ?? false))) _stop();
        },
        child: RawGestureDetector(
          behavior: HitTestBehavior.opaque,
          gestures: {
            if (onTap != null)
              TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                TapGestureRecognizer.new,
                (r) => r.onTap = () {
                  if (_short) onTap();
                },
              ),
            if (onDouble != null)
              DoubleTapGestureRecognizer: GestureRecognizerFactoryWithHandlers<DoubleTapGestureRecognizer>(
                DoubleTapGestureRecognizer.new,
                (r) => r.onDoubleTap = onDouble,
              ),
            if (onHold != null)
              LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(duration: widget.holdFor),
                (r) => r.onLongPress = () {
                  _stop();
                  onHold();
                },
              ),
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(widget.radius),
            child: DecoratedBox(
              decoration: BoxDecoration(color: _pressed ? AppColors.pressed : null),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Center(child: widget.child),
                  if (onHold != null)
                    Align(
                      alignment: Alignment.bottomLeft,
                      child: AnimatedBuilder(
                        animation: _hold,
                        builder: (_, _) => FractionallySizedBox(
                          widthFactor: _hold.value,
                          child: const SizedBox(height: 3, child: ColoredBox(color: AppColors.blue)),
                        ),
                      ),
                    ),
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(widget.radius),
                        border: Border.all(width: widget.border, color: widget.color),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Что умеет плитка человека.
class PersonActions {
  const PersonActions({required this.onCall, required this.onSms, required this.onEdit, required this.onChannel, this.onPhone, this.onPick, this.pickTime = Cell.holdTime});

  final void Function(Contact c, int phone) onCall;
  final void Function(Contact c, int phone)? onSms;
  final void Function(Contact c)? onEdit;
  final void Function(Contact c, Channel channel)? onChannel;

  /// Тап по трубке, если он отличается от тапа по имени.
  final void Function(Contact c, int phone)? onPhone;

  /// Трубку подержали [pickTime]: человека переносят на другое место.
  final void Function(Contact c)? onPick;
  final Duration pickTime;
}

/// Имя и под ним один или два номера.
class PersonTile extends StatelessWidget {
  const PersonTile({super.key, required this.contact, required this.m, required this.lang, required this.actions, this.fieldHeight});

  final Contact contact;
  final Metrics m;
  final String lang;
  final PersonActions? actions;

  /// Высота каждого из двух полей, по умолчанию одна строка сетки.
  final double? fieldHeight;

  @override
  Widget build(BuildContext context) {
    final h = fieldHeight ?? m.cell;
    final a = actions;
    final c = contact;
    Widget phone(int i) => Cell(
          label: '${tr(lang, 'call')}: ${c.name}, ${tr(lang, i == 0 ? 'phone1' : 'phone2')}',
          radius: m.radius,
          border: m.border,
          onTap: a == null ? null : () => (a.onPhone ?? a.onCall)(c, i),
          onDoubleTap: a?.onSms == null ? null : () => a!.onSms!(c, i),
          onHold: a?.onPick == null ? null : () => a!.onPick!(c),
          holdFor: a?.pickTime ?? Cell.holdTime,
          child: LineIcon('phone', size: m.icon, color: AppColors.blue, stroke: Metrics.stroke),
        );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: h,
          child: Cell(
            label: '${tr(lang, 'call')}: ${c.name}',
            radius: m.radius,
            border: m.border,
            onTap: a == null ? null : () => a.onCall(c, 0),
            onDoubleTap: a?.onSms == null ? null : () => a!.onSms!(c, 0),
            onHold: a?.onEdit == null ? null : () => a!.onEdit!(c),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                c.name.isEmpty ? tr(lang, 'name') : c.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                textScaler: TextScaler.noScaling,
                style: TextStyle(fontSize: m.font, height: 1.1, fontWeight: FontWeight.w400, color: AppColors.text),
              ),
            ),
          ),
        ),
        const SizedBox(height: Metrics.inner),
        SizedBox(
          height: h,
          child: Row(children: [
            Expanded(child: phone(0)),
            if (c.phones.length > 1) ...[const SizedBox(width: Metrics.inner), Expanded(child: phone(1))],
          ]),
        ),
      ],
    );
  }
}

/// Продвинутый вид: слева человек, справа до четырёх значков в ряд.
class PersonCard extends StatelessWidget {
  const PersonCard({super.key, required this.contact, required this.m, required this.lang, required this.actions});

  final Contact contact;
  final Metrics m;
  final String lang;
  final PersonActions? actions;

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final tile = Metrics.tileWidth(box.maxWidth);
        final half = (tile - Metrics.inner) / 2;
        final items = contact.channels;
        final rows = (items.length / 4).ceil();
        final lines = rows < 2 ? 2 : rows;
        final height = lines * m.cell + (lines - 1) * Metrics.inner;
        return SizedBox(
          height: height,
          child: Stack(children: [
            Positioned(
              left: 0,
              top: 0,
              width: tile,
              child: PersonTile(contact: contact, m: m, lang: lang, actions: actions, fieldHeight: (height - Metrics.inner) / 2),
            ),
            for (var i = 0; i < items.length; i++)
              Positioned(
                // значки стоят в тех же колонках, что и трубки соседних плиток
                left: (1 + i % 4 ~/ 2) * (tile + Metrics.side) + (i % 2) * (half + Metrics.inner),
                top: (i ~/ 4) * (m.cell + Metrics.inner),
                width: half,
                height: m.cell,
                child: Cell(
                  label: '${tr(lang, items[i].kind)}: ${contact.name}',
                  radius: m.radius,
                  border: m.border,
                  onTap: actions?.onChannel == null ? null : () => actions!.onChannel!(contact, items[i]),
                  child: LineIcon(channelIcons[items[i].kind]!, size: m.icon, color: AppColors.muted, stroke: Metrics.stroke),
                ),
              ),
          ]),
        );
      });
}

/// Ряд из трёх плиток. Недостающие места пустые.
class TileRow extends StatelessWidget {
  const TileRow({super.key, required this.people, required this.m, required this.lang, required this.actions});

  final List<Contact> people;
  final Metrics m;
  final String lang;
  final PersonActions? actions;

  @override
  Widget build(BuildContext context) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < 3; i++) ...[
            if (i > 0) const SizedBox(width: Metrics.side),
            Expanded(child: i < people.length ? PersonTile(contact: people[i], m: m, lang: lang, actions: actions) : const SizedBox()),
          ],
        ],
      );
}

/// Кнопка-таблетка с текстом и значком для редактуры и настроек.
class FrameButton extends StatelessWidget {
  const FrameButton({super.key, required this.m, this.text, this.icon, this.label, this.onTap, this.color, this.selected, this.height});

  final Metrics m;
  final String? text;
  final String? icon;
  final String? label;
  final VoidCallback? onTap;
  final Color? color;
  final bool? selected;
  final double? height;

  @override
  Widget build(BuildContext context) {
    final on = selected ?? false;
    final c = on ? AppColors.blue : color ?? AppColors.muted;
    return SizedBox(
      height: height ?? m.cell,
      child: Cell(
        label: label ?? text ?? '',
        radius: m.radius,
        border: m.border,
        color: on ? AppColors.blue : AppColors.frame,
        selected: selected,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            if (icon != null) LineIcon(icon!, size: m.icon, color: c, stroke: Metrics.stroke),
            if (icon != null && text != null) const SizedBox(width: 8),
            if (text != null)
              Flexible(child: Text(text!, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 14, color: c))),
          ]),
        ),
      ),
    );
  }
}

/// Небольшая кнопка шапки: «Изменить порядок», «Сохранить».
class BarButton extends StatelessWidget {
  const BarButton(this.text, {super.key, required this.onTap, this.accent = false});

  final String text;
  final VoidCallback onTap;
  final bool accent;

  @override
  Widget build(BuildContext context) => TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          backgroundColor: AppColors.pressed,
          foregroundColor: accent ? AppColors.blue : AppColors.text,
          minimumSize: const Size(0, 36),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          textStyle: const TextStyle(fontFamily: 'Roboto', fontSize: 14, fontWeight: FontWeight.w400),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6),
            side: BorderSide(color: accent ? AppColors.blue : AppColors.line),
          ),
        ),
        child: Text(text),
      );
}

class SquareButton extends StatelessWidget {
  const SquareButton(this.icon, {super.key, required this.label, required this.onTap, this.color = AppColors.blue});

  final String icon;
  final String label;
  final VoidCallback onTap;
  final Color color;

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        label: label,
        child: Material(
          color: AppColors.back,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6), side: const BorderSide(color: AppColors.line)),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(width: 44, height: 36, child: Center(child: LineIcon(icon, size: 20, color: color))),
          ),
        ),
      );
}

/// Отступы поля ввода, чтобы рамка занимала ровно [height].
EdgeInsets inputPadding(BuildContext context, double height, double side) {
  final line = MediaQuery.textScalerOf(context).scale(15) * 1.2;
  return EdgeInsets.symmetric(horizontal: side, vertical: height > line ? (height - line) / 2 : 0);
}

const inputStyle = TextStyle(fontSize: 15, height: 1.2, color: AppColors.text);
const hintStyle = TextStyle(fontSize: 15, height: 1.2, color: Color(0xFF7D8691));

class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.top = 20});

  final String text;
  final double top;

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(top: top, bottom: 7),
        child: Text(text, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
      );
}

void showNote(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: Text(text, style: const TextStyle(color: AppColors.text)),
      backgroundColor: AppColors.pressed,
      duration: const Duration(seconds: 3),
    ));
}

/// Вопрос внизу экрана. true — подтвердил, false — второй ответ, null — закрыл.
Future<bool?> ask(BuildContext context, {required String text, required String yes, required String no, bool danger = false}) =>
    showModalBottomSheet<bool>(
      context: context,
      backgroundColor: AppColors.panel,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(text, style: const TextStyle(fontSize: 15, color: AppColors.text)),
            const SizedBox(height: 14),
            Row(children: [
              Expanded(child: BarButton(no, onTap: () => Navigator.pop(context, false))),
              const SizedBox(width: 8),
              Expanded(
                child: danger
                    ? TextButton(
                        onPressed: () => Navigator.pop(context, true),
                        style: TextButton.styleFrom(
                          foregroundColor: AppColors.red,
                          minimumSize: const Size(0, 36),
                          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          textStyle: const TextStyle(fontFamily: 'Roboto', fontSize: 14, fontWeight: FontWeight.w400),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(6),
                            side: const BorderSide(color: AppColors.line),
                          ),
                        ),
                        child: Text(yes),
                      )
                    : BarButton(yes, accent: true, onTap: () => Navigator.pop(context, true)),
              ),
            ]),
          ]),
        ),
      ),
    );
