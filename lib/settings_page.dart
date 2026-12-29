import 'package:material_ui/material_ui.dart';

import 'icons.dart';
import 'l10n.dart';
import 'metrics.dart';
import 'model.dart';
import 'platform.dart';
import 'widgets.dart';

const appVersion = '0.3.0';

/// Строка вида экрана со схемой: сам переключатель и варианты под ним.
class ViewRow extends StatelessWidget {
  const ViewRow({super.key, required this.m, required this.view, required this.title, required this.note, required this.onTap, this.selected, this.open});

  final Metrics m;
  final AppView view;
  final String title;
  final String note;
  final VoidCallback onTap;
  final bool? selected;

  /// Для главной строки: раскрыт ли список.
  final bool? open;

  @override
  Widget build(BuildContext context) {
    final on = selected ?? false;
    return SizedBox(
      height: 54,
      child: Cell(
        label: '$title, $note',
        radius: m.radius,
        border: m.border,
        color: on ? AppColors.blue : AppColors.frame,
        selected: selected,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(children: [
            CustomPaint(size: const Size(44, 34), painter: _ViewPainter(view, on ? AppColors.blue : AppColors.muted)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 15, height: 1.2, color: on ? AppColors.blue : AppColors.text)),
                Text(note, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13, height: 1.2, color: AppColors.muted)),
              ]),
            ),
            if (open != null)
              RotatedBox(quarterTurns: open! ? 2 : 0, child: const LineIcon('chevron-down', size: 20, color: AppColors.muted)),
          ]),
        ),
      ),
    );
  }
}

/// Маленькая схема вида, поле 44×34.
class _ViewPainter extends CustomPainter {
  _ViewPainter(this.view, this.color);

  final AppView view;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    void box(double x, double y, double w, double h) =>
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), const Radius.circular(1.5)), paint);
    void tiles(double y) {
      for (final x in [0.5, 15.5, 30.5]) {
        box(x, y, 13, 5);
        box(x, y + 6.5, 6, 5);
        box(x + 7, y + 6.5, 6, 5);
      }
    }

    switch (view) {
      case AppView.advanced:
        for (final y in [1.0, 18.0]) {
          box(0.5, y, 13, 6);
          box(0.5, y + 7.5, 13, 6);
          for (final x in [15.0, 22.5, 30.0, 37.5]) {
            box(x, y, 6, 6);
          }
        }
      case AppView.simple:
        for (var x = 1.0; x < 43; x += 9) {
          canvas.drawLine(Offset(x, 3.5), Offset(x + 6, 3.5), paint);
        }
        tiles(9);
        tiles(22);
      case AppView.page:
        tiles(0.8);
        tiles(20.5);
    }
  }

  @override
  bool shouldRepaint(_ViewPainter old) => old.view != view || old.color != color;
}

/// Ползунок настройки: подпись, полоса и значение.
class SettingSlider extends StatelessWidget {
  const SettingSlider({super.key, required this.title, required this.text, required this.value, required this.min, required this.max, this.step = 1, required this.onChanged});

  final String title;
  final String text;
  final int value;
  final int min;
  final int max;
  final int step;
  final ValueChanged<int> onChanged;

