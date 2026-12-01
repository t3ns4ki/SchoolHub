import 'package:material_ui/material_ui.dart';

import '../core/store.dart';
import 'motion.dart';
import 'kundelik_login.dart';

Future<void> showBilimclassLogin(BuildContext context, AppStore store) =>
    _showSchoolLogin(context, store, 'bilimclass');

Future<void> showKundelikLogin(BuildContext context, AppStore store) =>
    showKundelikOfficialLogin(context, store);

Future<void> _showSchoolLogin(
  BuildContext context,
  AppStore store,
  String provider,
) => showDialog<void>(
  context: context,
  barrierDismissible: false,
  builder: (_) => ListenableBuilder(
    listenable: store,
    builder: (_, _) => _SchoolLogin(store: store, provider: provider),
  ),
);

class _SchoolLogin extends StatefulWidget {
  final AppStore store;
  final String provider;
  const _SchoolLogin({required this.store, required this.provider});
  @override
  State<_SchoolLogin> createState() => _SchoolLoginState();
}

class _SchoolLoginState extends State<_SchoolLogin> {
  final login = TextEditingController(), password = TextEditingController();
  final form = GlobalKey<FormState>();
  bool working = false, visible = false, loadingSaved = true, hasSaved = false;
  String? error;
  bool rememberMe = false, rememberPassword = false;
  bool _wasUnlocked = false;
  AppStore get s => widget.store;
  bool get kundelik => widget.provider == 'kundelik';
  String get prefix => kundelik ? 'kundelik' : 'bilim';
  String t(String key) =>
      s.t(kundelik ? key.replaceFirst('bilim', 'kundelik') : key);
  @override
  void initState() {
    super.initState();
    _wasUnlocked = s.canRemember;
    loadSaved();
  }

  @override
  void didUpdateWidget(covariant _SchoolLogin oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_wasUnlocked && !s.canRemember) {
      login.clear();
      password.clear();
      hasSaved = false;
      visible = false;
      rememberMe = false;
      rememberPassword = false;
    }
    _wasUnlocked = s.canRemember;
  }

  Future<void> loadSaved() async {
    try {
      final saved = await (kundelik
          ? s.savedKundelikLogin()
          : s.savedBilimclassLogin());
      final choices = await s.persistenceChoices(widget.provider);
      if (mounted && s.canRemember) {
        rememberMe = choices.$1;
        rememberPassword = choices.$1 && choices.$2;
      }
      if (mounted && saved != null && s.canRemember) {
        login.text = saved.login;
        password.text = saved.password;
        hasSaved = true;
        rememberMe = true;
        rememberPassword = true;
      }
    } catch (_) {
      // Manual input remains available. Saving will report a locked OS vault.
    } finally {
      if (mounted) setState(() => loadingSaved = false);
    }
  }

  Future<void> forgetSaved() async {
    setState(() {
      working = true;
      error = null;
    });
    try {
      await (kundelik
          ? s.forgetSavedKundelikLogin()
          : s.forgetSavedBilimclassLogin());
      if (mounted) {
        login.clear();
        password.clear();
        setState(() => hasSaved = false);
      }
    } catch (e) {
      if (mounted) setState(() => error = s.errorText(e));
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> submit() async {
    if (working || loadingSaved || !form.currentState!.validate()) return;
    setState(() {
      working = true;
      error = null;
    });
    try {
      await (kundelik
          ? s.connectKundelik(
              login.text,
              password.text,
              rememberMe: rememberMe,
              rememberPassword: rememberPassword,
            )
          : s.connectBilimclass(
              login.text,
              password.text,
              rememberMe: rememberMe,
              rememberPassword: rememberPassword,
            ));
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => error = s.errorText(e));
    } finally {
      if (mounted) {
        password.clear();
        setState(() => working = false);
      }
    }
  }

  @override
  void dispose() {
    login.dispose();
    password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !working,
    child: AlertDialog(
      title: Text(t('bilimConnect')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(t('bilimLoginHint')),
                const SizedBox(height: 20),
                TextFormField(
                  key: ValueKey('$prefix-login'),
                  controller: login,
                  enabled: !working && !loadingSaved,
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: t('bilimLogin')),
                  validator: (v) =>
                      v == null || v.trim().isEmpty ? t('bilimBadLogin') : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: ValueKey('$prefix-password'),
                  controller: password,
                  enabled: !working && !loadingSaved,
                  obscureText: !visible,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => submit(),
                  decoration: InputDecoration(
                    labelText: t('bilimPassword'),
                    suffixIcon: IconButton(
                      tooltip: t(
                        visible ? 'bilimHidePassword' : 'bilimShowPassword',
                      ),
                      onPressed: working || loadingSaved
                          ? null
                          : () => setState(() => visible = !visible),
                      icon: Icon(
                        visible
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                    ),
                  ),
                  validator: (v) =>
                      v == null || v.isEmpty ? t('bilimBadLogin') : null,
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  key: const ValueKey('remember-session'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(s.t('rememberMe')),
                  subtitle: Text(s.t('rememberSessionHint')),
                  value: rememberMe,
                  onChanged: working || loadingSaved || !s.canRemember
                      ? null
                      : (value) => setState(() {
                          rememberMe = value ?? false;
                          if (!rememberMe) rememberPassword = false;
                        }),
                ),
                if (rememberMe)
                  CheckboxListTile(
                    key: const ValueKey('remember-password'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.t('rememberPassword')),
                    subtitle: Text(s.t('rememberPasswordHint')),
                    value: rememberPassword,
                    onChanged: working || loadingSaved
                        ? null
                        : (value) =>
                              setState(() => rememberPassword = value ?? false),
                  ),
                if (!s.canRemember) ...[
                  Text(
                    s.t('sessionOnlyHint'),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  TextButton.icon(
                    onPressed: working || loadingSaved
                        ? null
                        : () async {
                            setState(() => working = true);
                            try {
                              await s.unlockStorage();
                              if (login.text.isEmpty && password.text.isEmpty) {
                                await loadSaved();
                              }
                            } catch (e) {
                              if (mounted) {
                                setState(() => error = s.errorText(e));
                              }
                            } finally {
                              if (mounted) setState(() => working = false);
                            }
                          },
                    icon: const Icon(Icons.lock_open_rounded),
                    label: Text(s.t('unlockStorage')),
                  ),
                ],
                if (hasSaved) ...[
                  const SizedBox(height: 12),
                  TextButton(
                    key: ValueKey('$prefix-forget-saved'),
                    onPressed: working || loadingSaved ? null : forgetSaved,
                    child: Text(t('bilimForgetSaved')),
                  ),
                ],
                if (error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    error!,
                    key: ValueKey('$prefix-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                if (working || loadingSaved) ...[
                  const SizedBox(height: 20),
                  Center(
                    child: ExpressiveLoader(
                      size: 52,
                      animated: s.animations,
                      label: s.t('loading'),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Semantics(
                    label: s.t('loading'),
                    child: Column(
                      children: [
                        for (final width in [1.0, .72, .88])
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: FractionallySizedBox(
                              widthFactor: width,
                              child: Container(
                                height: 10,
                                decoration: BoxDecoration(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                ],
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: !s.canCancelBilimclassLogin
              ? null
              : () {
                  kundelik
                      ? s.cancelKundelikLogin()
                      : s.cancelBilimclassLogin();
                  Navigator.of(context).pop();
                },
          child: Text(t('cancel')),
        ),
        FilledButton(
          key: ValueKey('$prefix-submit'),
          onPressed: working || loadingSaved ? null : submit,
          child: Text(t('bilimSignIn')),
        ),
      ],
    ),
  );
}
