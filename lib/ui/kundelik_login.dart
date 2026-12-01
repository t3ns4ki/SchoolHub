import 'package:material_ui/material_ui.dart';
import '../core/store.dart';
import '../data/kundelik.dart';

Future<void> showKundelikOfficialLogin(BuildContext context, AppStore store) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _OfficialLogin(store),
    );

class _OfficialLogin extends StatefulWidget {
  final AppStore store;
  const _OfficialLogin(this.store);
  @override
  State<_OfficialLogin> createState() => _OfficialLoginState();
}

class _OfficialLoginState extends State<_OfficialLogin> {
  bool working = false, remember = false;
  String? error;
  AppStore get s => widget.store;
  Future<void> submit() async {
    setState(() {
      working = true;
      error = null;
    });
    try {
      await s.connectKundelikOfficial(rememberMe: remember && s.canRemember);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => error = s.errorText(e));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !working,
    child: ListenableBuilder(
      listenable: s,
      builder: (_, _) => AlertDialog(
        title: Text(s.t('kundelikConnect')),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.verified_user_outlined, size: 42),
                const SizedBox(height: 16),
                Text(s.t('kundelikOfficialHint')),
                const SizedBox(height: 12),
                Text(
                  s.t(
                    s.kundelikConfigured
                        ? 'kundelikRegistrationReady'
                        : 'kundelikRegistrationRequired',
                  ),
                ),
                TextButton.icon(
                  onPressed: working || s.busy
                      ? null
                      : () async {
                          await showKundelikConfiguration(context, s);
                          if (mounted) setState(() {});
                        },
                  icon: const Icon(Icons.settings_outlined),
                  label: Text(s.t('kundelikConfigure')),
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: remember && s.canRemember,
                  onChanged: working || !s.canRemember
                      ? null
                      : (v) => setState(() => remember = v ?? false),
                  title: Text(s.t('rememberMe')),
                  subtitle: Text(s.t('rememberSessionHint')),
                ),
                if (!s.canRemember) Text(s.t('sessionOnlyHint')),
                if (working) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  Text(s.t('kundelikBrowserWaiting')),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      error!,
                      key: const ValueKey('kundelik-error'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: working
                ? (s.canCancelKundelikLogin ? s.cancelKundelikLogin : null)
                : () => Navigator.pop(context),
            child: Text(s.t('cancel')),
          ),
          FilledButton.icon(
            key: const ValueKey('kundelik-submit'),
            onPressed: working || !s.kundelikConfigured ? null : submit,
            icon: const Icon(Icons.open_in_browser),
            label: Text(s.t('kundelikBrowserLogin')),
          ),
        ],
      ),
    ),
  );
}

Future<void> showKundelikConfiguration(BuildContext context, AppStore store) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _RegistrationDialog(store),
    );

class _RegistrationDialog extends StatefulWidget {
  final AppStore store;
  const _RegistrationDialog(this.store);
  @override
  State<_RegistrationDialog> createState() => _RegistrationDialogState();
}

class _RegistrationDialogState extends State<_RegistrationDialog> {
  final id = TextEditingController(),
      secret = TextEditingController(),
      redirect = TextEditingController();
  bool save = false, working = false;
  String? error;
  AppStore get s => widget.store;
  Future<void> apply({bool forget = false}) async {
    setState(() {
      working = true;
      error = null;
    });
    try {
      final config = forget
          ? null
          : KundelikRegistration(
              id.text.trim(),
              secret.text.trim(),
              Uri.parse(redirect.text.trim()),
            );
      await s.configureKundelik(config, save: save && !forget);
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? s.t('kundelikRegistrationInvalid')
              : s.errorText(e),
        );
      }
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  @override
  void dispose() {
    id.clear();
    secret.clear();
    redirect.clear();
    id.dispose();
    secret.dispose();
    redirect.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !working,
    child: AlertDialog(
      title: Text(s.t('kundelikConfigure')),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(s.t('kundelikRegistrationHelp')),
              const SizedBox(height: 16),
              TextField(
                controller: id,
                enabled: !working,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(labelText: s.t('kundelikClientId')),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: secret,
                enabled: !working,
                obscureText: true,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: s.t('kundelikClientSecret'),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: redirect,
                enabled: !working,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(labelText: s.t('kundelikRedirect')),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: save,
                onChanged: working || !s.canRemember
                    ? null
                    : (v) => setState(() => save = v ?? false),
                title: Text(s.t('kundelikSaveRegistration')),
                subtitle: Text(s.t('rememberSessionHint')),
              ),
              if (error != null)
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: working ? null : () => Navigator.pop(context),
          child: Text(s.t('cancel')),
        ),
        if (s.kundelikConfigured)
          TextButton(
            onPressed: working ? null : () => apply(forget: true),
            child: Text(s.t('kundelikForgetRegistration')),
          ),
        FilledButton(
          onPressed: working ? null : apply,
          child: Text(s.t('save')),
        ),
      ],
    ),
  );
}
