import 'package:material_ui/material_ui.dart';

import 'l10n.dart';
import 'metrics.dart';
import 'model.dart';
import 'widgets.dart';

/// Кого добавить (true), кого больше не предлагать (false). Без ответа человека в списке нет.
Future<Map<Frequent, bool>?> showFrequentSheet(BuildContext context, List<Frequent> people, String lang) =>
    showModalBottomSheet<Map<Frequent, bool>>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      backgroundColor: AppColors.panel,
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.88),
      builder: (_) => _FrequentSheet(people: people, lang: lang),
    );

class _FrequentSheet extends StatefulWidget {
  const _FrequentSheet({required this.people, required this.lang});

  final List<Frequent> people;
  final String lang;

  @override
  State<_FrequentSheet> createState() => _FrequentSheetState();
}

class _FrequentSheetState extends State<_FrequentSheet> {
  final Map<Frequent, bool> _choice = {};

  String t(String key) => tr(widget.lang, key);

  @override
  Widget build(BuildContext context) {
    final waiting = widget.people.where((f) => !_choice.containsKey(f)).toList();
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (did, _) {
        if (!did) Navigator.pop(context, _choice);
      },
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 16, 12, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(t('frequentTitle'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w500, color: AppColors.text)),
            const SizedBox(height: 2),
            Text(t('frequentText'), style: const TextStyle(fontSize: 13, color: AppColors.muted)),
            const SizedBox(height: 10),
            Flexible(
              child: SingleChildScrollView(child: Column(children: [for (final f in widget.people) _row(f)])),
            ),
            const SizedBox(height: 10),
            Row(children: [
              if (waiting.length > 1) ...[
                Expanded(
                  child: BarButton(t('addAll'), accent: true, onTap: () => setState(() {
                    for (final f in waiting) {
                      _choice[f] = true;
                    }
                  })),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(child: BarButton(t(waiting.isEmpty ? 'done' : 'later'), onTap: () => Navigator.pop(context, _choice))),
            ]),
          ]),
        ),
      ),
    );
  }

  Widget _row(Frequent f) {
    final done = _choice[f];
    final note = switch (done) {
      true => t('added'),
      false => t('declined'),
      null => '${t('callsCount')}${f.calls}${f.contactId == null ? t('fromBook') : ''}',
    };
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.line))),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(f.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15, color: AppColors.text)),
            Text(note, style: const TextStyle(fontSize: 13, color: AppColors.muted)),
          ]),
        ),
        const SizedBox(width: 8),
        if (done != null)
          BarButton(t('undo'), onTap: () => setState(() => _choice.remove(f)))
        else ...[
          BarButton(t('no'), onTap: () => setState(() => _choice[f] = false)),
          const SizedBox(width: 6),
          BarButton(t('add'), accent: true, onTap: () => setState(() => _choice[f] = true)),
        ],
      ]),
    );
  }
}
