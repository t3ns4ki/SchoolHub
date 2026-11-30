import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../core/app_info.dart';
import '../core/bug_report.dart';
import '../core/failures.dart';
import '../core/store.dart';
import '../data/desktop.dart';
import '../data/safe_input.dart';
import 'expressive.dart';

Future<void> showBugReport(BuildContext context, AppStore store) =>
    showDialog<void>(
      context: context,
      builder: (_) => _BugReport(store: store),
    );

class _BugReport extends StatefulWidget {
  final AppStore store;
  const _BugReport({required this.store});
  @override
  State<_BugReport> createState() => _BugReportState();
}

class _BugReportState extends State<_BugReport> {
  final description = TextEditingController(),
      steps = TextEditingController(),
      expected = TextEditingController(),
      actual = TextEditingController();
  final form = GlobalKey<FormState>();
  String category = 'bugCategoryOther';
  bool diagnostics = false, working = false;
  String? error;
  AppStore get s => widget.store;
  BugReportDraft get draft => BugReportDraft(
    language: s.language,
    category: category,
    description: description.text,
    steps: steps.text,
    expected: expected.text,
    actual: actual.text,
    diagnostics: diagnostics
        ? {
            'version': AppInfo.build,
            'os': Platform.operatingSystem,
            'language': s.language,
            'design': s.design,
            'theme': s.theme,
            'animations': s.animations.toString(),
          }
        : const {},
  );
  String get preview {
    try {
      return draft.render();
    } catch (e) {
      return s.errorText(e);
    }
  }

  Future<void> run(Future<void> Function() action) async {
    if (working) return;
    setState(() {
      working = true;
      error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => error = s.errorText(e));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> importRecipient() => run(() async {
    final path = await Desktop.choose();
    if (path == null) return;
    try {
      await Desktop.prepareFile(path);
      final value = decodeBoundedJson(
        utf8.decode(await readBoundedFile(File(path), maximum: 4096)),
        maximum: 4096,
        depthLimit: 4,
      );
      if (value is! Map ||
          value['type'] != 'schoolhub.support' ||
          value['version'] != 1 ||
          value['email'] is! String ||
          !validSupportEmail(value['email'] as String)) {
        throw const AppFailure('bugConfigInvalid');
      }
      if (!mounted) return;
      final address = value['email'] as String;
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: Text(s.t('bugRecipient')),
          content: SelectableText(address),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: Text(s.t('cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: Text(s.t('useAddress')),
            ),
          ],
        ),
      );
      if (confirmed == true) await s.setSupportEmail(address);
    } finally {
      await Desktop.discardSelection(path);
    }
  });
  Future<void> copy() => run(() async {
    if (!form.currentState!.validate()) return;
    await Clipboard.setData(ClipboardData(text: draft.render()));
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(s.t('bugCopied'))));
    }
  });
  Future<void> compose() => run(() async {
    if (!form.currentState!.validate()) return;
    if (s.supportEmail.isEmpty) throw const AppFailure('bugRecipientMissing');
    try {
      await Desktop.composeEmail(draft.mailto(s.supportEmail));
    } on PlatformException {
      throw const AppFailure('bugMailUnavailable');
    }
  });
  @override
  void dispose() {
    description.dispose();
    steps.dispose();
    expected.dispose();
    actual.dispose();
    super.dispose();
  }

  Widget field(
    String key,
    TextEditingController controller, {
    bool required = false,
    int maximum = 1000,
  }) => Padding(
    padding: const EdgeInsets.only(top: 14),
    child: TextFormField(
      key: ValueKey(key),
      controller: controller,
      enabled: !working,
      maxLength: maximum,
      minLines: 2,
      maxLines: 5,
      decoration: InputDecoration(labelText: s.t(key)),
      onChanged: (_) => setState(() {}),
      validator: (value) => required && (value?.trim().isEmpty ?? true)
          ? s.t('bugRequired')
          : null,
    ),
  );
  @override
  Widget build(BuildContext context) => Dialog(
    child: SizedBox(
      width: 720,
      height: MediaQuery.sizeOf(context).height * .88,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (ExpressiveTheme.of(context))
                      const ExpressiveMedallion(
                        icon: Icons.bug_report_outlined,
                        size: 52,
                      ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        s.t('reportBug'),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(s.t('bugHint')),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: const ValueKey('bug-category'),
                  initialValue: category,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: s.t('bugCategory')),
                  items: [
                    for (final key in bugCategories)
                      DropdownMenuItem(
                        value: key,
                        child: Text(s.t(key), overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: working
                      ? null
                      : (value) => setState(() => category = value!),
                ),
                field(
                  'bugDescription',
                  description,
                  required: true,
                  maximum: 2000,
                ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: Text(s.t('bugDetails')),
                  children: [
                    field('bugSteps', steps),
                    field('bugExpected', expected),
                    field('bugActual', actual),
                  ],
                ),
                SwitchListTile(
                  key: const ValueKey('bug-diagnostics'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.t('bugDiagnostics')),
                  value: diagnostics,
                  onChanged: working
                      ? null
                      : (value) => setState(() => diagnostics = value),
                ),
                Text(
                  s.t('bugDiagnosticsHint'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                if (s.supportEmail.isNotEmpty)
                  SelectableText('${s.t('bugRecipient')}: ${s.supportEmail}')
                else
                  Text(s.t('bugRecipientMissing')),
                TextButton.icon(
                  onPressed: working ? null : importRecipient,
                  icon: const Icon(Icons.file_open_outlined),
                  label: Text(s.t('bugImportConfig')),
                ),
                ExpansionTile(
                  key: const ValueKey('bug-preview'),
                  tilePadding: EdgeInsets.zero,
                  title: Text(s.t('bugPreview')),
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: SelectableText(
                        description.text.trim().isEmpty
                            ? s.t('bugRequired')
                            : preview,
                      ),
                    ),
                  ],
                ),
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    TextButton(
                      onPressed: working ? null : () => Navigator.pop(context),
                      child: Text(s.t('cancel')),
                    ),
                    OutlinedButton.icon(
                      key: const ValueKey('bug-copy'),
                      onPressed: working ? null : copy,
                      icon: const Icon(Icons.copy),
                      label: Text(s.t('bugCopy')),
                    ),
                    FilledButton.icon(
                      key: const ValueKey('bug-send'),
                      onPressed: working ? null : compose,
                      icon: const Icon(Icons.mail_outline),
                      label: Text(s.t('bugOpenMail')),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}
