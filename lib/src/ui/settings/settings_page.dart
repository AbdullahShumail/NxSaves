import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../core/errors.dart';
import '../../core/models.dart';
import '../../services/app_services.dart';
import '../theme.dart';
import '../widgets/common.dart';

const kAppVersion = '1.2.1';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final services = Services.of(context);
    final settings = services.settings;
    final remote = settings.engine == EngineKind.remote;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 32),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              children: [
                Row(
                  children: [
                    RoundIconButton(
                      icon: Icons.arrow_back_rounded,
                      tooltip: 'Back',
                      size: 42,
                      onTap: () => Navigator.of(context).maybePop(),
                    ),
                    const SizedBox(width: 14),
                    Text('Settings', style: context.text.headlineSmall?.copyWith(fontSize: 26)),
                  ],
                ),
                const SizedBox(height: 26),
                if (remote) _ServerCard(services: services),
                if (services.android != null && !remote) _InstagramCard(services: services),
                const SizedBox(height: 28),
                Center(
                  child: Text(
                    'NxSaves Riyo $kAppVersion',
                    style: TextStyle(color: context.nx.muted, fontSize: 12.5, fontWeight: FontWeight.w600),
                  ),
                ),
              ]
                  .animate(interval: 60.ms)
                  .fadeIn(duration: 350.ms)
                  .slideY(begin: 0.12, curve: Curves.easeOutCubic),
            ),
          ),
        ),
      ),
    );
  }
}

class _ServerCard extends StatefulWidget {
  const _ServerCard({required this.services});

  final AppServices services;

  @override
  State<_ServerCard> createState() => _ServerCardState();
}

class _ServerCardState extends State<_ServerCard> {
  late final _url = TextEditingController(text: widget.services.settings.serverUrl);
  late final _token = TextEditingController(text: widget.services.settings.serverToken);
  bool _showToken = false;
  bool _testing = false;
  bool? _ok;
  String? _message;

  @override
  void initState() {
    super.initState();
    _url.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _connect() async {
    FocusScope.of(context).unfocus();
    final settings = widget.services.settings;
    settings.serverUrl = _url.text;
    settings.serverToken = _token.text;
    setState(() {
      _testing = true;
      _ok = null;
      _message = null;
    });
    try {
      final health = await widget.services.remote.health();
      _ok = health['ffmpeg'] != false;
      _message = _ok! ? 'Connected' : "Connected, but the server isn't fully set up";
    } on EngineException catch (e) {
      _ok = false;
      _message = e.message;
    } finally {
      if (mounted) setState(() => _testing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final nx = context.nx;
    return NxCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Server', style: context.text.titleMedium),
          const SizedBox(height: 14),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              hintText: 'Address',
              prefixIcon: Icon(Icons.public_rounded),
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _token,
            obscureText: !_showToken,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _connect(),
            decoration: InputDecoration(
              hintText: 'Token',
              prefixIcon: const Icon(Icons.key_rounded),
              suffixIcon: IconButton(
                icon: Icon(_showToken ? Icons.visibility_off_rounded : Icons.visibility_rounded, color: nx.muted),
                onPressed: () => setState(() => _showToken = !_showToken),
              ),
            ),
          ),
          const SizedBox(height: 16),
          AccentButton(
            label: 'Connect',
            icon: Icons.bolt_rounded,
            height: 54,
            loading: _testing,
            onPressed: _url.text.trim().isEmpty ? null : _connect,
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            child: _message == null
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Row(
                      children: [
                        Icon(
                          _ok == true ? Icons.check_circle_rounded : Icons.error_rounded,
                          color: _ok == true ? NxColors.green : NxColors.red,
                          size: 20,
                        ).animate(key: ValueKey(_message)).scale(curve: Curves.elasticOut, duration: 600.ms),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            _message!,
                            style: TextStyle(fontWeight: FontWeight.w700, color: _ok == true ? NxColors.green : nx.text),
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _InstagramCard extends StatefulWidget {
  const _InstagramCard({required this.services});

  final AppServices services;

  @override
  State<_InstagramCard> createState() => _InstagramCardState();
}

class _InstagramCardState extends State<_InstagramCard> {
  bool _busy = false;

  Future<void> _signIn() async {
    setState(() => _busy = true);
    final ok = await widget.services.signInToInstagram();
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) showSnack(context, 'Signed in to Instagram');
  }

  Future<void> _signOut() async {
    await widget.services.signOutOfInstagram();
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final nx = context.nx;
    final signedIn = widget.services.settings.instagramSignedIn;
    return NxCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Instagram', style: context.text.titleMedium)),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 250),
                child: Text(
                  signedIn ? 'Signed in' : 'Not signed in',
                  key: ValueKey(signedIn),
                  style: TextStyle(
                    color: signedIn ? NxColors.green : nx.muted,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            signedIn
                ? 'Instagram downloads use your account, so Instagram doesn’t block them.'
                : 'If Instagram says a post needs an account, sign in once. Your password goes only to Instagram.',
            style: TextStyle(color: nx.muted, fontSize: 13, height: 1.35, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 14),
          if (signedIn)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: _signOut, child: const Text('Sign out')),
            )
          else
            AccentButton(
              label: 'Sign in to Instagram',
              icon: Icons.login_rounded,
              height: 54,
              loading: _busy,
              onPressed: _signIn,
            ),
        ],
      ),
    );
  }
}
