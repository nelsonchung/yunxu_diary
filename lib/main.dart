import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'analysis.dart';
import 'diary_data.dart';
import 'diary_page.dart';
import 'diary_ui.dart';
import 'growth_page.dart';
import 'history_page.dart';
import 'settings_page.dart';

void main() => runApp(const DiaryApp());

class DiaryApp extends StatefulWidget {
  const DiaryApp({
    super.key,
    this.platform = const DiaryPlatform(),
    this.analyze = analyzeDiary,
  });

  final DiaryPlatform platform;
  final Future<AnalysisResult> Function({
    required String apiKey,
    required String mode,
    required List<Record> entries,
    Record profile,
  })
  analyze;

  @override
  State<DiaryApp> createState() => _DiaryAppState();
}

class _DiaryAppState extends State<DiaryApp> with WidgetsBindingObserver {
  final _navigator = GlobalKey<NavigatorState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  final _data = ValueNotifier<DiaryData?>(null);
  bool _hasKey = false;
  bool _locked = false;
  bool _authenticating = false;
  bool _loading = false;
  bool _analysisRunning = false;
  String? _loadError;
  String? _authError;
  int _tab = 0;
  int _dataRevision = 0;
  Future<void> _reminderQueue = Future.value();

  DiaryPlatform get _platform => widget.platform;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _data.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _data.value != null) {
      setState(() {});
      unawaited(_syncReminders());
    }
    if (_data.value?.settings['appLock'] == true &&
        (state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused)) {
      setState(() => _locked = true);
    }
  }

  Future<void> _load() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final data = await _platform.load();
      final key = await _platform.getApiKey();
      if (!mounted) return;
      setState(() {
        _locked = data.settings['appLock'] == true;
        _hasKey = key?.isNotEmpty == true;
        _data.value = data;
      });
      unawaited(_syncReminders());
    } catch (error) {
      if (mounted) setState(() => _loadError = diaryError(error, '無法開啟本機日記。'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _message(String message) {
    _messenger.currentState?.showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _unlock() async {
    if (_authenticating) return;
    setState(() {
      _authenticating = true;
      _authError = null;
    });
    try {
      final ok = await _platform.authenticate();
      if (ok && mounted) setState(() => _locked = false);
    } catch (error) {
      if (mounted) setState(() => _authError = diaryError(error, '無法完成身分驗證。'));
    } finally {
      if (mounted) setState(() => _authenticating = false);
    }
  }

  List<Record> _upsert(List<Record> list, Record item) => [
    item,
    ...list.where((value) => value['id'] != item['id']),
  ];

  Future<void> _saveEntry(Record entry) async {
    await _platform.saveEntry(entry);
    if (!mounted) return;
    final data = _data.value!;
    _data.value = data.copyWith(entries: _upsert(data.entries, entry));
  }

  Future<void> _deleteEntry(String id) async {
    await _platform.deleteEntry(id);
    if (!mounted) return;
    final data = _data.value!;
    _data.value = data.copyWith(
      entries: data.entries.where((row) => row['id'] != id).toList(),
    );
  }

  Future<void> _saveUpdate(Record update) async {
    await _platform.saveUpdate(update);
    if (!mounted) return;
    final data = _data.value!;
    _data.value = data.copyWith(updates: _upsert(data.updates, update));
    await _syncReminders(alert: true);
  }

  Future<void> _deleteReport(String id) async {
    await _platform.deleteReport(id);
    if (!mounted) return;
    final data = _data.value!;
    _data.value = data.copyWith(
      reports: data.reports.where((item) => item['id'] != id).toList(),
      updates: data.updates.where((item) => item['reportId'] != id).toList(),
    );
    await _syncReminders(alert: true);
  }

  Future<void> _setApiKey(String key) async {
    await _platform.setApiKey(key);
    if (mounted) setState(() => _hasKey = key.isNotEmpty);
  }

  Future<void> _saveSettings(Record settings) async {
    await _platform.saveSettings(settings);
    if (!mounted) return;
    final previous = _data.value!.settings;
    _data.value = _data.value!.copyWith(settings: settings);
    if ([
      'diaryEnabled',
      'diaryTime',
      'actionsEnabled',
      'actionsTime',
    ].any((key) => previous[key] != settings[key])) {
      await _syncReminders(alert: true);
    }
  }

  Future<void> _syncReminders({bool alert = false}) {
    _reminderQueue = _reminderQueue.then((_) async {
      final data = _data.value;
      if (!mounted || data == null) return;
      final settings = data.settings;
      final diary = settings['diaryEnabled'] == true
          ? readReminderTime(settings, 'diaryTime', diaryReminderDefault)
          : null;
      final actions =
          settings['actionsEnabled'] == true && hasActiveSuggestions(data)
          ? readReminderTime(settings, 'actionsTime', actionsReminderDefault)
          : null;
      try {
        final allowed = await _platform.setReminders(
          diary: diary,
          actions: actions,
        );
        if (!allowed && alert && (diary != null || actions != null)) {
          _message('請在 iPhone「設定」中允許成長日記通知。');
        }
      } catch (error) {
        if (alert) _message(diaryError(error, '無法設定每日提醒。'));
      }
    });
    return _reminderQueue;
  }

  Future<void> _replace(DiaryData restored) async {
    if (_analysisRunning) throw const DiaryOperationFailure('請等待目前的分析結束。');
    if (restored.settings['appLock'] == true &&
        !await _platform.authenticate()) {
      throw const DiaryOperationFailure('請先完成身分驗證，再還原含 App 解鎖保護的備份。');
    }
    await _platform.replaceData(restored);
    if (!mounted) return;
    setState(() {
      _dataRevision++;
      _data.value = restored;
    });
    await _syncReminders(alert: true);
  }

  Future<void> _wipe() async {
    if (_analysisRunning) throw const DiaryOperationFailure('請等待目前的分析結束。');
    await _platform.wipe();
    if (!mounted) return;
    setState(() {
      _hasKey = false;
      _locked = false;
      _dataRevision++;
      _data.value = DiaryData();
    });
  }

  Future<Record> _analyze(
    List<Record> entries, {
    required String period,
    required String from,
    required String to,
    required Record profile,
  }) async {
    if (_analysisRunning) throw const DiaryOperationFailure('已有分析正在進行。');
    setState(() => _analysisRunning = true);
    try {
      final key = await _platform.getApiKey();
      if (key == null || key.isEmpty) {
        throw const DiaryOperationFailure('請先在設定中填入 OpenAI API Key。');
      }
      final settings = _data.value!.settings;
      final result = await widget.analyze(
        apiKey: key,
        mode: settings['mode'] as String? ?? 'auto',
        entries: entries,
        profile: profile,
      );
      final now = DateTime.now().toUtc();
      final report = {
        ...result.toJson(),
        'id': now.microsecondsSinceEpoch.toString(),
        'createdAt': now.toIso8601String(),
        'period': period,
        'from': from,
        'to': to,
        'entryIds': entries.map((entry) => entry['id']).toList(),
        'stats': DiaryStats.fromEntries(entries).toJson(),
      };
      await _platform.saveReport(report);
      if (mounted) {
        final data = _data.value!;
        _data.value = data.copyWith(reports: _upsert(data.reports, report));
      }
      return report;
    } finally {
      if (mounted) setState(() => _analysisRunning = false);
    }
  }

  void _openReport(Record report) {
    final id = report['id'] as String;
    _navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (context) => ValueListenableBuilder(
          valueListenable: _data,
          builder: (context, data, _) => ReportPage(
            report: report,
            data: data!,
            onTrack: (index) => _openTracking(report, index),
            onDelete: () => _deleteReport(id),
          ),
        ),
      ),
    );
  }

  void _openTracking(Record report, int index) {
    _navigator.currentState!.push(
      MaterialPageRoute<void>(
        builder: (context) => ValueListenableBuilder(
          valueListenable: _data,
          builder: (context, data, _) => TrackingPage(
            report: report,
            index: index,
            updates: suggestionUpdates(
              data!.updates,
              report['id'] as String,
              index,
            ),
            onSave: _saveUpdate,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xff222d26);
    const paper = Color(0xfff5f3eb);
    const surface = Color(0xfffffdf7);
    const green = Color(0xff315c48);
    final colors = ColorScheme.fromSeed(seedColor: green).copyWith(
      primary: green,
      onPrimary: Colors.white,
      primaryContainer: const Color(0xffd4e8d6),
      onPrimaryContainer: const Color(0xff193828),
      surface: surface,
      onSurface: ink,
      onSurfaceVariant: const Color(0xff525c53),
      outlineVariant: const Color(0xffddded3),
    );
    final base = ThemeData(colorScheme: colors, useMaterial3: true);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      navigatorKey: _navigator,
      scaffoldMessengerKey: _messenger,
      title: '成長日記',
      theme: base.copyWith(
        scaffoldBackgroundColor: paper,
        textTheme: base.textTheme.copyWith(
          headlineMedium: base.textTheme.headlineMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          headlineSmall: base.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          titleMedium: base.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          titleLarge: base.textTheme.titleLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        appBarTheme: AppBarTheme(
          backgroundColor: paper,
          foregroundColor: ink,
          scrolledUnderElevation: 0,
          centerTitle: false,
          titleTextStyle: base.textTheme.titleLarge?.copyWith(
            color: ink,
            fontWeight: FontWeight.w700,
          ),
        ),
        navigationBarTheme: const NavigationBarThemeData(
          backgroundColor: surface,
          indicatorColor: Color(0xffd4e8d6),
          height: 62,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(minimumSize: const Size(56, 48)),
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: surface,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
      builder: (context, content) {
        return Stack(
          fit: StackFit.expand,
          children: [
            Offstage(
              offstage: _locked,
              child: ExcludeFocus(excluding: _locked, child: content!),
            ),
            if (_locked)
              Material(
                color: paper,
                child: SafeArea(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.lock_outline,
                            size: 40,
                            color: green,
                          ),
                          const SizedBox(height: 16),
                          Text(
                            '成長日記已鎖定',
                            style: Theme.of(context).textTheme.headlineSmall,
                          ),
                          if (_authError case final error?) ...[
                            const SizedBox(height: 12),
                            Text(error, textAlign: TextAlign.center),
                          ],
                          const SizedBox(height: 20),
                          FilledButton(
                            onPressed: _authenticating ? null : _unlock,
                            child: Text(_authenticating ? '驗證中…' : '解鎖'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
      home: ValueListenableBuilder(
        valueListenable: _data,
        builder: (context, data, _) {
          if (data == null) {
            return Scaffold(
              appBar: AppBar(title: const Text('成長日記')),
              body: Center(
                child: _loadError == null
                    ? const CircularProgressIndicator()
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(_loadError!, textAlign: TextAlign.center),
                            const SizedBox(height: 12),
                            FilledButton(
                              onPressed: _loading ? null : _load,
                              child: const Text('重試'),
                            ),
                          ],
                        ),
                      ),
              ),
            );
          }
          const titles = ['成長日記', 'AI 成長分析', '分析歷史', '設定'];
          return Scaffold(
            appBar: AppBar(title: Text(titles[_tab])),
            body: SafeArea(
              top: false,
              bottom: false,
              child: IndexedStack(
                key: ValueKey(_dataRevision),
                index: _tab,
                children: [
                  DiaryPage(
                    entries: data.entries,
                    onSave: _saveEntry,
                    onDelete: _deleteEntry,
                  ),
                  GrowthPage(
                    data: data,
                    hasApiKey: _hasKey,
                    running: _analysisRunning,
                    onSettings: () => setState(() => _tab = 3),
                    onAnalyze: _analyze,
                    onReport: (report) {
                      if (_tab == 1 && !_locked) {
                        _openReport(report);
                      } else {
                        _message('AI 分析報告已儲存');
                      }
                    },
                  ),
                  HistoryPage(
                    data: data,
                    onReport: _openReport,
                    onTrack: _openTracking,
                  ),
                  SettingsPage(
                    data: data,
                    platform: _platform,
                    hasApiKey: _hasKey,
                    analysisRunning: _analysisRunning,
                    onSettings: _saveSettings,
                    onApiKey: _setApiKey,
                    onReplace: _replace,
                    onWipe: _wipe,
                  ),
                ],
              ),
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: _tab,
              onDestinationSelected: (value) => setState(() => _tab = value),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.book_outlined),
                  label: '日記',
                ),
                NavigationDestination(
                  icon: Icon(Icons.auto_awesome_outlined),
                  label: 'AI 分析',
                ),
                NavigationDestination(icon: Icon(Icons.history), label: '分析歷史'),
                NavigationDestination(
                  icon: Icon(Icons.settings_outlined),
                  label: '設定',
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
