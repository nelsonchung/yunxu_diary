import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import 'diary_data.dart';

class DiarySection extends StatelessWidget {
  const DiarySection({super.key, required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          child,
        ],
      ),
    );
  }
}

class DiaryPanel extends StatelessWidget {
  const DiaryPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: colors.outlineVariant),
        borderRadius: BorderRadius.circular(20),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(padding: padding, child: child),
    );
  }
}

class DiaryOperationFailure implements Exception {
  const DiaryOperationFailure(this.message);

  final String message;
}

String diaryError(Object error, String fallback) {
  if (error is DiaryOperationFailure) return error.message;
  if (error is FormatException) return '無法讀取資料，請確認備份格式。';
  if (error is PlatformException && error.message != null) {
    return error.message!;
  }
  return fallback;
}

void showDiaryMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> confirmDiaryAction(
  BuildContext context, {
  required String title,
  required String message,
  required String action,
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: Theme.of(context).colorScheme.error,
                  )
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

Future<DateTime?> pickBirthday(BuildContext context, DateTime? current) {
  final today = DateTime.now();
  return showDatePicker(
    context: context,
    initialDate: current ?? DateTime(today.year - 30, 1, 1),
    firstDate: DateTime(1900),
    lastDate: DateTime(today.year, today.month, today.day),
    helpText: '選擇出生日期',
    cancelText: '取消',
    confirmText: '確定',
  );
}

String reminderTime(int minutes) {
  final hour = (minutes ~/ 60).toString().padLeft(2, '0');
  final minute = (minutes % 60).toString().padLeft(2, '0');
  return '$hour:$minute';
}

int readReminderTime(Record settings, String key, int fallback) {
  final value = settings[key];
  return value is int && value >= 0 && value < 1440 ? value : fallback;
}

const diaryReminderDefault = 21 * 60;
const actionsReminderDefault = 20 * 60;
