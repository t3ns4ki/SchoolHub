import 'package:material_ui/material_ui.dart';
import '../core/store.dart';
import 'bilimclass_login.dart';
import 'expressive.dart';
import 'motion.dart';

Future<void> showSchoolProfile(BuildContext context, AppStore store) =>
    showDialog<void>(
      context: context,
      builder: (_) => ListenableBuilder(
        listenable: store,
        builder: (dialogContext, _) => Dialog(
          child: SizedBox(
            width: 800,
            height: MediaQuery.sizeOf(dialogContext).width >= 760
                ? (MediaQuery.sizeOf(dialogContext).height * .84).clamp(
                    0.0,
                    560.0,
                  )
                : MediaQuery.sizeOf(dialogContext).height * .84,
            child: _ProfileContent(
              store: store,
              onLogin: (provider) async {
                await store.rememberPlatform(provider);
                if (!dialogContext.mounted || !context.mounted) return;
                Navigator.pop(dialogContext);
                await (provider == 'kundelik'
                    ? showKundelikLogin(context, store)
                    : showBilimclassLogin(context, store));
              },
            ),
          ),
        ),
      ),
    );

class _ProfileContent extends StatefulWidget {
  final AppStore store;
  final Future<void> Function(String) onLogin;
  const _ProfileContent({required this.store, required this.onLogin});
  @override
  State<_ProfileContent> createState() => _ProfileContentState();
}

class _ProfileContentState extends State<_ProfileContent> {
  String? error;
  bool working = false;
  AppStore get s => widget.store;
  Future<void> run(Future<void> Function() action) async {
    if (working) return;
    try {
      setState(() {
        error = null;
        working = true;
      });
      await action();
    } catch (e) {
      if (mounted) setState(() => error = s.errorText(e));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                s.t('profile'),
                style: Theme.of(context).textTheme.headlineMedium,
              ),
            ),
            IconButton(
              onPressed: (s.busy || working)
                  ? null
                  : () => Navigator.pop(context),
              tooltip: s.t('close'),
              icon: const Icon(Icons.close),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Text(s.t('choosePlatform')),
        if (error != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(
              error!,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
        if (s.vaultLocked)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.t('vaultLocked')),
                FilledButton.tonalIcon(
                  onPressed: (s.busy || working)
                      ? null
                      : () => run(s.unlockStorage),
                  icon: const Icon(Icons.lock_open_rounded),
                  label: Text(s.t('unlockStorage')),
                ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final cards = [
                for (final provider in [
                  s.lastProvider,
                  ...[
                    'kundelik',
                    'bilimclass',
                  ].where((p) => p != s.lastProvider),
                ])
                  _PlatformCard(
                    store: s,
                    enabled: !working,
                    provider: provider,
                    onLogin: () => run(() => widget.onLogin(provider)),
                    onOpen: () => run(() async {
                      await s.selectPlatform(provider);
                      if (context.mounted) Navigator.pop(context);
                    }),
                    onLogout: () => run(() async {
                      final confirmed = await showDialog<bool>(
                        context: context,
                        builder: (c) => AlertDialog(
                          title: Text(s.t('signOut')),
                          content: Text(s.t('signOutHint')),
                          actions: [
                            TextButton(
                              onPressed: () => Navigator.pop(c, false),
                              child: Text(s.t('cancel')),
                            ),
                            FilledButton(
                              onPressed: () => Navigator.pop(c, true),
                              child: Text(s.t('signOut')),
                            ),
                          ],
                        ),
                      );
                      if (confirmed == true) {
                        await s.selectPlatform(provider);
                        await s.disconnectAccount();
                      }
                    }),
                  ),
              ];
              return SingleChildScrollView(
                child: box.maxWidth < 620
                    ? Column(
                        children: [
                          cards[0],
                          const SizedBox(height: 16),
                          cards[1],
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: cards[0]),
                          const SizedBox(width: 16),
                          Expanded(child: cards[1]),
                        ],
                      ),
              );
            },
          ),
        ),
      ],
    ),
  );
}

