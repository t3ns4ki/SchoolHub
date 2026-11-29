import 'package:material_ui/material_ui.dart';

import '../core/store.dart';

Future<void> showBilimclassLogin(BuildContext context, AppStore store) =>
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ListenableBuilder(
        listenable: store,
        builder: (_, _) => _BilimclassLogin(store: store),
      ),
    );

class _BilimclassLogin extends StatefulWidget {
  final AppStore store;
  const _BilimclassLogin({required this.store});
  @override
  State<_BilimclassLogin> createState() => _BilimclassLoginState();
}

class _BilimclassLoginState extends State<_BilimclassLogin> {
  final login = TextEditingController(), password = TextEditingController();
  final form = GlobalKey<FormState>();
  bool working = false, visible = false, loadingSaved = true, hasSaved = false;
  String? error;
  AppStore get s => widget.store;
  @override
  void initState() {
    super.initState();
    loadSaved();
  }

  Future<void> loadSaved() async {
    try {
      final saved = await s.savedBilimclassLogin();
      if (mounted && saved != null) {
        login.text = saved.login;
        password.text = saved.password;
        hasSaved = true;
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
      await s.forgetSavedBilimclassLogin();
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
      await s.connectBilimclass(login.text, password.text);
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
      title: Text(s.t('bilimConnect')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.t('bilimLoginHint')),
                const SizedBox(height: 20),
                TextFormField(
                  key: const ValueKey('bilim-login'),
                  controller: login,
                  enabled: !working && !loadingSaved,
                  autofocus: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.next,
                  decoration: InputDecoration(labelText: s.t('bilimLogin')),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? s.t('bilimBadLogin')
                      : null,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  key: const ValueKey('bilim-password'),
                  controller: password,
                  enabled: !working && !loadingSaved,
                  obscureText: !visible,
                  autocorrect: false,
                  enableSuggestions: false,
                  textInputAction: TextInputAction.done,
                  onFieldSubmitted: (_) => submit(),
                  decoration: InputDecoration(
                    labelText: s.t('bilimPassword'),
                    suffixIcon: IconButton(
                      tooltip: s.t(
                        visible ? 'bilimHidePassword' : 'bilimShowPassword',
                      ),
                      onPressed: working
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
                      v == null || v.isEmpty ? s.t('bilimBadLogin') : null,
                ),
                if (hasSaved) ...[
                  const SizedBox(height: 12),
                  TextButton(
                    key: const ValueKey('bilim-forget-saved'),
                    onPressed: working || loadingSaved ? null : forgetSaved,
                    child: Text(s.t('bilimForgetSaved')),
                  ),
                ],
                if (error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    error!,
                    key: const ValueKey('bilim-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                if (working || loadingSaved) ...[
                  const SizedBox(height: 20),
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
                  s.cancelBilimclassLogin();
                  Navigator.of(context).pop();
                },
          child: Text(s.t('cancel')),
        ),
        FilledButton(
          key: const ValueKey('bilim-submit'),
          onPressed: working || loadingSaved ? null : submit,
          child: Text(s.t('bilimSignIn')),
        ),
      ],
    ),
  );
}
