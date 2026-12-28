import 'package:material_ui/material_ui.dart';

import 'icons.dart';
import 'l10n.dart';
import 'metrics.dart';
import 'model.dart';
import 'platform.dart';
import 'widgets.dart';

const appVersion = '0.1.0';

class ViewPicker extends StatelessWidget {
  const ViewPicker({super.key, required this.m, required this.lang, required this.view, required this.onPick});

  final Metrics m;
  final String lang;
  final AppView view;
  final ValueChanged<AppView> onPick;

  @override
  Widget build(BuildContext context) => Row(children: [
        for (final v in AppView.values) ...[
          if (v.index > 0) const SizedBox(width: Metrics.side),
          Expanded(child: FrameButton(m: m, height: 40, text: tr(lang, v.name), selected: v == view, onTap: () => onPick(v))),
        ],
      ]);
}

class RowsSlider extends StatelessWidget {
  const RowsSlider({super.key, required this.rows, required this.lang, required this.onChanged});

  final int rows;
  final String lang;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final value = '$rows, ${tr(lang, 'people')} ${rows * 3}';
    return Row(children: [
      Text(tr(lang, 'rows'), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
      Expanded(
        child: Slider(
          value: rows.toDouble(),
          min: 3,
          max: 9,
          divisions: 6,
          activeColor: AppColors.blue,
          inactiveColor: AppColors.line,
          semanticFormatterCallback: (_) => value,
          onChanged: (v) {
            if (v.round() != rows) onChanged(v.round());
          },
        ),
      ),
      Text(value, style: const TextStyle(fontSize: 13, color: AppColors.text)),
    ]);
  }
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
              SectionTitle(t('view')),
              ViewPicker(m: m, lang: d.lang, view: d.view, onPick: (v) => _set(() => d.view = v)),
              RowsSlider(rows: d.rows, lang: d.lang, onChanged: (v) => _set(() => d.rows = v)),
              SectionTitle(t('language'), top: 8),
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

  Widget _language(Metrics m, String code) =>
      FrameButton(m: m, text: languages[code], selected: d.lang == code, onTap: () => _set(() => d.lang = code));
}
