import 'package:material_ui/material_ui.dart';

import 'diary_ui.dart';

const _moods = [
  (emoji: '😞', label: '很低落'),
  (emoji: '😟', label: '不太好'),
  (emoji: '😐', label: '平靜'),
  (emoji: '🙂', label: '愉快'),
  (emoji: '😄', label: '很開心'),
];

const _emotions = [
  '開心',
  '有成就感',
  '平靜',
  '感恩',
  '期待',
  '放鬆',
  '擔憂',
  '焦慮',
  '難過',
  '煩躁',
  '孤單',
  '壓力大',
  '無力感',
];
const _triggers = ['工作', '家庭', '健康', '人際關係', '學習', '其他'];
const _intensities = ['非常輕微', '輕微', '中等', '強烈', '非常強烈'];
const _energies = ['極度疲憊', '疲倦', '普通', '有精神', '精力充沛'];
const _arousalLevels = ['非常平靜', '平靜', '普通', '激動', '非常激動'];
const _weekdays = ['一', '二', '三', '四', '五', '六', '日'];

String _dateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

DateTime _timestamp(Map<String, dynamic> entry) =>
    DateTime.parse(entry['createdAt'] as String);

String _shortDate(String date) {
  final day = DateTime.parse(date);
  return '${day.month} 月 ${day.day} 日';
}

List<String> _entryEmotions(Map<String, dynamic> entry) =>
    (entry['emotions'] as List?)?.whereType<String>().toList() ?? [];

class DiaryPage extends StatelessWidget {
  const DiaryPage({
    super.key,
    required this.entries,
    required this.onSave,
    required this.onDelete,
  });

  final List<Map<String, dynamic>> entries;
  final Future<void> Function(Map<String, dynamic>) onSave;
  final Future<void> Function(String) onDelete;

