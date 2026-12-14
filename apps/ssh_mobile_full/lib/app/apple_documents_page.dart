// Client support for apple documents page.
import 'dart:async';

import 'package:app_ui/app_ui.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/app_settings.dart';

class AppleDocumentsPage extends StatefulWidget {
  const AppleDocumentsPage({super.key, required this.strings});

  final AppStrings strings;

  /// Localize the navigation entry.
  static String title(AppStrings strings) => strings.isEnglish ? 'Files' : '文件';

  /// Keep asynchronous page operations scoped to this route.
  @override
  State<AppleDocumentsPage> createState() => _AppleDocumentsPageState();
}

class _AppleDocumentsPageState extends State<AppleDocumentsPage> {
  static const _channel = MethodChannel('ssh_mobile/apple_documents');
  static const _limitKey = 'appleDocuments.fileSizeLimitMiB';
  static const _bytesPerMiB = 1024 * 1024;
  static const _maximumMiB = 0x1fffffffffffff ~/ _bytesPerMiB;

  final _preferences = SharedPreferences.getInstance();
  _Document? _document;
  bool _busy = false;
  String? _status;

  /// Select page copy using the current application language.
  String _text(String english, String chinese) =>
      widget.strings.isEnglish ? english : chinese;

  /// Release the active platform document handle.
  Future<void> _release(_Document? document) async {
    if (document == null) return;
    try {
      await _channel.invokeMethod<void>('releaseDocument', document.id);
    } on PlatformException {
      // Native staging is also cleared on the next launch.
    } on MissingPluginException {
      // The engine may already be shutting down.
    }
  }

  /// Serialize page actions and present failures in the current route.
  Future<void> _run(Future<void> Function() operation, String failure) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _status = null;
    });
    try {
      await operation();
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() {
          _status = error.code == 'TOO_LARGE'
              ? _text('The file exceeds the size limit.', '文件超过已设置的大小上限。')
              : failure;
        });
      }
    } on MissingPluginException {
      if (mounted) setState(() => _status = failure);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      } else {
        await _release(_document);
        _document = null;
      }
    }
  }

  /// Request a document through the system picker.
  Future<void> _open(int limitMiB) => _run(() async {
    final result = await _channel.invokeMapMethod<String, Object?>(
      'openDocument',
      limitMiB * _bytesPerMiB,
    );
    if (result == null) return;
    final document = _Document.fromPlatform(result);
    if (!mounted) {
      await _release(document);
      return;
    }
    final previous = _document;
    setState(() => _document = document);
    await _release(previous);
  }, _text('Could not open the file. Try again.', '无法打开文件，请重试。'));

  /// Edit the maximum document preview size.
  Future<void> _configureLimit(SharedPreferences prefs, int current) async {
    final form = GlobalKey<FormState>();
    var value = current.toString();
    final selected = await AppDialog.show<int>(
      context: context,
      title: _text('File size limit', '文件大小上限'),
      child: Form(
        key: form,
        child: TextFormField(
          initialValue: value,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: _text('MiB (0 = unlimited)', 'MiB（0 表示不限）'),
          ),
          onChanged: (text) => value = text,
          validator: (text) {
            final number = int.tryParse(text?.trim() ?? '');
            if (number == null || number < 0 || number > _maximumMiB) {
              return _text('Enter a valid whole number.', '请输入有效的整数。');
            }
            return null;
          },
        ),
      ),
      actions: [
        Builder(
          builder: (dialogContext) => TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(widget.strings.cancel),
          ),
        ),
        Builder(
          builder: (dialogContext) => TextButton(
            onPressed: () {
              if (form.currentState?.validate() == true) {
                Navigator.of(dialogContext).pop(int.parse(value.trim()));
              }
            },
            child: Text(_text('Apply', '应用')),
          ),
        ),
      ],
    );
    if (selected == null || selected == current || !mounted) return;
    await _run(() async {
      if (!await prefs.setInt(_limitKey, selected)) {
        throw PlatformException(code: 'SETTINGS_WRITE_FAILED');
      }
    }, _text('Could not save the limit. Try again.', '无法保存文件大小上限，请重试。'));
  }

  /// Show the selected document within the configured size limit.
  Future<void> _preview(_Document document) => _run(
    () => _channel.invokeMethod<void>('previewDocument', document.id),
    _text('Could not preview the file. Try again.', '无法预览文件，请重试。'),
  );

  /// Export a copy through the platform document picker.
  Future<void> _save(_Document document) => _run(() async {
    final saved = await _channel.invokeMethod<bool>('saveCopy', document.id);
    if (saved == true && mounted) {
      setState(() => _status = _text('Copy saved', '副本已保存'));
    }
  }, _text('Could not save the copy. Try again.', '无法保存副本，请重试。'));

  /// Release owned resources when the owner is removed.
  @override
  void dispose() {
    if (!_busy) unawaited(_release(_document));
    super.dispose();
  }

  /// Render current settings and available actions.
  @override
  Widget build(BuildContext context) {
    final document = _document;
    final status = _status;
    return Scaffold(
      appBar: AppPageAppBar(
        title: Text(AppleDocumentsPage.title(widget.strings)),
      ),
      body: AppPageSurface(
        child: FutureBuilder<SharedPreferences>(
          future: _preferences,
          builder: (context, snapshot) {
            final prefs = snapshot.data;
            if (prefs == null) {
              return Center(
                child: snapshot.hasError
                    ? Text(_text('Could not load file settings.', '无法加载文件设置。'))
                    : const AppLoadingIndicator(),
              );
            }
            final stored = prefs.getInt(_limitKey) ?? 0;
            final limit = stored.clamp(0, _maximumMiB);
            return ListView(
              padding: const EdgeInsets.all(AppSpacing.lg),
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(_text('File size limit', '文件大小上限')),
                  subtitle: Text(
                    limit == 0 ? _text('Unlimited', '不限') : '$limit MiB',
                  ),
                  onTap: _busy ? null : () => _configureLimit(prefs, limit),
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: _busy ? null : () => _open(limit),
                    icon: const Icon(Icons.folder_open_outlined),
                    label: Text(_text('Open file…', '打开文件…')),
                  ),
                ),
                if (document != null) ...[
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    document.name,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Wrap(
                    spacing: AppSpacing.sm,
                    runSpacing: AppSpacing.sm,
                    children: [
                      if (document.canPreview)
                        OutlinedButton(
                          onPressed: _busy ? null : () => _preview(document),
                          child: Text(_text('Preview', '预览')),
                        ),
                      OutlinedButton(
                        onPressed: _busy ? null : () => _save(document),
                        child: Text(_text('Save a copy…', '保存副本…')),
                      ),
                    ],
                  ),
                ],
                if (_busy) ...[
                  const SizedBox(height: AppSpacing.lg),
                  LinearProgressIndicator(
                    semanticsLabel: _text(
                      'File operation in progress',
                      '正在处理文件',
                    ),
                  ),
                ],
                if (status != null) ...[
                  const SizedBox(height: AppSpacing.sm),
                  Semantics(liveRegion: true, child: Text(status)),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Document {
  const _Document(this.id, this.name, this.canPreview);

  factory _Document.fromPlatform(Map<String, Object?> values) {
    final id = values['id'];
    final name = values['name'];
    final canPreview = values['canPreview'];
    if (id is! String ||
        id.isEmpty ||
        name is! String ||
        name.isEmpty ||
        canPreview is! bool) {
      throw PlatformException(code: 'OPEN_FAILED');
    }
    return _Document(id, name, canPreview);
  }

  final String id;
  final String name;
  final bool canPreview;
}
