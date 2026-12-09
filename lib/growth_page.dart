import 'dart:convert';
import "dart:ui" show PointMode;

import 'package:material_ui/material_ui.dart';

import 'analysis.dart';
import 'diary_data.dart';
import 'diary_ui.dart';

const periodLabels = {
  AnalysisPeriod.week: '近一週',
  AnalysisPeriod.month: '近一個月',
  AnalysisPeriod.year: '近一年',
  AnalysisPeriod.all: '全部紀錄',
  AnalysisPeriod.custom: '自訂日期',
};

typedef RequestAnalysis = Future<Record> Function(
  List<Record> entries, {
  required String period,
  required String from,
  required String to,
  required Record profile,
});

class GrowthPage extends StatefulWidget {
  const GrowthPage({
    super.key,
    required this.data,
    required this.hasApiKey,
    required this.running,
    required this.onSettings,
    required this.onAnalyze,
    required this.onReport,
  });

  final DiaryData data;
  final bool hasApiKey;
  final bool running;
  final VoidCallback onSettings;
  final RequestAnalysis onAnalyze;
  final ValueChanged<Record> onReport;

  @override
  State<GrowthPage> createState() => _GrowthPageState();
}

class _GrowthPageState extends State<GrowthPage> {
  AnalysisPeriod _period = AnalysisPeriod.month;
  DateTime? _first;
  DateTime? _last;
  bool _includeJournal = true;
  bool _includeProfile = false;
  String? _error;

  Future<void> _selectDate({required bool first}) async {
    final now = DateTime.now();
    final result = await showDatePicker(
      context: context,
      initialDate: first ? _first ?? now : _last ?? now,
      firstDate: DateTime(1900),
      lastDate: now,
      helpText: first ? '選擇開始日期' : '選擇結束日期',
      cancelText: '取消',
      confirmText: '確定',
    );
    if (result == null || !mounted) return;
    setState(() {
      if (first) {
        _first = result;
        if (_last != null && result.isAfter(_last!)) _last = null;
      } else {
        _last = result;
        if (_first != null && result.isBefore(_first!)) _first = null;
      }
    });
  }

  Record _profile(String from, String to) {
    final settings = widget.data.settings;
    if (!_includeProfile || settings['allowProfile'] != true) return {};
    final birthday = parseDiaryDate(settings['birthday'] as String? ?? '');
    int? age(String date) {
      final day = parseDiaryDate(date);
      if (day == null || birthday == null || day.isBefore(birthday)) {
        return null;
      }
      final beforeBirthday =
          day.month < birthday.month ||
          (day.month == birthday.month && day.day < birthday.day);
      return day.year - birthday.year - (beforeBirthday ? 1 : 0);
    }

    return {
      'ageAtStart': ?age(from),
      'ageAtEnd': ?age(to),
      if (settings['gender'] case final String gender) 'gender': gender,
    };
  }

