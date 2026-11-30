import 'package:material_ui/material_ui.dart';
import '../core/store.dart';
import '../data/desktop.dart';
import 'dashboard.dart';
import 'schedule.dart';
import 'grades.dart';
import 'calculator_page.dart';
import 'tasks.dart';
import 'settings.dart';
import 'shared.dart';
import 'motion.dart';
import 'glass.dart';
import 'expressive.dart';
import 'profile.dart';
import 'sync_status.dart';

class AppShell extends StatefulWidget {
  final AppStore store;
  const AppShell({super.key, required this.store});
  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int selected = 0;
  bool working = false;
  AppStore get s => widget.store;
  final keys = const [
    'home',
    'schedule',
    'grades',
    'calculator',
    'tasks',
    'settings',
  ];
  final icons = const [
    Symbols.home,
    Symbols.calendar,
    Symbols.grades,
    Symbols.calculate,
    Symbols.tasks,
    Symbols.settings,
  ];
  Future<void> action(Future<void> Function() run, {String? success}) async {
    if (working) {
      return;
    }
    setState(() => working = true);
    try {
      await run();
      if (success != null && mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(success)));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('${s.t('error')}: ${s.errorText(error)}'),
            duration: const Duration(seconds: 7),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => working = false);
      }
    }
  }

  Future<void> import() => action(() async {
    final path = await Desktop.choose();
    if (path != null) {
      await s.importFile(path);
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(s.t('imported'))));
      }
    }
  });
  Future<void> profile() async {
    if (working || s.busy) return;
    await showSchoolProfile(context, s);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final width = MediaQuery.sizeOf(context).width;
    final rail = width >= 760;
    final phone = Theme.of(context).platform == TargetPlatform.android;
    final pages = <Widget>[
      Dashboard(
        store: s,
        navigate: (index) => setState(() => selected = index),
      ),
      SchedulePage(store: s),
      GradesPage(store: s),
      CalculatorPage(store: s),
      TasksPage(store: s),
      SettingsPage(
        store: s,
        action: action,
        onProfile: profile,
        onImport: import,
      ),
    ];
    final glass = GlassTheme.of(context).enabled;
    return PopScope(
      canPop: !phone || selected == 0,
      onPopInvokedWithResult: (didPop, result) {
        if (!didPop && phone && selected != 0) setState(() => selected = 0);
      },
      child: GlassBackdrop(
        child: ExpressiveBackdrop(
          child: Scaffold(
            backgroundColor: Colors.transparent,
            bottomNavigationBar: rail
                ? null
                : GlassSurface(
                    radius: 28,
                    margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                    child: ExpressiveChrome(
                      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      child: NavigationBar(
                        selectedIndex: selected,
                        labelBehavior: phone && width < 400
                            ? NavigationDestinationLabelBehavior.alwaysHide
                            : NavigationDestinationLabelBehavior
                                  .onlyShowSelected,
                        onDestinationSelected: (i) =>
                            setState(() => selected = i),
                        destinations: [
                          for (var i = 0; i < keys.length; i++)
                            NavigationDestination(
                              key: ValueKey('nav-${keys[i]}'),
                              icon: Icon(icons[i]),
                              label: s.t(keys[i]),
                            ),
                        ],
                      ),
                    ),
                  ),
            body: SafeArea(
              child: Row(
                children: [
                  if (rail)
                    GlassSurface(
                      margin: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                      child: ExpressiveChrome(
                        margin: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                        child: NavigationRail(
                          extended: width >= 1280,
                          minExtendedWidth: 224,
                          backgroundColor: glass
                              ? Colors.transparent
                              : scheme.surfaceContainerLow,
                          selectedIndex: selected,
                          onDestinationSelected: (i) =>
                              setState(() => selected = i),
                          labelType: width >= 1280
                              ? NavigationRailLabelType.none
                              : NavigationRailLabelType.all,
                          leading: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 24),
                            child: width >= 1280
                                ? Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Symbols.school,
                                        size: 32,
                                        color: scheme.primary,
                                      ),
                                      const SizedBox(width: 12),
                                      Text(
                                        'SchoolHub',
                                        style: Theme.of(context)
                                            .textTheme
                                            .titleLarge
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ],
                                  )
                                : Icon(
                                    Symbols.school,
                                    size: 32,
                                    color: scheme.primary,
                                  ),
                          ),
                          destinations: [
                            for (var i = 0; i < keys.length; i++)
                              NavigationRailDestination(
                                icon: Icon(
                                  icons[i],
                                  key: ValueKey('nav-${keys[i]}'),
                                ),
                                label: Text(s.t(keys[i])),
                              ),
                          ],
                        ),
                      ),
                    ),
                  Expanded(
                    child: Column(
                      children: [
                        GlassSurface(
                          radius: 24,
                          margin: const EdgeInsets.fromLTRB(8, 12, 12, 8),
                          child: ExpressiveChrome(
                            margin: const EdgeInsets.fromLTRB(8, 12, 12, 8),
                            child: Container(
                              padding: EdgeInsets.symmetric(
                                horizontal: width < 600 ? 16 : 28,
                                vertical: 12,
                              ),
                              child: Row(
                                children: [
                                  if (!rail) ...[
                                    Icon(Symbols.school, color: scheme.primary),
                                    const SizedBox(width: 8),
                                    if (width >= 480)
                                      const Text(
                                        'SchoolHub',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    const Spacer(),
                                  ],
                                  if (rail)
                                    Expanded(
                                      child: Wrap(
                                        spacing: 8,
                                        children: [
                                          Chip(
                                            avatar: Icon(
                                              s.onlineSource
                                                  ? Icons.cloud_done_outlined
                                                  : s.source == 'manual'
                                                  ? Icons.file_present_outlined
                                                  : Icons.science_outlined,
                                              size: 16,
                                            ),
                                            label: Text(s.t(s.source)),
                                            side: BorderSide.none,
                                            backgroundColor:
                                                scheme.secondaryContainer,
                                          ),
                                          Chip(
                                            avatar: const Icon(
                                              Icons.offline_pin_outlined,
                                              size: 16,
                                            ),
                                            label: Text(
                                              s.t(
                                                s.diary != null && s.canRemember
                                                    ? 'cachedDiary'
                                                    : 'currentSession',
                                              ),
                                            ),
                                            side: BorderSide.none,
                                            backgroundColor:
                                                scheme.surfaceContainerLow,
                                          ),
                                        ],
                                      ),
                                    ),
                                  IconButton(
                                    key: const ValueKey('profile-open'),
                                    tooltip: s.t('profile'),
                                    onPressed: s.busy ? null : profile,
                                    icon: const Icon(
                                      Icons.account_circle_outlined,
                                    ),
                                  ),
                                  s.busy || working
                                      ? ExpressiveLoader(
                                          size: 48,
                                          animated: s.animations,
                                          label: s.t('refresh'),
                                        )
                                      : IconButton(
                                          tooltip: s.t('refresh'),
                                          onPressed: () => action(s.refresh),
                                          icon: const Icon(Icons.sync),
                                        ),
                                  const Padding(
                                    padding: EdgeInsets.only(left: 8),
                                    child: SchoolHubAvatar(),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                        if (!rail)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              s.t(s.source),
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        SyncStatus(store: s, refresh: () => action(s.refresh)),
                        if (s.vault != null && !s.canRemember)
                          ExpansionTile(
                            key: const ValueKey('session-only-warning'),
                            leading: const Icon(Icons.lock_outline),
                            title: Text(
                              s.t('sessionOnlyTitle'),
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                            childrenPadding: const EdgeInsets.fromLTRB(
                              16,
                              0,
                              16,
                              8,
                            ),
                            children: [
                              Text(s.t('sessionOnlyHint')),
                              TextButton.icon(
                                onPressed: working || s.busy
                                    ? null
                                    : () => action(s.unlockStorage),
                                icon: const Icon(Icons.lock_open),
                                label: Text(s.t('unlockStorage')),
                              ),
                            ],
                          ),
                        if (s.source == 'kundelik' &&
                            s.diary?.educationAvailable == false)
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 8,
                            ),
                            child: Text(
                              s.t('kundelikScopeHint'),
                              key: const ValueKey('kundelik-profile-scope'),
                              style: Theme.of(context).textTheme.labelMedium,
                            ),
                          ),
                        Expanded(
                          child:
                              s.diary == null && selected != 5 && selected != 4
                              ? _welcome(context)
                              : Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: width < 600 ? 16 : 32,
                                  ),
                                  child: PageEntrance(
                                    key: ValueKey((
                                      selected,
                                      s.source,
                                      s.sourcePath,
                                    )),
                                    child: pages[selected],
                                  ),
                                ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _welcome(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SchoolHubAvatar(size: 100),
            const SizedBox(height: 32),
            Text(
              s.t('welcome'),
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium,
            ),
            const SizedBox(height: 16),
            Text(s.t('welcomeHint'), textAlign: TextAlign.center),
            const SizedBox(height: 28),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              alignment: WrapAlignment.center,
              children: [
                FilledButton.icon(
                  key: const ValueKey('welcome-profile'),
                  onPressed: profile,
                  icon: const Icon(Icons.account_circle_outlined),
                  label: Text(s.t('profile')),
                ),
                OutlinedButton.icon(
                  onPressed: import,
                  icon: const Icon(Icons.file_upload_outlined),
                  label: Text(s.t('import')),
                ),
                FilledButton.tonalIcon(
                  key: const ValueKey('load-demo'),
                  onPressed: () => action(s.demo),
                  icon: const Icon(Icons.science_outlined),
                  label: Text(s.t('loadDemo')),
                ),
              ],
            ),
            const SizedBox(height: 28),
            Text(
              s.t('apiBlocked'),
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ],
        ),
      ),
    ),
  );
}
