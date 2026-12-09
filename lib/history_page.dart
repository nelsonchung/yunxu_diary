import 'package:material_ui/material_ui.dart';

import 'diary_data.dart';
import 'diary_ui.dart';
import 'growth_page.dart';

class HistoryPage extends StatelessWidget {
  const HistoryPage({
    super.key,
    required this.data,
    required this.onReport,
    required this.onTrack,
  });

  final DiaryData data;
  final ValueChanged<Record> onReport;
  final void Function(Record report, int index) onTrack;

  @override
  Widget build(BuildContext context) {
    final reports = data.reports.toList()
      ..sort(
        (a, b) =>
            (b['createdAt'] as String).compareTo(a['createdAt'] as String),
      );
    final ongoing = <(Record, int)>[];
    for (final report in reports) {
      final suggestions = report['suggestions'] as List;
      for (var index = 0; index < suggestions.length; index++) {
        final latest = suggestionUpdates(
          data.updates,
          report['id'] as String,
          index,
        ).firstOrNull;
        if (latest?['status'] == 'active') ongoing.add((report, index));
      }
    }
    return ListView(
      key: const PageStorageKey('history'),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        if (ongoing.isNotEmpty)
          DiarySection(
            title: '進行中的建議',
            child: DiaryPanel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (report, index) in ongoing)
                    ListTile(
                      title: Text(
                        (report['suggestions'] as List)[index] as String,
                      ),
                      subtitle: Text(report['title'] as String),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => onTrack(report, index),
                    ),
                ],
              ),
            ),
          ),
        DiarySection(
          title: '歷次報告',
          child: DiaryPanel(
            padding: reports.isEmpty
                ? const EdgeInsets.all(16)
                : EdgeInsets.zero,
            child: reports.isEmpty
                ? const Text('完成 AI 分析後，報告會保存在這裡。')
                : Column(
                    children: [
                      for (final report in reports)
                        ListTile(
                          leading: const Icon(Icons.description_outlined),
                          title: Text(report['title'] as String),
                          subtitle: Text(
                            '${displayTimestamp(report['createdAt'] as String)} · ${report['period']}',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => onReport(report),
                        ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

class ReportPage extends StatelessWidget {
  const ReportPage({
    super.key,
    required this.report,
    required this.data,
    required this.onTrack,
    required this.onDelete,
  });

  final Record report;
  final DiaryData data;
  final ValueChanged<int> onTrack;
  final Future<void> Function() onDelete;

  Future<void> _delete(BuildContext context) async {
    final approved = await confirmDiaryAction(
      context,
      title: '刪除分析報告？',
      message: '這份報告和相關的建議執行紀錄會一併刪除。',
      action: '刪除報告',
      destructive: true,
    );
    if (!approved || !context.mounted) return;
    try {
      await onDelete();
      if (context.mounted) Navigator.pop(context);
    } catch (error) {
      if (context.mounted) {
        showDiaryMessage(context, diaryError(error, '無法刪除報告。'));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final observations = (report['observations'] as List).cast<Record>();
    final suggestions = (report['suggestions'] as List).cast<String>();
    final entryIds = (report['entryIds'] as List).cast<String>().toSet();
    final sources = {
      for (final entry in data.entries)
        if (entryIds.contains(entry['id'])) entry['id'] as String: entry,
    };
    return Scaffold(
      appBar: AppBar(
        title: const Text('分析報告'),
        actions: [
          IconButton(
            tooltip: '刪除報告',
            icon: const Icon(Icons.delete_outline),
            onPressed: () => _delete(context),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
        children: [
          Text(
            report['title'] as String,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text('${report['from']} ～ ${report['to']} · ${report['period']}'),
          Text('分析於 ${displayTimestamp(report['createdAt'] as String)}'),
          const SizedBox(height: 24),
          StatsPanel(stats: report['stats'] as Record),
          DiarySection(
            title: '趨勢解讀',
            child: DiaryPanel(child: Text(report['trend'] as String)),
          ),
          if (observations.isNotEmpty)
            DiarySection(
              title: '日記中的觀察',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final item in observations)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: DiaryPanel(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(item['text'] as String),
                            if ((item['entryIds'] as List).isNotEmpty) ...[
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                children: [
                                  for (final id in item['entryIds'] as List)
                                    if (sources[id] case final entry?)
                                      ActionChip(
                                        avatar: const Icon(
                                          Icons.book_outlined,
                                          size: 15,
                                        ),
                                        label: Text(
                                          entry['localDate'] as String,
                                        ),
                                        onPressed: () =>
                                            _showSource(context, entry),
                                      )
                                    else
                                      const Chip(label: Text('來源已刪除')),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if ((report['inferences'] as List).isNotEmpty)
            DiarySection(
              title: 'AI 推測',
              child: DiaryPanel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final inference in report['inferences'] as List)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(inference as String),
                      ),
                  ],
                ),
              ),
            ),
          DiarySection(
            title: '成長建議',
            child: DiaryPanel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  for (final (index, suggestion) in suggestions.indexed)
                    ListTile(
                      title: Text(suggestion),
                      subtitle: Text(
                        suggestionStatuses[suggestionUpdates(
                              data.updates,
                              report['id'] as String,
                              index,
                            ).firstOrNull?['status']] ??
                            '尚未開始',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => onTrack(index),
                    ),
                ],
              ),
            ),
          ),
          Text(
            '模型 ${report['model']} · 提示詞 ${report['promptVersion']}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('原始 AI 回覆'),
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: SelectableText(report['rawText'] as String),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showSource(BuildContext context, Record entry) {
    final journal = entry['journal'] as String;
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(entry['localDate'] as String),
        content: SelectableText(
          '目前儲存的紀錄\n\n心情 ${entry['mood']}／5'
          '${journal.trim().isEmpty ? '' : '\n\n$journal'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('關閉'),
          ),
        ],
      ),
    );
  }
}

class TrackingPage extends StatefulWidget {
  const TrackingPage({
    super.key,
    required this.report,
    required this.index,
    required this.updates,
    required this.onSave,
  });

  final Record report;
  final int index;
  final List<Record> updates;
  final Future<void> Function(Record) onSave;

  @override
  State<TrackingPage> createState() => _TrackingPageState();
}

class _TrackingPageState extends State<TrackingPage> {
  final _note = TextEditingController();
  late String _status =
      widget.updates.firstOrNull?['status'] as String? ?? 'new';
  bool _saving = false;

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    final changed = _status != (widget.updates.firstOrNull?['status'] ?? 'new');
    final note = _note.text;
    if (!changed && note.trim().isEmpty) {
      showDiaryMessage(context, '請更新狀態或填寫心得。');
      return;
    }
    setState(() => _saving = true);
    try {
      final now = DateTime.now().toUtc();
      await widget.onSave({
        'id': now.microsecondsSinceEpoch.toString(),
        'reportId': widget.report['id'],
        'suggestionIndex': widget.index,
        'status': _status,
        'note': note,
        'createdAt': now.toIso8601String(),
      });
      if (mounted) {
        _note.clear();
        FocusScope.of(context).unfocus();
        showDiaryMessage(context, '已儲存執行紀錄');
      }
    } catch (error) {
      if (mounted) showDiaryMessage(context, diaryError(error, '無法儲存執行紀錄。'));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final suggestion =
        (widget.report['suggestions'] as List)[widget.index] as String;
    return Scaffold(
      appBar: AppBar(title: const Text('建議執行追蹤')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        children: [
          Text(suggestion, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text('來源 ${widget.report['title']}'),
          const SizedBox(height: 24),
          DiarySection(
            title: '執行狀態',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final item in suggestionStatuses.entries)
                  ChoiceChip(
                    selected: _status == item.key,
                    label: Text(item.value),
                    onSelected: _saving
                        ? null
                        : (_) => setState(() => _status = item.key),
                  ),
              ],
            ),
          ),
          TextField(
            controller: _note,
            enabled: !_saving,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: '實踐心得（選填）'),
            minLines: 3,
            maxLines: 8,
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: const Text('儲存進度'),
          ),
          const SizedBox(height: 24),
          DiarySection(
            title: '執行歷程',
            child: DiaryPanel(
              child: widget.updates.isEmpty
                  ? const Text('尚無執行紀錄。')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final update in widget.updates)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 14),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${suggestionStatuses[update['status']]} · ${displayTimestamp(update['createdAt'] as String)}',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                if ((update['note'] as String).isNotEmpty)
                                  Text(update['note'] as String),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