  Widget _fit(String s, Color color, Alignment side) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: side,
        child: Text(s, maxLines: 1, style: TextStyle(fontSize: 13, color: color)),
      );

  @override
  Widget build(BuildContext context) => Row(children: [
        SizedBox(width: 112, child: _fit(title, AppColors.muted, Alignment.centerLeft)),
        Expanded(
          child: Slider(
            value: value.toDouble().clamp(min.toDouble(), max.toDouble()),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: (max - min) ~/ step,
            activeColor: AppColors.blue,
            inactiveColor: AppColors.line,
            semanticFormatterCallback: (_) => '$title: $text',
            onChanged: (v) {
              if (v.round() != value) onChanged(v.round());
            },
          ),
        ),
        SizedBox(width: 72, child: _fit(text, AppColors.text, Alignment.centerRight)),
      ]);
}

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.data, required this.metrics, required this.onChange, required this.onSuggest, required this.onRestore});

  final AppData Function() data;
  final Metrics Function(BuildContext) metrics;
  final void Function(VoidCallback) onChange;
  final Future<void> Function() onSuggest;
  final void Function(AppData) onRestore;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _views = false;

  AppData get d => widget.data();
  String t(String key) => tr(d.lang, key);

  void _set(VoidCallback f) {
    widget.onChange(f);
    setState(() {});
  }

  Future<void> _export() async {
    final now = DateTime.now();
    String two(int n) => '$n'.padLeft(2, '0');
    try {
      final ok = await Phone.saveFile('svyaz-${now.year}-${two(now.month)}-${two(now.day)}.json', d.encode());
      if (ok && mounted) showNote(context, t('exported'));
    } catch (_) {
      if (mounted) showNote(context, t('failed'));
    }
  }

  Future<void> _import() async {
    final AppData restored;
    try {
      final text = await Phone.openFile();
      if (text == null) return;
      restored = AppData.decode(text);
    } catch (_) {
      if (mounted) showNote(context, t('badFile'));
      return;
    }
    if (!mounted) return;
    if (d.contacts.isNotEmpty) {
      final yes = await ask(context, text: t('importAsk'), yes: t('replace'), no: t('cancel'), danger: true);
      if (yes != true || !mounted) return;
    }
    widget.onRestore(restored);
    setState(() {});
    showNote(context, '${t('imported')}${restored.contacts.length}');
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.metrics(context);
    const gap = SizedBox(height: Metrics.side);
    return Scaffold(
      body: SafeArea(
        child: Column(children: [
          Container(
            height: 52,
            decoration: const BoxDecoration(color: AppColors.panel, border: Border(bottom: BorderSide(color: AppColors.line))),
            child: Row(children: [
              Semantics(
                button: true,
                label: t('done'),
                child: InkWell(
                  onTap: () => Navigator.pop(context),
                  child: const SizedBox(width: 48, height: 52, child: Center(child: LineIcon('arrow-left', size: 22, color: AppColors.text))),
                ),
              ),
              Text(t('settings'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: AppColors.text)),
            ]),
          ),
          Expanded(
            child: ListView(padding: const EdgeInsets.fromLTRB(8, 0, 8, 24), children: [
              SectionTitle(t('screen'), top: 14),
              ViewRow(
                m: m,
                view: d.view,
                title: t('view'),
                note: t(d.view.name),
                open: _views,
                onTap: () => setState(() => _views = !_views),
              ),
              if (_views)
                for (final v in AppView.values)
                  Padding(
                    padding: const EdgeInsets.only(left: 14, top: Metrics.side),
                    child: ViewRow(
                      m: m,
                      view: v,
                      title: t(v.name),
                      note: t('${v.name}Hint'),
                      selected: v == d.view,
                      onTap: () {
                        _views = false;
                        _set(() => d.view = v);
                      },
                    ),
                  ),
              if (d.view == AppView.page)
                SettingSlider(title: t('rows'), text: '${d.rows}, ${t('places')} ${d.rows * 3}', value: d.rows, min: 3, max: 9, onChanged: (v) => _set(() => d.rows = v)),
              SectionTitle(t('gestures')),
              if (d.view == AppView.page) ...[
                SettingSlider(title: t('holdPhone'), text: _seconds(d.hold, 1), value: d.hold, min: 300, max: 2000, step: 100, onChanged: (v) => _set(() => d.hold = v)),
                SettingSlider(title: t('tapGap'), text: _seconds(d.gap, 2), value: d.gap, min: 200, max: 600, step: 50, onChanged: (v) => _set(() => d.gap = v)),
              ],
              SettingSlider(title: t('rubTimes'), text: '${d.rub}', value: d.rub, min: 2, max: 12, onChanged: (v) => _set(() => d.rub = v)),
              SectionTitle(t('language')),
              for (var r = 0; r < 2; r++) ...[
                if (r > 0) gap,
                Row(children: [
                  for (var i = 0; i < 2; i++) ...[
                    if (i > 0) const SizedBox(width: Metrics.side),
                    Expanded(child: _language(m, languages.keys.elementAt(r * 2 + i))),
                  ],
                ]),
              ],
              SectionTitle(t('frequent')),
              FrameButton(m: m, text: t('suggest'), selected: d.suggest, onTap: () => _set(() => d.suggest = !d.suggest)),
              gap,
              FrameButton(m: m, icon: 'phone', text: t('suggestNow'), onTap: () async {
                await widget.onSuggest();
                if (mounted) setState(() {});
              }),
              SectionTitle(t('backup')),
              FrameButton(m: m, icon: 'arrow-down', text: t('export'), onTap: _export),
              gap,
              FrameButton(m: m, icon: 'arrow-up', text: t('import'), onTap: _import),
              const SizedBox(height: 24),
              Text('${t('app')} $appVersion', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
            ]),
          ),
        ]),
      ),
    );
  }

  String _seconds(int ms, int digits) {
    final s = (ms / 1000).toStringAsFixed(digits);
    return '${d.lang == 'en' ? s : s.replaceAll('.', ',')} ${t('sec')}';
  }

  Widget _language(Metrics m, String code) =>
      FrameButton(m: m, text: languages[code], selected: d.lang == code, onTap: () => _set(() => d.lang = code));
}