  Future<void> _addEntry(BuildContext context) async {
    await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(builder: (context) => _EditorPage(onSave: onSave)),
    );
  }

  void _viewEntry(BuildContext context, Map<String, dynamic> entry) {
    Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (context) =>
            _EntryPage(entry: entry, onSave: onSave, onDelete: onDelete),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final today = _dateKey(now);
    final ordered = entries.toList()
      ..sort((a, b) => _timestamp(b).compareTo(_timestamp(a)));
    final todayCount = ordered
        .where((entry) => entry['localDate'] == today)
        .length;
    final theme = Theme.of(context);
    return CustomScrollView(
      key: const PageStorageKey('diary-scroll'),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 22),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${now.year} 年 ${_shortDate(today)}・星期${_weekdays[now.weekday - 1]}',
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '今日紀錄',
                  style: theme.textTheme.headlineLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                if (todayCount == 0)
                  _EntryEditor(key: ValueKey(today), onSave: onSave)
                else
                  _TodaySummary(
                    count: todayCount,
                    onAdd: () => _addEntry(context),
                  ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
          sliver: SliverToBoxAdapter(
            child: Text(
              '日記歷程',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
        if (ordered.isEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
              child: Text(
                '寫下的日記會出現在這裡。',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
            sliver: SliverList.separated(
              itemCount: ordered.length,
              itemBuilder: (context, index) => _EntryTile(
                entry: ordered[index],
                onTap: () => _viewEntry(context, ordered[index]),
              ),
              separatorBuilder: (context, index) => const SizedBox(height: 8),
            ),
          ),
      ],
    );
  }
}

class _TodaySummary extends StatelessWidget {
  const _TodaySummary({required this.count, required this.onAdd});

  final int count;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Icon(
              Icons.check_circle_outline,
              color: theme.colorScheme.onPrimaryContainer,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                '今天已記 $count 筆',
                style: theme.textTheme.titleMedium?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                ),
              ),
            ),
            FilledButton.tonal(
              key: const ValueKey('diary-add'),
              onPressed: onAdd,
              child: const Text('新增一筆'),
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryTile extends StatelessWidget {
  const _EntryTile({required this.entry, required this.onTap});

  final Map<String, dynamic> entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final mood = _moods[(entry['mood'] as int) - 1];
    final offset = entry['localUtcOffsetMinutes'];
    final timestamp = _timestamp(entry);
    final localTime = offset is int && offset.abs() < 24 * 60
        ? timestamp.toUtc().add(Duration(minutes: offset))
        : timestamp.toLocal();
    final date = entry['localDate'] as String;
    final year = date.substring(0, 4);
    final journal = (entry['journal'] as String).trim();
    final time = MaterialLocalizations.of(context)
        .formatTimeOfDay(TimeOfDay.fromDateTime(localTime));
    final emotions = _entryEmotions(entry);
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: theme.colorScheme.surfaceContainerLow,
      child: ListTile(
        onTap: onTap,
        leading: ExcludeSemantics(
          child: Text(mood.emoji, style: const TextStyle(fontSize: 26)),
        ),
        title: Text('$year 年 ${_shortDate(date)}・$time'),
        subtitle: Text(
          journal.isNotEmpty
              ? '${mood.label}・$journal'
              : [mood.label, ...emotions].join('・'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: const Icon(Icons.chevron_right),
      ),
    );
  }
}

class _EntryPage extends StatefulWidget {
  const _EntryPage({
    required this.entry,
    required this.onSave,
    required this.onDelete,
  });

  final Map<String, dynamic> entry;
  final Future<void> Function(Map<String, dynamic>) onSave;
  final Future<void> Function(String) onDelete;

  @override
  State<_EntryPage> createState() => _EntryPageState();
}

class _EntryPageState extends State<_EntryPage> {
  late Map<String, dynamic> _entry = widget.entry;
  bool _deleting = false;

  Future<void> _edit() async {
    final updated = await Navigator.of(context).push<Map<String, dynamic>>(
      MaterialPageRoute(
        builder: (context) => _EditorPage(entry: _entry, onSave: widget.onSave),
      ),
    );
    if (mounted && updated != null) setState(() => _entry = updated);
  }

  Future<void> _delete() async {
    final confirmed = await confirmDiaryAction(
      context,
      title: '刪除這筆日記？',
      message: '刪除後無法復原。',
      action: '刪除',
      destructive: true,
    );
    if (!mounted || !confirmed) return;
    setState(() => _deleting = true);
    try {
      await widget.onDelete(_entry['id'] as String);
      if (mounted) Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() => _deleting = false);
      showDiaryMessage(context, diaryError(error, '無法刪除日記，請再試一次。'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mood = _moods[(_entry['mood'] as int) - 1];
    final date = _entry['localDate'] as String;
    final primary = _entry['primaryEmotion'] as String?;
    final intensity = _entry['intensity'] as int?;
    final trigger = _entry['trigger'] as String?;
    final energy = _entry['energy'] as int?;
    final arousal = _entry['arousal'] as int?;
    final journal = _entry['journal'] as String;
    final emotions = _entryEmotions(_entry);
    return Scaffold(
      appBar: AppBar(
        title: const Text('日記'),
        actions: [
          IconButton(
            tooltip: '編輯日記',
            onPressed: _deleting ? null : _edit,
            icon: const Icon(Icons.edit_outlined),
          ),
          IconButton(
            tooltip: '刪除日記',
            onPressed: _deleting ? null : _delete,
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          children: [
            Text(
              '${date.substring(0, 4)} 年 ${_shortDate(date)}',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(
              '${mood.emoji} ${mood.label}',
              style: theme.textTheme.headlineLarge,
            ),
            if (emotions.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final emotion in emotions) Chip(label: Text(emotion)),
                ],
              ),
            ],
            if (primary != null) ...[
              const SizedBox(height: 8),
              Text(
                '最強烈的感受　$primary${intensity == null ? '' : '・$intensity / 5'}',
              ),
            ],
            if (trigger != null) Text('情緒來源　$trigger'),
            if (energy != null) Text('身體活力　${_energies[energy - 1]}'),
            if (arousal != null) Text('情緒活躍程度　${_arousalLevels[arousal - 1]}'),
            if (journal.isNotEmpty) ...[
              const SizedBox(height: 24),
              Text('生活日記', style: theme.textTheme.titleLarge),
              const SizedBox(height: 8),
              SelectableText(journal, style: theme.textTheme.bodyLarge),
            ],
          ],
        ),
      ),
    );
  }
}

class _EditorPage extends StatelessWidget {
  const _EditorPage({this.entry, required this.onSave});

  final Map<String, dynamic>? entry;
  final Future<void> Function(Map<String, dynamic>) onSave;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(entry == null ? '新增一筆' : '編輯日記')),
      body: SafeArea(
        child: ListView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
          children: [
            _EntryEditor(
              entry: entry,
              onSave: (updated) async {
                await onSave(updated);
                if (context.mounted) Navigator.of(context).pop(updated);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _EntryEditor extends StatefulWidget {
  const _EntryEditor({super.key, this.entry, required this.onSave});

  final Map<String, dynamic>? entry;
  final Future<void> Function(Map<String, dynamic>) onSave;

  @override
  State<_EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<_EntryEditor> {
  late int? _mood = widget.entry?['mood'] as int?;
  late final Set<String> _selectedEmotions = _entryEmotions(widget.entry ?? {})
      .toSet();
  late String? _primary = widget.entry?['primaryEmotion'] as String?;
  late String? _trigger = widget.entry?['trigger'] as String?;
  late int? _intensity = widget.entry?['intensity'] as int?;
  late int? _energy = widget.entry?['energy'] as int?;
  late int? _arousal = widget.entry?['arousal'] as int?;
  late final TextEditingController _journal = TextEditingController(
    text: widget.entry?['journal'] as String?,
  );
  late bool _showDetails =
      _selectedEmotions.isNotEmpty || _energy != null || _arousal != null;
  late bool _showJournal = _journal.text.isNotEmpty;
  bool _saving = false;

  @override
  void dispose() {
    _journal.dispose();
    super.dispose();
  }

  void _setPrimary(String? value) {
    _primary = value;
    _trigger = null;
    _intensity = null;
  }

  Future<void> _save() async {
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final now = DateTime.now();
    final entry = {
      ...?widget.entry,
      'id': widget.entry?['id'] ?? now.microsecondsSinceEpoch.toString(),
      'createdAt': widget.entry?['createdAt'] ?? now.toUtc().toIso8601String(),
      'localDate': widget.entry?['localDate'] ?? _dateKey(now),
      'localUtcOffsetMinutes': widget.entry == null
          ? now.timeZoneOffset.inMinutes
          : widget.entry?['localUtcOffsetMinutes'],
      'mood': _mood,
      'emotions': _selectedEmotions.toList(),
      'primaryEmotion': _primary,
      'intensity': _intensity,
      'trigger': _trigger,
      'energy': _energy,
      'arousal': _arousal,
      'journal': _journal.text,
    };
    try {
      await widget.onSave(entry);
    } catch (error) {
      if (mounted) {
        showDiaryMessage(context, diaryError(error, '無法儲存日記，請再試一次。'));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DiaryPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.entry == null ? '今天的心情如何？' : '整體心情',
            style: theme.textTheme.titleLarge,
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final labelsNeedRoom =
                  MediaQuery.textScalerOf(context).scale(12) * 3 + 4 > 55;
              final columns = constraints.maxWidth < 240 || labelsNeedRoom
                  ? 3
                  : 5;
              final tileWidth =
                  (constraints.maxWidth - (columns - 1) * 4) / columns;
              return Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (var value = 1; value <= 5; value++)
                    SizedBox(
                      width: tileWidth,
                      child: _MoodTile(
                        key: ValueKey('diary-mood-$value'),
                        mood: _moods[value - 1],
                        selected: _mood == value,
                        onTap: _saving
                            ? null
                            : () => setState(() => _mood = value),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          _ToggleSection(
            key: const ValueKey('diary-details'),
            label: '補充情緒',
            icon: Icons.tune,
            expanded: _showDetails,
            onTap: () => setState(() => _showDetails = !_showDetails),
          ),
          if (_showDetails) _buildEmotionDetails(),
          const Divider(height: 1),
          _ToggleSection(
            label: '寫生活日記',
            icon: Icons.edit_note,
            expanded: _showJournal,
            onTap: () => setState(() => _showJournal = !_showJournal),
          ),
          if (_showJournal) ...[
            TextField(
              key: const ValueKey('diary-journal'),
              controller: _journal,
              enabled: !_saving,
              minLines: 4,
              maxLines: 10,
              keyboardType: TextInputType.multiline,
              decoration: const InputDecoration(
                border: OutlineInputBorder(),
                hintText: '有什麼想留下來的事？',
                labelText: '生活日記',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 8),
          FilledButton(
            key: const ValueKey('diary-save'),
            onPressed: _saving || _mood == null ? null : _save,
            child: Text(_saving ? '儲存中…' : '儲存日記'),
          ),
        ],
      ),
    );
  }

  Widget _buildEmotionDetails() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('有哪些感受？可複選'),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 2,
            children: [
              for (final emotion in {..._emotions, ..._selectedEmotions})
                FilterChip(
                  label: Text(emotion),
                  selected: _selectedEmotions.contains(emotion),
                  onSelected: _saving
                      ? null
                      : (selected) => setState(() {
                          if (selected) {
                            _selectedEmotions.add(emotion);
                          } else {
                            _selectedEmotions.remove(emotion);
                            if (emotion == _primary) _setPrimary(null);
                          }
                        }),
                ),
            ],
          ),
          const SizedBox(height: 10),
          if (_selectedEmotions.isNotEmpty) ...[
            _OptionalSelect<String>(
              label: '最強烈的感受',
              value: _primary,
              options: {
                for (final emotion in _selectedEmotions) emotion: emotion,
              },
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _setPrimary(value)),
            ),
            const SizedBox(height: 10),
          ],
          if (_primary != null) ...[
            _OptionalSelect<int>(
              label: '情緒強度',
              value: _intensity,
              options: _scale(_intensities),
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _intensity = value),
            ),
            const SizedBox(height: 10),
            _OptionalSelect<String>(
              label: '情緒來源',
              value: _trigger,
              options: {
                for (final source in {..._triggers, ?_trigger}) source: source,
              },
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _trigger = value),
            ),
            const SizedBox(height: 10),
          ],
          _OptionalSelect<int>(
            label: '身體活力',
            value: _energy,
            options: _scale(_energies),
            onChanged: _saving
                ? null
                : (value) => setState(() => _energy = value),
          ),
          const SizedBox(height: 10),
          _OptionalSelect<int>(
            label: '情緒活躍程度',
            value: _arousal,
            options: _scale(_arousalLevels),
            onChanged: _saving
                ? null
                : (value) => setState(() => _arousal = value),
          ),
        ],
      ),
    );
  }

  Map<int, String> _scale(List<String> names) => {
    for (var i = 0; i < names.length; i++) i + 1: '${i + 1}・${names[i]}',
  };
}

class _MoodTile extends StatelessWidget {
  const _MoodTile({
    super.key,
    required this.mood,
    required this.selected,
    required this.onTap,
  });

  final ({String emoji, String label}) mood;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: BorderSide(
        color: selected ? colors.primary : colors.outlineVariant,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      label: mood.label,
      child: Material(
        color: selected ? colors.primaryContainer : colors.surface,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: ExcludeSemantics(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 2),
              child: Column(
                children: [
                  Text(mood.emoji, style: const TextStyle(fontSize: 25)),
                  const SizedBox(height: 4),
                  Text(
                    mood.label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                      color: selected
                          ? colors.onPrimaryContainer
                          : colors.onSurface,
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

class _ToggleSection extends StatelessWidget {
  const _ToggleSection({
    super.key,
    required this.label,
    required this.icon,
    required this.expanded,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool expanded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    expanded: expanded,
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 2),
      visualDensity: VisualDensity.compact,
      onTap: onTap,
      leading: Icon(icon),
      title: Text(label),
      trailing: Icon(expanded ? Icons.expand_less : Icons.expand_more),
    ),
  );
}

class _OptionalSelect<T> extends StatelessWidget {
  const _OptionalSelect({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
  });

  final String label;
  final T? value;
  final Map<T, String> options;
  final ValueChanged<T?>? onChanged;

  @override
  Widget build(BuildContext context) => InputDecorator(
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
      contentPadding: const EdgeInsets.symmetric(horizontal: 12),
    ),
    child: DropdownButtonHideUnderline(
      child: DropdownButton<T>(
        value: value,
        hint: const Text('略過'),
        isExpanded: true,
        items: [
          const DropdownMenuItem(child: Text('略過')),
          for (final option in options.entries)
            DropdownMenuItem(value: option.key, child: Text(option.value)),
        ],
        onChanged: onChanged,
      ),
    ),
  );
}