class _PlatformCard extends StatelessWidget {
  final AppStore store;
  final String provider;
  final bool enabled;
  final VoidCallback onLogin, onOpen, onLogout;
  const _PlatformCard({
    required this.store,
    required this.provider,
    this.enabled = true,
    required this.onLogin,
    required this.onOpen,
    required this.onLogout,
  });
  @override
  Widget build(BuildContext context) {
    final s = store, c = Theme.of(context).colorScheme;
    final account = s.platformAccounts[provider];
    final selected =
        s.source == provider ||
        (s.source == 'empty' && s.lastProvider == provider);
    final expressive = ExpressiveTheme.of(context);
    final duration = s.animations && !MediaQuery.disableAnimationsOf(context)
        ? const Duration(milliseconds: 260)
        : Duration.zero;
    return MotionItem(
      child: AnimatedContainer(
        duration: duration,
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: selected ? c.primaryContainer : c.surfaceContainerLow,
          borderRadius: BorderRadius.only(
            topLeft: const Radius.circular(32),
            topRight: Radius.circular(provider == 'kundelik' ? 12 : 32),
            bottomLeft: const Radius.circular(20),
            bottomRight: const Radius.circular(32),
          ),
          border: Border.all(
            color: selected ? c.primary : c.outlineVariant,
            width: selected ? 2 : 1,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('platform-card-$provider'),
            borderRadius: BorderRadius.circular(28),
            onTap: (s.busy || !enabled)
                ? null
                : account == null
                ? onLogin
                : onOpen,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AnimatedContainer(
                    duration: duration,
                    width: 88,
                    height: 88,
                    padding: const EdgeInsets.all(12),
                    decoration: expressive
                        ? ShapeDecoration(
                            color: c.surface,
                            shape: MaterialShapeBorder(
                              shape: selected
                                  ? (provider == 'kundelik'
                                        ? MaterialShapes.flower
                                        : MaterialShapes.clover4Leaf)
                                  : (provider == 'kundelik'
                                        ? MaterialShapes.circle
                                        : MaterialShapes.cookie6Sided),
                            ),
                          )
                        : BoxDecoration(
                            color: c.surface,
                            borderRadius: BorderRadius.circular(24),
                          ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: Image.asset(
                        'assets/platforms/$provider.png',
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    provider == 'kundelik' ? 'Күнделік' : 'BilimClass',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 8),
                  AnimatedSwitcher(
                    duration: duration,
                    child: Text(
                      s.t(
                        s.connectedTo(provider)
                            ? 'platformSession'
                            : account != null
                            ? 'platformOffline'
                            : 'platformNoAccount',
                      ),
                      key: ValueKey((
                        provider,
                        s.connectedTo(provider),
                        account != null,
                      )),
                    ),
                  ),
                  if (account != null) ...[
                    const SizedBox(height: 14),
                    Text(
                      account.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text('${account.school} · ${account.group}'),
                  ],
                  const SizedBox(height: 20),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (account != null)
                        FilledButton.icon(
                          key: ValueKey('platform-open-$provider'),
                          onPressed: (s.busy || !enabled) ? null : onOpen,
                          icon: const Icon(Icons.arrow_forward),
                          label: Text(s.t('platformSwitch')),
                        ),
                      TextButton.icon(
                        key: ValueKey('platform-login-$provider'),
                        onPressed: (s.busy || !enabled) ? null : onLogin,
                        icon: const Icon(Icons.login),
                        label: Text(
                          s.t(account != null ? 'signInAgain' : 'signIn'),
                        ),
                      ),
                      if (account != null)
                        TextButton.icon(
                          key: ValueKey('platform-logout-$provider'),
                          onPressed: (s.busy || !enabled) ? null : onLogout,
                          icon: const Icon(Icons.logout),
                          label: Text(s.t('signOut')),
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
}
