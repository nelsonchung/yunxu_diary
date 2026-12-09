import 'dart:convert';

import 'package:flutter/services.dart';

typedef Record = Map<String, dynamic>;

class DiaryData {
  DiaryData({
    this.entries = const [],
    this.reports = const [],
    this.updates = const [],
    this.settings = const {},
  });

  factory DiaryData.fromNative(Map<Object?, Object?> value) {
    List<Record> readList(String key) => (value[key] as List<Object?>? ?? [])
        .map((item) => jsonDecode(item as String) as Record)
        .toList();
    final settings = value['settings'] as String?;
    return DiaryData(
      entries: readList('entries'),
      reports: readList('reports'),
      updates: readList('updates'),
      settings: settings == null ? {} : jsonDecode(settings) as Record,
    );
  }

  factory DiaryData.fromBackup(String text) {
    final json = jsonDecode(text);
    if (json is! Record || json['schemaVersion'] != 1) {
      throw const FormatException('不支援此備份格式。');
    }

    List<Record> readList(String key, bool Function(Record) valid) {
      final value = json[key];
      if (value is! List) throw const FormatException();
      final ids = <String>{};
      return value.map((item) {
        if (item is! Record ||
            item['id'] is! String ||
            (item['id'] as String).isEmpty ||
            !ids.add(item['id'] as String) ||
            !valid(item)) {
          throw const FormatException();
        }
        return item;
      }).toList();
    }

    final entries = readList('entries', (item) {
      final emotions = item['emotions'];
      final primary = item['primaryEmotion'];
      final mood = item['mood'];
      return parseDiaryDate(item['localDate']?.toString() ?? '') != null &&
          _validTimestamp(item['createdAt']) &&
          mood is int &&
          mood >= 1 &&
          mood <= 5 &&
          emotions is List &&
          emotions.every((emotion) => emotion is String) &&
          (primary == null || emotions.contains(primary)) &&
          item['journal'] is String &&
          (item['trigger'] == null || item['trigger'] is String) &&
          ['intensity', 'energy', 'arousal'].every((key) {
            final value = item[key];
            return value == null || (value is int && value >= 1 && value <= 5);
          });
    });
    final reports = readList('reports', _validReport);
    final reportsById = {for (final report in reports) report['id']: report};
    final updates = readList('updates', (item) {
      final report = reportsById[item['reportId']];
      final index = item['suggestionIndex'];
      return report != null &&
          index is int &&
          index >= 0 &&
          index < (report['suggestions'] as List).length &&
          suggestionStatuses.containsKey(item['status']) &&
          item['note'] is String &&
          _validTimestamp(item['createdAt']);
    });
    final settings = json['settings'];
    if (settings is! Record ||
        [
          'allowProfile',
          'appLock',
          'diaryEnabled',
          'actionsEnabled',
        ].any((key) => settings[key] != null && settings[key] is! bool) ||
        ['diaryTime', 'actionsTime'].any((key) {
          final time = settings[key];
          return time != null && (time is! int || time < 0 || time >= 1440);
        }) ||
        (settings['gender'] != null && settings['gender'] is! String) ||
        (settings['birthday'] != null &&
            (settings['birthday'] is! String ||
                parseDiaryDate(settings['birthday'] as String) == null)) ||
        (settings['mode'] != null &&
            !['auto', 'economy', 'advanced'].contains(settings['mode']))) {
      throw const FormatException();
    }
    return DiaryData(
      entries: entries,
      reports: reports,
      updates: updates,
      settings: {
        for (final key in settingKeys)
          if (settings.containsKey(key)) key: settings[key],
      },
    );
  }

  final List<Record> entries;
  final List<Record> reports;
  final List<Record> updates;
  final Record settings;

  static const settingKeys = [
    'mode',
    'birthday',
    'gender',
    'allowProfile',
    'appLock',
    'diaryEnabled',
    'diaryTime',
    'actionsEnabled',
    'actionsTime',
  ];

  static bool _validTimestamp(Object? value) =>
      value is String && DateTime.tryParse(value) != null;

  static bool _validReport(Record item) {
    final observations = item['observations'];
    final stats = item['stats'];
    if (!_validTimestamp(item['createdAt']) ||
        observations is! List ||
        stats is! Record ||
        ![
          'title',
          'trend',
          'model',
          'promptVersion',
          'rawText',
          'period',
          'from',
          'to',
        ].every((key) => item[key] is String)) {
      return false;
    }
    bool strings(Object? value) =>
        value is List && value.every((element) => element is String);
    return strings(item['suggestions']) &&
        strings(item['inferences']) &&
        strings(item['entryIds']) &&
        observations.every(
          (observation) =>
              observation is Record &&
              observation['text'] is String &&
              strings(observation['entryIds']),
        ) &&
        (stats['moodByDate'] is Record &&
            (stats['moodByDate'] as Record).keys.every(
              (date) => parseDiaryDate(date) != null,
            )) &&
        stats['entryCount'] is int &&
        stats['days'] is int &&
        (stats['averageMood'] == null || stats['averageMood'] is num) &&
        ['moodByDate', 'emotionCounts', 'sourceCounts'].every((key) {
          final map = stats[key];
          return map is Record && map.values.every((value) => value is num);
        });
  }