  Future<void> _previewAndAnalyze(
    List<Record> entries,
    String from,
    String to,
  ) async {
    final included = [
      for (final entry in entries)
        {
          for (final key in [
            'id',
            'localDate',
            'createdAt',
            'mood',
            'emotions',
            'primaryEmotion',
            'intensity',
            'trigger',
            'energy',
            'arousal',
            if (_includeJournal) 'journal',
          ])
            if (entry[key] != null) key: entry[key],
        },
    ];
    final profile = _profile(from, to);
    final approved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: const Text('確認傳送給 OpenAI'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$from ～ $to\n${entries.length} 筆紀錄'),
            const SizedBox(height: 12),
            Text(
              [
                '包含日期、心情和選填的情緒資料',
                if (_includeJournal) '日記原文',
                if (profile.isNotEmpty) '選定的年齡與性別',
              ].join('、'),
            ),
            const SizedBox(height: 12),
            const Text('OpenAI 會處理所選資料。較長的期間可能分批分析，費用由你的 OpenAI API 帳戶負擔。'),
            TextButton.icon(
              icon: const Icon(Icons.preview_outlined),
              label: const Text('預覽選取的資料'),
              onPressed: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const Text('選取資料'),
                  scrollable: true,
                  content: SelectableText(
                    const JsonEncoder.withIndent('  ').convert({
                      '日記': included,
                      if (profile.isNotEmpty) '個人背景': profile,
                    }),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('關閉'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('同意並分析'),
          ),
        ],
      ),
    );
    if (approved != true || !mounted) return;
    setState(() => _error = null);
    try {
      final report = await widget.onAnalyze(
        included,
        period: periodLabels[_period]!,
        from: from,
        to: to,
        profile: profile,
      );
      if (mounted) widget.onReport(report);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error is AnalysisFailure
            ? error.message
            : diaryError(error, '分析未完成，請稍後再試。');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final custom = _period == AnalysisPeriod.custom;
    final dateReady = !custom || (_first != null && _last != null);
    final entries = dateReady
        ? filterDiaryEntries(
            widget.data.entries,
            _period,
            start: _first,
            end: _last,
          )
        : <Record>[];
    final stats = DiaryStats.fromEntries(entries);
    final observedDates = stats.moodByDate.keys.toList()..sort();
    final bounds = analysisPeriodBounds(_period, start: _first, end: _last);
    final from = bounds.start == null
        ? observedDates.firstOrNull
        : diaryDateKey(bounds.start!);
    final to = bounds.end == null
        ? observedDates.lastOrNull
        : diaryDateKey(bounds.end!);
    final settings = widget.data.settings;
    final profileEnabled =
        settings['allowProfile'] == true &&
        (settings['birthday'] != null || settings['gender'] != null);
    final disabled = widget.running;
    return ListView(
      key: const PageStorageKey('growth'),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        DiarySection(
          title: '回顧期間',
          child: DiaryPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    for (final period in AnalysisPeriod.values)
                      ChoiceChip(
                        label: Text(periodLabels[period]!),
                        selected: _period == period,
                        onSelected: disabled
                            ? null
                            : (_) => setState(() {
                                _period = period;
                                _error = null;
                              }),
                      ),
                  ],
                ),
                if (custom) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton(
                        onPressed: disabled
                            ? null
                            : () => _selectDate(first: true),
                        child: Text(
                          _first == null ? '開始日期' : diaryDateKey(_first!),
                        ),
                      ),
                      OutlinedButton(
                        onPressed: disabled
                            ? null
                            : () => _selectDate(first: false),
                        child: Text(
                          _last == null ? '結束日期' : diaryDateKey(_last!),
                        ),
                      ),
                    ],
                  ),
                ],
                if (from != null && to != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    '$from ～ $to',
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ],
              ],
            ),
          ),
        ),
        if (entries.isNotEmpty)
          StatsPanel(stats: stats.toJson())
        else
          Padding(
            padding: const EdgeInsets.only(bottom: 24),
            child: DiaryPanel(
              child: Text(dateReady ? '這段期間還沒有日記。' : '請選擇開始與結束日期。'),
            ),
          ),
        if (entries.isNotEmpty)
          DiarySection(
            title: '傳送選項',
            child: DiaryPanel(
              padding: EdgeInsets.zero,
              child: Column(
                children: [
                  CheckboxListTile(
                    title: const Text('包含日記原文'),
                    value: _includeJournal,
                    onChanged: disabled
                        ? null
                        : (value) => setState(() => _includeJournal = value!),
                  ),
                  if (profileEnabled)
                    CheckboxListTile(
                      title: const Text('包含年齡與性別'),
                      value: _includeProfile,
                      onChanged: disabled
                          ? null
                          : (value) => setState(() => _includeProfile = value!),
                    ),
                ],
              ),
            ),
          ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
              semanticsLabel: '分析未完成。$error',
            ),
          ),
        if (!widget.hasApiKey)
          OutlinedButton.icon(
            onPressed: widget.onSettings,
            icon: const Icon(Icons.key_outlined),
            label: const Text('前往設定 OpenAI API Key'),
          )
        else
          FilledButton.icon(
            onPressed: disabled || entries.isEmpty || from == null || to == null
                ? null
                : () => _previewAndAnalyze(entries, from, to),
            icon: disabled
                ? const SizedBox.square(
                    dimension: 17,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.auto_awesome_outlined),
            label: Text(disabled ? '分析中…' : '預覽並確認分析'),
          ),
      ],
    );
  }
}

