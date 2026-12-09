import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:yunxu_diary/analysis.dart';

void main() {
  test('selects inclusive local dates across year and leap-day boundaries', () {
    final entries = [
      _entry('older', '2026-12-26'),
      _entry('first', '2026-12-27'),
      _entry('middle', '2026-12-31'),
      _entry('last', '2027-01-02'),
      _entry('future', '2027-01-03'),
    ];

    expect(
      filterDiaryEntries(
        entries,
        AnalysisPeriod.week,
        now: DateTime(2027, 1, 2, 10),
      ).map((entry) => entry['id']),
      ['first', 'middle', 'last'],
    );
    expect(
      filterDiaryEntries(
        entries,
        AnalysisPeriod.custom,
        start: DateTime(2026, 12, 27, 21),
        end: DateTime(2026, 12, 31, 1),
      ).map((entry) => entry['id']),
      ['first', 'middle'],
    );
    expect(filterDiaryEntries(entries, AnalysisPeriod.custom), isEmpty);
    expect(filterDiaryEntries(entries, AnalysisPeriod.all), entries);
    expect(
      analysisPeriodBounds(AnalysisPeriod.month, now: DateTime(2024, 3, 1)),
      (start: DateTime(2024, 2, 1), end: DateTime(2024, 3, 1)),
    );
    expect(
      analysisPeriodBounds(AnalysisPeriod.year, now: DateTime(2024, 2, 29)),
      (start: DateTime(2023, 3, 1), end: DateTime(2024, 2, 29)),
    );
  });

  test('weights every recorded day equally and counts tags per entry', () {
    final stats = DiaryStats.fromEntries([
      {..._entry('last', '2026-12-09'), 'mood': 5},
      {
        ..._entry('a', '2026-12-07'),
        'mood': 1,
        'emotions': ['擔憂', '擔憂'],
        'trigger': '工作',
      },
      {
        ..._entry('b', '2026-12-07'),
        'mood': 3,
        'emotions': ['開心', '擔憂'],
        'trigger': '工作',
      },
    ]);
    expect(stats.entryCount, 3);
    expect(stats.days, 2);
    expect(stats.moodByDate.keys, ['2026-12-07', '2026-12-09']);
    expect(stats.moodByDate, {'2026-12-07': 2.0, '2026-12-09': 5.0});
    expect(stats.averageMood, 3.5);
    expect(stats.emotionCounts, {'擔憂': 2, '開心': 1});
    expect(stats.sourceCounts, {'工作': 2});
    expect(DiaryStats.fromEntries([]).averageMood, isNull);
  });

  test('sends an allowlisted data snapshot and keeps the raw report', () async {
    final original = _entry('supported', '2026-12-09');
    final report = _exampleReport([
      {
        'text': '有日記支持的觀察',
        'entryIds': ['supported'],
      },
      {
        'text': '含有無法查證的參照',
        'entryIds': ['supported', 'invented'],
      },
    ]);
    final result = await analyzeDiary(
      apiKey: ' sample-token ',
      mode: 'auto',
      entries: [
        {...original, 'private_metadata': 'must not leave the app'},
      ],
      profile: {
        'ageAtStart': 33,
        'ageAtEnd': 34,
        'gender': '女性',
        'birthday': '1992-12-01',
      },
      transport: (key, request) async {
        expect(key, 'sample-token');
        expect(request['model'], 'gpt-5.4-mini');
        expect(request['store'], isFalse);
        expect(jsonEncode(request), isNot(contains('sample-token')));
        final format = (request['text'] as Map)['format'] as Map;
        expect(format['name'], 'diary_growth_report');
        expect(format['strict'], isTrue);

        final data = jsonDecode(request['input'] as String) as Map;
        expect(data['entries'], [original]);
        expect(data['profile'], {
          'ageAtStart': 33,
          'ageAtEnd': 34,
          'gender': '女性',
        });
        expect(data['statistics'], DiaryStats.fromEntries([original]).toJson());

        return _success(report, model: 'gpt-5.4-mini-2026-03-17');
      },
    );

    expect(result.model, 'gpt-5.4-mini-2026-03-17');
    expect(result.rawText, jsonEncode(report));
    expect(result.observations.single.entryIds, ['supported']);
    expect(result.suggestions, report['suggestions']);
    expect(result.toJson()['observations'], [
      result.observations.single.toJson(),
    ]);
  });

  test('excludes empty notes and keeps unrequested profile out', () async {
    await analyzeDiary(
      apiKey: 'sample-token',
      mode: 'advanced',
      entries: [
        {..._entry('one', '2026-12-09'), 'journal': '   '},
      ],
      transport: (_, request) async {
        expect(request['model'], 'gpt-5.4');
        final data = jsonDecode(request['input'] as String) as Map;
        expect(data.containsKey('profile'), isFalse);
        expect(
          (data['entries'] as List).single.containsKey('journal'),
          isFalse,
        );
        return _success(_exampleReport([]));
      },
    );
  });

  test(
    'processes each fragment of long notes before final synthesis',
    () async {
      final longJournal = '${'a' * 3999}🌿${'日記' * 16000}結尾';
      final fragments = <Map<String, dynamic>>[];
      var chunkCalls = 0;
      var reportCalls = 0;

      await analyzeDiary(
        apiKey: 'sample-token',
        mode: 'economy',
        entries: [
          {..._entry('long', '2026-11-07'), 'journal': longJournal},
          _entry('additional', '2026-12-09'),
        ],
        profile: {'ageAtStart': 29},
        transport: (_, request) async {
          expect(request['model'], 'gpt-5.4-nano');
          expect(request['store'], isFalse);
          final data = jsonDecode(request['input'] as String) as Map;
          final format = (request['text'] as Map)['format'] as Map;
          if (format['name'] == 'diary_evidence') {
            chunkCalls++;
            expect(data.containsKey('profile'), isFalse);
            expect(data.containsKey('statistics'), isFalse);
            final batch = (data['entries'] as List)
                .cast<Map<String, dynamic>>();
            expect(
              utf8.encode(jsonEncode(batch)).length,
              lessThanOrEqualTo(32 * 1024),
            );
            fragments.addAll(batch);
            return _success({
              'observations': [
                {
                  'text': '片段摘要',
                  'entryIds': batch.map((item) => item['id']).toSet().toList(),
                },
              ],
            });
          }

          reportCalls++;
          expect(data['excerpts'], isNotEmpty);
          expect(data.containsKey('entries'), isFalse);
          expect(data['profile'], {'ageAtStart': 29});
          expect((data['statistics'] as Map)['entryCount'], 2);
          return _success(_exampleReport([]));
        },
      );

      expect(chunkCalls, greaterThan(1));
      expect(reportCalls, 1);
      expect(fragments.map((item) => item['id']).toSet(), {
        'long',
        'additional',
      });
      final rejoined = fragments
          .where((item) => item['id'] == 'long')
          .map((item) => item['journal'] as String)
          .join();
      expect(rejoined, longJournal);
    },
  );

  test(
    'groups an extended record history for the model using local stats',
    () async {
      final entries = List.generate(367, (index) {
        final date = DateTime(2025, 1, index + 1);
        return _entry('entry-$index', diaryDateKey(date));
      });
      await analyzeDiary(
        apiKey: 'sample-token',
        mode: 'auto',
        entries: entries,
        transport: (_, request) async {
          final data = jsonDecode(request['input'] as String) as Map;
          if (data['statistics'] case final Map statistics) {
            expect(statistics['days'], 367);
            expect(statistics['moodByMonth']['2025-01']['days'], 31);
            expect(statistics['moodByMonth']['2026-01']['days'], 2);
            expect(statistics.containsKey('moodByDate'), isFalse);
            return _success(_exampleReport([]));
          }
          return _success({'observations': []});
        },
      );
    },
  );

  for (final (status, reason) in [
    (401, AnalysisFailureReason.unauthorized),
    (404, AnalysisFailureReason.modelUnavailable),
    (429, AnalysisFailureReason.quota),
    (502, AnalysisFailureReason.apiError),
  ]) {
    test('maps HTTP $status without exposing the response body', () async {
      const secret = 'secret response from OpenAI';
      await expectLater(
        analyzeDiary(
          apiKey: 'sample-token',
          mode: 'auto',
          entries: [_entry('one', '2026-12-09')],
          transport: (_, request) async => (status: status, body: secret),
        ),
        throwsA(
          isA<AnalysisFailure>()
              .having((failure) => failure.reason, 'reason', reason)
              .having(
                (failure) => failure.message,
                'message',
                isNot(contains(secret)),
              ),
        ),
      );
    });
  }

  test('handles refusal, incomplete reply, and network outage', () async {
    final refusal = jsonEncode({
      'status': 'completed',
      'model': 'gpt-5.4-mini',
      'output': [
        {
          'type': 'message',
          'content': [
            {
              'type': 'refusal',
              'refusal': 'Reason that may echo sensitive notes',
            },
          ],
        },
      ],
    });

    for (final (transport, reason)
        in <(OpenAITransport, AnalysisFailureReason)>[
          (
            (_, _) async => (status: 200, body: refusal),
            AnalysisFailureReason.refusal,
          ),
          (
            (_, _) async => (status: 200, body: '{"status":"incomplete"}'),
            AnalysisFailureReason.invalidResponse,
          ),
          (
            (_, _) async =>
                throw const SocketException('Connection unavailable'),
            AnalysisFailureReason.connection,
          ),
        ]) {
      await expectLater(
        analyzeDiary(
          apiKey: 'sample-token',
          mode: 'auto',
          entries: [_entry('one', '2026-12-09')],
          transport: transport,
        ),
        throwsA(
          isA<AnalysisFailure>().having(
            (failure) => failure.reason,
            'reason',
            reason,
          ),
        ),
      );
    }
  });
}

Map<String, dynamic> _entry(String id, String date) => {
  'id': id,
  'localDate': date,
  'createdAt': '${date}T12:00:00Z',
  'mood': 4,
  'journal': '保持穩定步調。',
};

Map<String, dynamic> _exampleReport(List<Map<String, dynamic>> observations) =>
    {
      'title': '近期心情',
      'trend': '目前有少量日記可供回顧。',
      'observations': observations,
      'inferences': ['還需要更多日記來確認。'],
      'suggestions': ['安排短暫休息。', '記下睡眠時間。', '和朋友聊近況。'],
    };

({int status, String body}) _success(
  Map<String, dynamic> content, {
  String model = 'test-model',
}) => (
  status: 200,
  body: jsonEncode({
    'status': 'completed',
    'model': model,
    'output': [
      {'type': 'reasoning', 'summary': []},
      {
        'type': 'message',
        'content': [
          {'type': 'output_text', 'text': jsonEncode(content)},
        ],
      },
    ],
  }),
);