  DiaryData copyWith({
    List<Record>? entries,
    List<Record>? reports,
    List<Record>? updates,
    Record? settings,
  }) => DiaryData(
    entries: entries ?? this.entries,
    reports: reports ?? this.reports,
    updates: updates ?? this.updates,
    settings: settings ?? this.settings,
  );

  Record toNative() => {
    'entries': entries.map(jsonEncode).toList(),
    'reports': reports.map(jsonEncode).toList(),
    'updates': updates.map(jsonEncode).toList(),
    'settings': jsonEncode(settings),
  };

  String toJson({required bool fullBackup}) {
    return const JsonEncoder.withIndent('  ').convert({
      'schemaVersion': 1,
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'entries': entries,
      if (fullBackup) ...{
        'reports': reports,
        'updates': updates,
        'settings': {
          for (final key in settingKeys)
            if (settings.containsKey(key)) key: settings[key],
        },
      },
    });
  }
}

const suggestionStatuses = {
  'new': '尚未開始',
  'active': '進行中',
  'done': '已完成',
  'paused': '暫時停止',
};

List<Record> suggestionUpdates(
  List<Record> updates,
  String reportId,
  int index,
) {
  return updates
      .where(
        (item) =>
            item['reportId'] == reportId && item['suggestionIndex'] == index,
      )
      .toList()
    ..sort((a, b) {
      final byTime = (b['createdAt'] as String).compareTo(
        a['createdAt'] as String,
      );
      return byTime != 0
          ? byTime
          : (b['id'] as String).compareTo(a['id'] as String);
    });
}

bool hasActiveSuggestions(DiaryData data) {
  return data.reports.any((report) {
    final suggestions = report['suggestions'] as List;
    for (var index = 0; index < suggestions.length; index++) {
      final latest = suggestionUpdates(
        data.updates,
        report['id'] as String,
        index,
      ).firstOrNull;
      if (latest?['status'] == 'active') return true;
    }
    return false;
  });
}

DateTime? parseDiaryDate(String value) {
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(value)) return null;
  final date = DateTime.tryParse(value);
  if (date == null ||
      date.year < 1 ||
      date.year != int.parse(value.substring(0, 4)) ||
      date.month != int.parse(value.substring(5, 7)) ||
      date.day != int.parse(value.substring(8, 10))) {
    return null;
  }
  return date;
}

String displayTimestamp(String value) {
  final date = DateTime.parse(value).toLocal();
  final hour = date.hour.toString().padLeft(2, '0');
  final minute = date.minute.toString().padLeft(2, '0');
  return '${date.year}/${date.month}/${date.day} $hour:$minute';
}

class DiaryPlatform {
  const DiaryPlatform();
  static const _channel = MethodChannel('yunxu_diary/platform');

  Future<DiaryData> load() async {
    final result = await _channel.invokeMapMethod<Object?, Object?>('load');
    return DiaryData.fromNative(result!);
  }

  Future<void> saveEntry(Record entry) => _write('saveEntry', entry);
  Future<void> saveReport(Record report) => _write('saveReport', report);
  Future<void> saveUpdate(Record update) => _write('saveUpdate', update);
  Future<void> saveSettings(Record settings) =>
      _write('saveSettings', settings);
  Future<void> _write(String method, Record value) =>
      _channel.invokeMethod<void>(method, jsonEncode(value));

  Future<void> deleteEntry(String id) =>
      _channel.invokeMethod<void>('deleteEntry', id);
  Future<void> deleteReport(String id) =>
      _channel.invokeMethod<void>('deleteReport', id);
  Future<void> wipe() => _channel.invokeMethod<void>('wipe');
  Future<void> replaceData(DiaryData data) =>
      _channel.invokeMethod<void>('replaceData', data.toNative());

  Future<String?> getApiKey() => _channel.invokeMethod<String>('getApiKey');
  Future<void> setApiKey(String key) =>
      _channel.invokeMethod<void>('setApiKey', key);
  Future<bool> authenticate() async =>
      await _channel.invokeMethod<bool>('authenticate') ?? false;

  Future<void> exportData(String json, {String? password}) async {
    await _channel.invokeMethod<bool>('exportData', {
      'json': json,
      'password': password,
    });
  }

  Future<String?> importBackup(String password) =>
      _channel.invokeMethod<String>('importBackup', password);

  Future<bool> setReminders({int? diary, int? actions}) async =>
      await _channel.invokeMethod<bool>('setReminders', {
        'diary': diary,
        'actions': actions,
      }) ??
      false;
}