class StatsPanel extends StatelessWidget {
  const StatsPanel({super.key, required this.stats});

  final Record stats;

  @override
  Widget build(BuildContext context) {
    final dates =
        (stats['moodByDate'] as Map).cast<String, num>().entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key));
    final moods = dates.map((date) => date.value.toDouble()).toList();
    final average = stats['averageMood'] as num?;
    final theme = Theme.of(context);
    return DiarySection(
      title: '整體心情趨勢',
      child: DiaryPanel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${stats['entryCount']} 筆紀錄 · ${stats['days']} 天',
              style: theme.textTheme.bodyMedium,
            ),
            if (average != null)
              Text(
                '平均 ${average.toStringAsFixed(1)}／5',
                style: theme.textTheme.titleLarge,
              ),
            if (moods.isNotEmpty) ...[
              const SizedBox(height: 12),
              SizedBox(
                height: 120,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Padding(
                      padding: EdgeInsets.only(right: 8),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [Text('5'), Text('3'), Text('1')],
                      ),
                    ),
                    Expanded(
                      child: Semantics(
                        label:
                            '每日平均心情趨勢，從 ${moods.first.toStringAsFixed(1)} 分到 ${moods.last.toStringAsFixed(1)} 分。',
                        image: true,
                        child: CustomPaint(
                          painter: _MoodChart(
                            dates,
                            theme.colorScheme.primary,
                            theme.colorScheme.outlineVariant,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(dates.first.key),
                  if (dates.length > 1) Text(dates.last.key),
                ],
              ),
              const SizedBox(height: 14),
            ],
            _frequencies(context, '常見情緒', stats['emotionCounts'] as Map),
            _frequencies(context, '常見來源', stats['sourceCounts'] as Map),
          ],
        ),
      ),
    );
  }

  Widget _frequencies(BuildContext context, String title, Map counts) {
    final sorted = counts.entries.toList()
      ..sort((a, b) => (b.value as num).compareTo(a.value as num));
    if (sorted.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        '$title  ${sorted.take(4).map((row) => '${row.key} ${row.value}').join('、')}',
      ),
    );
  }
}

class _MoodChart extends CustomPainter {
  const _MoodChart(this.dates, this.ink, this.grid);

  final List<MapEntry<String, num>> dates;
  final Color ink;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    const inset = 8.0;
    final width = size.width - inset * 2;
    final height = size.height - inset * 2;
    for (var line = 0; line < 3; line++) {
      final y = inset + height * line / 2;
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y),
        Paint()..color = grid,
      );
    }

    final times = dates
        .map((item) => DateTime.parse('${item.key}T00:00:00Z'))
        .toList();
    final span = times.last.difference(times.first).inDays;
    final points = [
      for (var i = 0; i < dates.length; i++)
        Offset(
          span == 0
              ? size.width / 2
              : inset + width * times[i].difference(times.first).inDays / span,
          inset + height * (5 - dates[i].value) / 4,
        ),
    ];
    canvas.drawPoints(
      PointMode.polygon,
      points,
      Paint()
        ..color = ink
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round,
    );
    if (points.length <= 31) {
      for (final point in points) {
        canvas.drawCircle(point, 3, Paint()..color = ink);
      }
    }
  }

  @override
  bool shouldRepaint(_MoodChart oldDelegate) =>
      dates != oldDelegate.dates ||
      ink != oldDelegate.ink ||
      grid != oldDelegate.grid;
}
