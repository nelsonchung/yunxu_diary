import 'package:material_ui/material_ui.dart';

import 'analysis.dart';
import 'diary_data.dart';
import 'diary_ui.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.data,
    required this.platform,
    required this.hasApiKey,
    required this.analysisRunning,
    required this.onSettings,
    required this.onApiKey,
    required this.onReplace,
    required this.onWipe,
  });

  final DiaryData data;
  final DiaryPlatform platform;
  final bool hasApiKey;
  final bool analysisRunning;
  final Future<void> Function(Record) onSettings;
  final Future<void> Function(String) onApiKey;
  final Future<void> Function(DiaryData) onReplace;
  final Future<void> Function() onWipe;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _busy = false;
  Record get _settings => widget.data.settings;

  Future<void> _run(Future<void> Function() operation) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await operation();
    } catch (error) {
      if (mounted) showDiaryMessage(context, diaryError(error, '設定未完成，請再試一次。'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _update(String key, Object? value) =>
      _run(() => widget.onSettings({..._settings, key: value}));

  Future<void> _editKey() async {
    final key = await showDialog<String>(
      context: context,
      builder: (_) => const _InputDialog(kind: _InputKind.apiKey),
    );
    if (key != null && mounted) {
      await _run(() => widget.onApiKey(key));
    }
  }

  Future<void> _removeKey() async {
    final confirmed = await confirmDiaryAction(
      context,
      title: '移除 API Key？',
      message: '日後分析時，可以在這裡重新設定。',
      action: '移除',
      destructive: true,
    );
    if (confirmed && mounted) await _run(() => widget.onApiKey(''));
  }

  Future<void> _birthday() async {
    final current = parseDiaryDate(_settings['birthday'] as String? ?? '');
    final date = await pickBirthday(context, current);
    if (date != null && mounted) await _update('birthday', diaryDateKey(date));
  }

  Future<void> _gender() async {
    var selected = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('性別'),
        children: [
          for (final option in ['不提供', '女性', '男性', '自行描述'])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, option),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(option),
              ),
            ),
        ],
      ),
    );
    if (selected == '自行描述' && mounted) {
      selected = await showDialog<String>(
        context: context,
        builder: (_) => const _InputDialog(kind: _InputKind.gender),
      );
    }
    if (selected != null && mounted) {
      await _update('gender', selected == '不提供' ? null : selected);
    }
  }

  Future<void> _setLock(bool enabled) => _run(() async {
    if (enabled && !await widget.platform.authenticate()) return;
    await widget.onSettings({..._settings, 'appLock': enabled});
  });

  Future<void> _setTime(String key, int minutes) async {
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60),
      helpText: '選擇提醒時間',
      cancelText: '取消',
      confirmText: '確定',
      hourLabelText: '小時',
      minuteLabelText: '分鐘',
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (time != null && mounted) {
      await _update(key, time.hour * 60 + time.minute);
    }
  }

  Future<void> _export() async {
    final allowed = await confirmDiaryAction(
      context,
      title: '匯出日記 JSON？',
      message: '檔案含日記原文與情緒資料。選取分享目的地後，對方可能可以讀取內容。',
      action: '選擇存放位置',
    );
    if (allowed && mounted) {
      await _run(
        () => widget.platform.exportData(widget.data.toJson(fullBackup: false)),
      );
    }
  }

  Future<void> _backup() async {
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const _InputDialog(kind: _InputKind.createBackup),
    );
    if (password == null || !mounted) return;
    await _run(
      () => widget.platform.exportData(
        widget.data.toJson(fullBackup: true),
        password: password,
      ),
    );
  }

  Future<void> _restore() async {
    final password = await showDialog<String>(
      context: context,
      builder: (_) => const _InputDialog(kind: _InputKind.restoreBackup),
    );
    if (password == null || !mounted) return;
    await _run(() async {
      final text = await widget.platform.importBackup(password);
      if (text == null || !mounted) return;
      final restored = DiaryData.fromBackup(text);
      final allowed = await confirmDiaryAction(
        context,
        title: '還原備份？',
        message:
            '備份有 ${restored.entries.length} 筆日記與 ${restored.reports.length} 份報告。還原會取代目前的日記、報告、進度和偏好設定。',
        action: '取代目前資料',
        destructive: true,
      );
      if (allowed && mounted) {
        await widget.onReplace(restored);
        if (mounted) showDiaryMessage(context, '已還原備份');
      }
    });
  }

  Future<void> _wipe() async {
    final allowed = await confirmDiaryAction(
      context,
      title: '刪除所有本機資料？',
      message: '日記、分析、執行紀錄、偏好設定與 API Key 將從這支手機刪除。這個操作無法復原。',
      action: '永久刪除',
      destructive: true,
    );
    if (allowed && mounted) {
      await _run(() async {
        await widget.onWipe();
        if (mounted) showDiaryMessage(context, '已刪除所有本機資料');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final mode = _settings['mode'];
    final hasOngoing = hasActiveSuggestions(widget.data);
    final actionsEnabled = _settings['actionsEnabled'] == true;
    return ListView(
      key: const PageStorageKey('settings'),
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
      children: [
        DiarySection(
          title: 'OpenAI 分析',
          child: DiaryPanel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.key_outlined),
                  title: const Text('OpenAI API Key'),
                  subtitle: Text(widget.hasApiKey ? '已存入 iPhone 鑰匙圈' : '尚未設定'),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextButton(
                        onPressed: _busy ? null : _editKey,
                        child: Text(widget.hasApiKey ? '更換' : '設定'),
                      ),
                      if (widget.hasApiKey)
                        IconButton(
                          tooltip: '移除金鑰',
                          onPressed: _busy ? null : _removeKey,
                          icon: const Icon(Icons.delete_outline),
                        ),
                    ],
                  ),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: const Icon(Icons.tune),
                  title: const Text('分析模式'),
                  trailing: DropdownButton<String>(
                    underline: const SizedBox.shrink(),
                    value: mode == 'economy' || mode == 'advanced'
                        ? mode as String
                        : 'auto',
                    onChanged: _busy ? null : (value) => _update('mode', value),
                    items: const [
                      DropdownMenuItem(value: 'auto', child: Text('自動')),
                      DropdownMenuItem(value: 'economy', child: Text('經濟')),
                      DropdownMenuItem(value: 'advanced', child: Text('進階')),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        DiarySection(
          title: '個人資料',
          child: DiaryPanel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                ListTile(
                  title: const Text('出生日期'),
                  subtitle: Text(_settings['birthday'] as String? ?? '選填'),
                  onTap: _busy ? null : _birthday,
                  trailing: _settings['birthday'] == null
                      ? const Icon(Icons.calendar_today_outlined)
                      : IconButton(
                          tooltip: '移除出生日期',
                          onPressed: _busy
                              ? null
                              : () => _update('birthday', null),
                          icon: const Icon(Icons.close),
                        ),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  title: const Text('性別'),
                  subtitle: Text(_settings['gender'] as String? ?? '選填'),
                  onTap: _busy ? null : _gender,
                  trailing: const Icon(Icons.chevron_right),
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                SwitchListTile(
                  title: const Text('允許 AI 使用個人背景'),
                  subtitle: const Text('每次分析可選擇是否附上年齡與性別。'),
                  value: _settings['allowProfile'] == true,
                  onChanged: _busy
                      ? null
                      : (value) => _update('allowProfile', value),
                ),
              ],
            ),
          ),
        ),
        DiarySection(
          title: '每日提醒',
          child: DiaryPanel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                _reminder(
                  title: '寫日記提醒',
                  enabledKey: 'diaryEnabled',
                  timeKey: 'diaryTime',
                  defaultTime: diaryReminderDefault,
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                _reminder(
                  title: 'AI 建議執行提醒',
                  enabledKey: 'actionsEnabled',
                  timeKey: 'actionsTime',
                  defaultTime: actionsReminderDefault,
                  subtitle: actionsEnabled && !hasOngoing
                      ? '有「進行中」的建議時才會提醒。'
                      : '適用於進行中的建議',
                ),
              ],
            ),
          ),
        ),
        DiarySection(
          title: '隱私與資料',
          child: DiaryPanel(
            padding: EdgeInsets.zero,
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.lock_outline),
                  title: const Text('App 解鎖保護'),
                  subtitle: const Text('使用 Face ID 或裝置密碼'),
                  value: _settings['appLock'] == true,
                  onChanged: _busy ? null : _setLock,
                ),
                const Divider(height: 1, indent: 16, endIndent: 16),
                ListTile(
                  leading: const Icon(Icons.ios_share),
                  title: const Text('匯出日記 JSON'),
                  onTap: _busy ? null : _export,
                  trailing: const Icon(Icons.chevron_right),
                ),
                ListTile(
                  leading: const Icon(Icons.enhanced_encryption_outlined),
                  title: const Text('建立加密備份'),
                  subtitle: const Text('包含日記、報告、執行紀錄與偏好設定'),
                  onTap: _busy ? null : _backup,
                  trailing: const Icon(Icons.chevron_right),
                ),
                ListTile(
                  leading: const Icon(Icons.restore),
                  title: const Text('還原加密備份'),
                  onTap: _busy || widget.analysisRunning ? null : _restore,
                  trailing: const Icon(Icons.chevron_right),
                ),
                ListTile(
                  leading: const Icon(Icons.delete_outline),
                  title: const Text('刪除所有本機資料'),
                  iconColor: Theme.of(context).colorScheme.error,
                  textColor: Theme.of(context).colorScheme.error,
                  onTap: _busy || widget.analysisRunning ? null : _wipe,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _reminder({
    required String title,
    required String enabledKey,
    required String timeKey,
    required int defaultTime,
    String? subtitle,
  }) {
    final enabled = _settings[enabledKey] == true;
    final time = readReminderTime(_settings, timeKey, defaultTime);
    return Column(
      children: [
        SwitchListTile(
          title: Text(title),
          subtitle: subtitle == null ? null : Text(subtitle),
          value: enabled,
          onChanged: _busy ? null : (value) => _update(enabledKey, value),
        ),
        if (enabled)
          ListTile(
            dense: true,
            title: const Text('每天提醒時間'),
            trailing: Text(reminderTime(time)),
            onTap: _busy ? null : () => _setTime(timeKey, time),
          ),
      ],
    );
  }
}

enum _InputKind { apiKey, createBackup, restoreBackup, gender }

class _InputDialog extends StatefulWidget {
  const _InputDialog({required this.kind});

  final _InputKind kind;

  @override
  State<_InputDialog> createState() => _InputDialogState();
}

class _InputDialogState extends State<_InputDialog> {
  final _formKey = GlobalKey<FormState>();
  final _input = TextEditingController();
  final _confirmation = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    _confirmation.dispose();
    super.dispose();
  }

  void _submit() {
    if (_formKey.currentState!.validate()) {
      final normalText =
          widget.kind == _InputKind.gender || widget.kind == _InputKind.apiKey;
      Navigator.of(context).pop(normalText ? _input.text.trim() : _input.text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final title = switch (kind) {
      _InputKind.apiKey => '設定 OpenAI API Key',
      _InputKind.createBackup => '建立加密備份',
      _InputKind.restoreBackup => '還原加密備份',
      _InputKind.gender => '自行描述性別',
    };
    final label = switch (kind) {
      _InputKind.apiKey => 'API Key',
      _InputKind.gender => '性別',
      _ => '備份密碼',
    };
    return AlertDialog(
      title: Text(title),
      scrollable: true,
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (kind == _InputKind.createBackup)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('請保留備份密碼，還原時會用到。'),
              ),
            TextFormField(
              controller: _input,
              decoration: InputDecoration(
                labelText: label,
                hintText: kind == _InputKind.apiKey ? 'sk-…' : null,
              ),
              autofocus: true,
              autocorrect: false,
              enableSuggestions: false,
              obscureText: kind != _InputKind.gender,
              textInputAction: kind == _InputKind.createBackup
                  ? TextInputAction.next
                  : TextInputAction.done,
              onFieldSubmitted: kind == _InputKind.createBackup
                  ? null
                  : (_) => _submit(),
              validator: (value) {
                final text = value?.trim() ?? '';
                if (text.isEmpty) return '請輸入$label';
                if (kind == _InputKind.apiKey &&
                    (!text.startsWith('sk-') || RegExp(r'\s').hasMatch(text))) {
                  return '請輸入有效格式的 OpenAI API Key';
                }
                if (kind == _InputKind.createBackup && text.length < 8) {
                  return '密碼至少 8 個字元';
                }
                return null;
              },
            ),
            if (kind == _InputKind.createBackup) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: _confirmation,
                decoration: const InputDecoration(labelText: '再次輸入密碼'),
                obscureText: true,
                textInputAction: TextInputAction.done,
                onFieldSubmitted: (_) => _submit(),
                validator: (value) => value == _input.text ? null : '兩次密碼不一致',
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(onPressed: _submit, child: const Text('繼續')),
      ],
    );
  }
}
