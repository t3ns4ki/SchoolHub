import 'dart:io';
import 'package:material_ui/material_ui.dart';
import '../core/store.dart';
import '../data/desktop.dart';
import 'shared.dart';
import 'expressive.dart';
import 'glass.dart';

typedef RunAction =
    Future<void> Function(Future<void> Function() run, {String? success});

class SettingsPage extends StatelessWidget {
  final AppStore store;
  final RunAction action;
  final VoidCallback? onConnect, onImport, onConnectKundelik;
  const SettingsPage({
    super.key,
    required this.store,
    required this.action,
    this.onConnect,
    this.onConnectKundelik,
    this.onImport,
  });
  @override
  Widget build(BuildContext context) {
    final s = store;
    return ListView(
      children: [
        const SizedBox(height: 20),
        PageHeading(s.t('settings')),
        SectionCard(
          'Күнделік',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.source == 'kundelik'
                    ? s.kundelikConnected
                          ? s.t('kundelikConnected')
                          : s.t('kundelikCached')
                    : s.t('kundelikLoginHint'),
              ),
              if (s.source == 'kundelik' && s.diary != null) ...[
                const SizedBox(height: 8),
                Text('${s.diary!.name} · ${s.diary!.group}'),
              ],
              if (s.syncError != null && s.source == 'kundelik') ...[
                const SizedBox(height: 8),
                Text(
                  s.t(s.syncError!),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: s.busy ? null : onConnectKundelik,
                    icon: const Icon(Icons.login),
                    label: Text(s.t('kundelikConnect')),
                  ),
                  if (s.source == 'kundelik')
                    TextButton(
                      onPressed: s.busy
                          ? null
                          : () async {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  title: Text(s.t('kundelikDisconnect')),
                                  content: Text(s.t('kundelikDisconnectHint')),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(c, false),
                                      child: Text(s.t('cancel')),
                                    ),
                                    FilledButton(
                                      onPressed: () => Navigator.pop(c, true),
                                      child: Text(s.t('kundelikDisconnect')),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed == true) {
                                await action(s.disconnectAccount);
                              }
                            },
                      child: Text(s.t('kundelikDisconnect')),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SectionCard(
          'BilimClass',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.source == 'bilimclass'
                    ? s.bilimclassConnected
                          ? s.t('bilimConnected')
                          : s.t('bilimCached')
                    : s.t('bilimLoginHint'),
              ),
              if (s.source == 'bilimclass' && s.diary != null) ...[
                const SizedBox(height: 8),
                Text('${s.diary!.name} · ${s.diary!.group}'),
              ],
              if (s.syncError != null && s.source == 'bilimclass') ...[
                const SizedBox(height: 8),
                Text(
                  s.t(s.syncError!),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    onPressed: s.busy ? null : onConnect,
                    icon: const Icon(Icons.login),
                    label: Text(s.t('bilimConnect')),
                  ),
                  if (s.source == 'bilimclass')
                    TextButton(
                      onPressed: s.busy
                          ? null
                          : () async {
                              final confirmed = await showDialog<bool>(
                                context: context,
                                builder: (c) => AlertDialog(
                                  title: Text(s.t('bilimDisconnect')),
                                  content: Text(s.t('bilimDisconnectHint')),
                                  actions: [
                                    TextButton(
                                      onPressed: () => Navigator.pop(c, false),
                                      child: Text(s.t('cancel')),
                                    ),
                                    FilledButton(
                                      onPressed: () => Navigator.pop(c, true),
                                      child: Text(s.t('bilimDisconnect')),
                                    ),
                                  ],
                                ),
                              );
                              if (confirmed == true) {
                                await action(s.disconnectBilimclass);
                              }
                            },
                      child: Text(s.t('bilimDisconnect')),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SectionCard(
          s.t('security'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.t(
                  s.canRemember
                      ? 'vaultSystem'
                      : s.vaultLocked
                      ? 'vaultLocked'
                      : 'sessionOnlyHint',
                ),
              ),
              const SizedBox(height: 8),
              Text(s.t('vaultLocalHint')),
              if (s.securityError != null) ...[
                const SizedBox(height: 8),
                Text(
                  s.t(s.securityError!),
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: s.busy
                    ? null
                    : () => action(
                        s.canRemember ? s.lockStorage : s.unlockStorage,
                      ),
                icon: Icon(
                  s.canRemember ? Icons.lock_outline : Icons.lock_open_rounded,
                ),
                label: Text(
                  s.t(s.canRemember ? 'lockStorage' : 'unlockStorage'),
                ),
              ),
              TextButton.icon(
                onPressed: s.busy || !s.canRemember
                    ? null
                    : () async {
                        final confirmed = await showDialog<bool>(
                          context: context,
                          builder: (c) => AlertDialog(
                            title: Text(s.t('forgetAllSaved')),
                            content: Text(s.t('forgetAllSavedHint')),
                            actions: [
                              TextButton(
                                onPressed: () => Navigator.pop(c, false),
                                child: Text(s.t('cancel')),
                              ),
                              FilledButton(
                                onPressed: () => Navigator.pop(c, true),
                                child: Text(s.t('forgetAllSaved')),
                              ),
                            ],
                          ),
                        );
                        if (confirmed == true) {
                          await action(s.forgetAllSavedAuthentication);
                        }
                      },
                icon: const Icon(Icons.no_accounts_outlined),
                label: Text(s.t('forgetAllSaved')),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SectionCard(
          s.t('appearance'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.t('design'),
                style: Theme.of(context).textTheme.labelLarge,
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                key: const ValueKey('design-selector'),
                builder: (context, constraints) {
                  final choices = [
                    for (final (value, title, icon, hint) in [
                      (
                        'materialYou',
                        'Material 3 Expressive',
                        Icons.interests_rounded,
                        'expressiveHint',
                      ),
                      (
                        'liquidGlass',
                        'Transparent',
                        Icons.blur_on,
                        'glassHint',
                      ),
                    ])
                      DesignChoice(
                        title: title,
                        description: s.t(hint),
                        icon: icon,
                        selected: s.design == value,
                        onSelected: () => action(() async {
                          s.design = value;
                          await s.persistSettings();
                        }),
                      ),
                  ];
                  return constraints.maxWidth < 620
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            choices[0],
                            const SizedBox(height: 12),
                            choices[1],
                          ],
                        )
                      : Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: choices[0]),
                            const SizedBox(width: 12),
                            Expanded(child: choices[1]),
                          ],
                        );
                },
              ),
              if (s.design == 'liquidGlass') ...[
                const SizedBox(height: 12),
                Text(s.t('glassHint')),
                const SizedBox(height: 16),
                Text(
                  s.t('background'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                if (s.backgroundPath.isNotEmpty) ...[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: SizedBox(
                      height: 110,
                      width: 240,
                      child: Image.file(
                        File(s.backgroundPath),
                        fit: BoxFit.cover,
                        cacheWidth: 480,
                        errorBuilder: (_, _, _) => const Center(
                          child: Icon(Icons.broken_image_outlined),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      key: const ValueKey('choose-background'),
                      onPressed: () => action(() async {
                        final path = await Desktop.choose(image: true);
                        if (path != null) await s.setBackground(path);
                      }),
                      icon: const Icon(Icons.image_outlined),
                      label: Text(s.t('chooseBackground')),
                    ),
                    if (s.backgroundPath.isNotEmpty)
                      TextButton(
                        key: const ValueKey('remove-background'),
                        onPressed: () => action(s.clearBackground),
                        child: Text(s.t('removeBackground')),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(s.t('backgroundEffect')),
                const SizedBox(height: 8),
                SegmentedButton<String>(
                  key: const ValueKey('glass-effect'),
                  segments: [
                    ButtonSegment(
                      value: 'blur',
                      label: Text(s.t('blurEffect')),
                      icon: const Icon(Icons.blur_on),
                    ),
                    const ButtonSegment(
                      value: 'liquid',
                      label: Text('Liquid Glass'),
                      icon: Icon(Icons.water_drop_outlined),
                    ),
                  ],
                  selected: {s.glassEffect},
                  onSelectionChanged: (v) => action(() async {
                    s.glassEffect = v.first;
                    await s.persistSettings();
                  }),
                ),
                const SizedBox(height: 8),
                Text(
                  s.t('effectHint'),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Text('${s.t('blurStrength')}: ${s.backgroundBlur.round()}'),
                Slider(
                  key: const ValueKey('background-blur'),
                  min: 5,
                  max: 40,
                  divisions: 35,
                  value: s.backgroundBlur,
                  onChanged: s.previewBackgroundBlur,
                  onChangeEnd: (_) => action(s.persistSettings),
                ),
                SwitchListTile(
                  key: const ValueKey('reduce-transparency'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.t('reduceTransparency')),
                  subtitle: Text(s.t('reduceTransparencyHint')),
                  value: s.reduceTransparency,
                  onChanged: (v) => action(() async {
                    s.reduceTransparency = v;
                    await s.persistSettings();
                  }),
                ),
              ],
              const SizedBox(height: 24),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final theme in ['system', 'light', 'dark', 'amoled'])
                    ChoiceChip(
                      label: Text(s.t(theme)),
                      selected: s.theme == theme,
                      onSelected: (_) => action(() async {
                        s.theme = theme;
                        await s.persistSettings();
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 24),
              Text(s.t('accent')),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final color in [
                    0xff486b45,
                    0xff456a98,
                    0xff80619e,
                    0xffa65760,
                    0xff9c7138,
                    0xff267d80,
                  ])
                    IconButton.filledTonal(
                      tooltip: '#${color.toRadixString(16).substring(2)}',
                      style: IconButton.styleFrom(
                        backgroundColor: Color(color).withValues(alpha: .2),
                      ),
                      onPressed: () => action(() async {
                        s.seed = color;
                        s.portalAccent = false;
                        await s.persistSettings();
                      }),
                      icon: Icon(
                        s.seed == color ? Icons.check_circle : Icons.circle,
                        color: Color(color),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => action(() async {
                  final path = await Desktop.choose(image: true);
                  if (path == null) {
                    return;
                  }
                  if (await File(path).length() > 20 * 1024 * 1024) {
                    throw const FormatException('Image exceeds 20 MiB');
                  }
                  final scheme = await ColorScheme.fromImageProvider(
                    provider: ResizeImage(
                      FileImage(File(path)),
                      width: 128,
                      height: 128,
                    ),
                    brightness: Brightness.light,
                  );
                  s.seed = scheme.primary.toARGB32();
                  s.portalAccent = false;
                  await s.persistSettings();
                }),
                icon: const Icon(Icons.wallpaper_outlined),
                label: Text(s.t('wallpaper')),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  s.t(Platform.isAndroid ? 'androidAccent' : 'portalAccent'),
                ),
                subtitle: Text(
                  s.desktopAccent == null
                      ? s.t('empty')
                      : '#${s.desktopAccent!.toRadixString(16).substring(2)}',
                ),
                value: s.portalAccent,
                onChanged: (v) => action(() async {
                  s.portalAccent = v;
                  await s.readAppearance();
                  await s.persistSettings();
                }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.t('animations')),
                value: s.animations,
                onChanged: (v) => action(() async {
                  s.animations = v;
                  await s.persistSettings();
                }),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.t('density')),
                value: s.compact,
                onChanged: (v) => action(() async {
                  s.compact = v;
                  await s.persistSettings();
                }),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                isExpanded: true,
                key: ValueKey(s.language),
                initialValue: s.language,
                decoration: InputDecoration(labelText: s.t('language')),
                items: const [
                  DropdownMenuItem(value: 'ru', child: Text('Русский')),
                  DropdownMenuItem(value: 'kk', child: Text('Қазақша')),
                  DropdownMenuItem(value: 'en', child: Text('English')),
                ],
                onChanged: (v) => action(() async {
                  s.language = v!;
                  await s.persistSettings();
                }),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SectionCard(
          s.t('notifications'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(s.t('notifications')),
                subtitle: Text(s.t('notificationHint')),
                value: s.notifications,
                onChanged: (v) => action(() async {
                  if (v && !await Desktop.requestNotifications()) {
                    throw StateError(s.t('androidNotifications'));
                  }
                  s.notifications = v;
                  await s.persistSettings();
                }),
              ),
              TextButton.icon(
                onPressed: () => action(() async {
                  if (!await Desktop.requestNotifications()) {
                    throw StateError(s.t('androidNotifications'));
                  }
                  await Desktop.notify(
                    'test',
                    'SchoolHub',
                    s.t('notificationHint'),
                  );
                }, success: s.t('noticeSent')),
                icon: const Icon(Icons.notifications_outlined),
                label: Text(s.t('testNotification')),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SectionCard(
          s.t('sync'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                s.t(
                  s.source == 'kundelik'
                      ? 'kundelikSyncHint'
                      : s.source == 'bilimclass'
                      ? 'bilimSyncHint'
                      : 'syncHint',
                ),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<int>(
                isExpanded: true,
                initialValue: s.syncMinutes,
                decoration: InputDecoration(labelText: s.t('interval')),
                items: [
                  DropdownMenuItem(value: 0, child: Text(s.t('off'))),
                  for (final n in [15, 30, 60, 120])
                    DropdownMenuItem(
                      value: n,
                      child: Text('$n ${s.t('minutes')}'),
                    ),
                ],
                onChanged: (v) => action(() async {
                  s.syncMinutes = v!;
                  await s.persistSettings();
                }),
              ),
              const SizedBox(height: 16),
              Text(
                '${s.t('lastImport')}: ${s.importedAt == null ? s.t('never') : '${dateLabel(s.importedAt!, s)} ${timeLabel(s.importedAt!)}'}',
              ),
              const SizedBox(height: 8),
              if (!s.onlineSource)
                Text(
                  s.t('apiBlocked'),
                  style: Theme.of(context).textTheme.labelLarge,
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SectionCard(
          s.t('privacy'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ListTile(
                key: const ValueKey('import'),
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.file_upload_outlined),
                title: Text(s.t('import')),
                onTap: onImport,
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.file_download_outlined),
                title: Text(s.t('export')),
                onTap: () => action(() async {
                  final path = await Desktop.choose(save: true);
                  if (path != null) {
                    await s.exportPersonal(path);
                  }
                }),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cleaning_services_outlined),
                title: Text(s.t('clearCache')),
                onTap: () => _clear(context, true),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.delete_outline),
                title: Text(s.t('erase')),
                onTap: () => _clear(context, false),
              ),
              if (s.source != 'demo')
                TextButton.icon(
                  onPressed: () => action(s.demo),
                  icon: const Icon(Icons.science_outlined),
                  label: Text(s.t('loadDemo')),
                ),
            ],
          ),
        ),
        const SizedBox(height: 20),
        SectionCard(
          s.t('about'),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SchoolHub 0.2.2',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              const SchoolHubAvatar(size: 64),
              const SizedBox(height: 12),
              const Text('t3ns4ki · GPL-3.0-only · Linux · Windows · Android'),
              const SizedBox(height: 16),
              Text(s.t('independent')),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () =>
                    action(() => Desktop.open('https://github.com/t3ns4ki')),
                icon: const Icon(Icons.open_in_new),
                label: const Text('GitHub · t3ns4ki'),
              ),
              TextButton(
                onPressed: () => showLicensePage(
                  context: context,
                  applicationName: 'SchoolHub',
                  applicationVersion: '0.2.2',
                  applicationLegalese: '© 2026 t3ns4ki · GPL-3.0-only',
                ),
                child: Text(s.t('licenses')),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
      ],
    );
  }

  Future<void> _clear(BuildContext context, bool cacheOnly) async {
    final s = store;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(s.t(cacheOnly ? 'clearCache' : 'erase')),
        content: Text(s.t(cacheOnly ? 'confirmCache' : 'confirmErase')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(s.t('cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(s.t('delete')),
          ),
        ],
      ),
    );
    if (result == true) {
      await action(() => s.clear(cacheOnly: cacheOnly));
    }
  }
}
