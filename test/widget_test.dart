import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:yunxu_diary/analysis.dart';
import 'package:yunxu_diary/diary_data.dart';
import 'package:yunxu_diary/main.dart';

class TestDiaryPlatform extends DiaryPlatform {
  DiaryData data = DiaryData();
  String? key;
  int? diaryReminder;
  int? actionReminder;

  @override
  Future<DiaryData> load() async => data;

  @override
  Future<String?> getApiKey() async => key;

  @override
  Future<void> saveEntry(Record entry) async {
    data = data.copyWith(entries: [entry, ...data.entries]);
  }

  @override
  Future<void> saveReport(Record report) async {
    data = data.copyWith(reports: [report, ...data.reports]);
  }

  @override
  Future<void> saveUpdate(Record update) async {
    data = data.copyWith(updates: [update, ...data.updates]);
  }

  @override
  Future<bool> setReminders({int? diary, int? actions}) async {
    diaryReminder = diary;
    actionReminder = actions;
    return true;
  }
}

Future<void> tapText(WidgetTester tester, String text) async {
  final finder = find.text(text).last;
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void useSmallPhone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(375, 812);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
}

void main() {
  testWidgets(
    'Mood-only diary entry persists and a second same-day entry is allowed',
    (tester) async {
      useSmallPhone(tester);
      final platform = TestDiaryPlatform();
      await tester.pumpWidget(DiaryApp(platform: platform));
      await tester.pumpAndSettle();

      final mood = find.byKey(const ValueKey('diary-mood-4'));
      await tester.ensureVisible(mood);
      await tester.tap(mood);
      await tester.pumpAndSettle();
      await tapText(tester, '儲存日記');
      expect(platform.data.entries.single['mood'], 4);
      expect(platform.data.entries.single['journal'], '');
      expect(platform.diaryReminder, isNull);
      expect(platform.actionReminder, isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpWidget(DiaryApp(platform: platform));
      await tester.pumpAndSettle();
      await tapText(tester, '新增一筆');
      final secondMood = find.byKey(const ValueKey('diary-mood-5'));
      await tester.ensureVisible(secondMood);
      await tester.tap(secondMood);
      await tester.pumpAndSettle();
      await tapText(tester, '寫生活日記');
      const note = '  和家人吃飯\n今天天氣很好。  ';
      final field = find.byKey(const ValueKey('diary-journal'));
      await tester.ensureVisible(field);
      await tester.enterText(field, note);
      await tester.pumpAndSettle();
      await tapText(tester, '儲存日記');
      expect(platform.data.entries.length, 2);
      expect(platform.data.entries.first['journal'], note);
      expect(
        platform.data.entries.first['localDate'],
        platform.data.entries.last['localDate'],
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'AI requires consent, stores a report, and tracks reminders with progress',
    (tester) async {
      useSmallPhone(tester);
      final now = DateTime.now();
      final platform = TestDiaryPlatform()
        ..key = 'test-key'
        ..data = DiaryData(
          settings: {'actionsEnabled': true, 'actionsTime': 18 * 60 + 30},
          entries: [
            {
              'id': 'first',
              'localDate': diaryDateKey(now),
              'createdAt': now.toUtc().toIso8601String(),
              'mood': 4,
              'emotions': ['開心'],
              'journal': '這段原文不會送出',
            },
          ],
        );
      const suggestion = '散步十分鐘';
      var calls = 0;
      await tester.pumpWidget(
        DiaryApp(
          platform: platform,
          analyze:
              ({
                required apiKey,
                required entries,
                required mode,
                profile = const {},
              }) async {
                calls++;
                expect(apiKey, 'test-key');
                expect(entries.single.containsKey('journal'), isFalse);
                expect(profile, isEmpty);
                return const AnalysisResult(
                  model: 'model-id',
                  promptVersion: 'prompt-id',
                  rawText: '原始分析回覆',
                  title: '測試分析報告',
                  trend: '近期記錄為四分。',
                  observations: [
                    AnalysisObservation(text: '觀察到開心。', entryIds: ['first']),
                  ],
                  inferences: ['可以留意活動與情緒。'],
                  suggestions: [suggestion],
                );
              },
        ),
      );
      await tester.pumpAndSettle();

      await tapText(tester, 'AI 分析');
      await tapText(tester, '包含日記原文');
      await tapText(tester, '預覽並確認分析');
      expect(calls, 0);
      await tapText(tester, '取消');
      expect(calls, 0);
      await tapText(tester, '預覽並確認分析');
      await tapText(tester, '同意並分析');
      expect(calls, 1);
      expect(platform.data.reports.single['rawText'], '原始分析回覆');
      expect(platform.actionReminder, isNull);

      final reportList = find.byType(ListView).last;
      await tester.scrollUntilVisible(
        find.text(suggestion),
        350,
        scrollable: find
            .descendant(of: reportList, matching: find.byType(Scrollable))
            .first,
      );
      await tapText(tester, suggestion);
      await tapText(tester, '進行中');
      await tester.enterText(find.byType(TextField), '今天有散步');
      await tester.pumpAndSettle();
      await tapText(tester, '儲存進度');
      expect(platform.actionReminder, 18 * 60 + 30);

      await tapText(tester, '已完成');
      await tapText(tester, '儲存進度');
      expect(platform.actionReminder, isNull);
      expect(platform.data.updates.length, 2);
      expect(platform.data.updates.last['note'], '今天有散步');
      final restored = DiaryData.fromBackup(
        platform.data.toJson(fullBackup: true),
      );
      expect(restored.entries.single['id'], 'first');
      expect(restored.reports.single['title'], '測試分析報告');
      expect(restored.updates.length, 2);
      expect(tester.takeException(), isNull);
    },
  );
}
