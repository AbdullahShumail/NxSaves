import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../core/format.dart';
import '../../core/links.dart';
import '../../core/models.dart';
import '../../services/app_services.dart';
import '../settings/settings_page.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'home_controller.dart';
import 'link_sheet.dart';
import 'tiles.dart';

/// The whole app on one screen: a link bar, what's downloading and what's saved.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final AppServices _services = Services.of(context);
  late final HomeController _controller = HomeController(_services);
  final _input = TextEditingController();
  final _focus = FocusNode();
  StreamSubscription<String>? _shareSub;
  StreamSubscription<LibraryItem>? _doneSub;
  StreamSubscription<DownloadTask>? _failSub;
  bool _sheetOpen = false;

  @override
  void initState() {
    super.initState();
    _input.addListener(() => setState(() {}));
    _focus.addListener(() => setState(() {}));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_doneSub != null) return;
    _doneSub = _services.downloads.completed.listen(_onCompleted);
    _failSub = _services.downloads.failed.listen(_onFailed);
    final android = _services.android;
    if (android != null) {
      _shareSub = android.sharedText.listen(_onShared);
      android.takePendingShare().then((text) {
        if (text != null) _onShared(text);
      });
    }
  }

  @override
  void dispose() {
    _shareSub?.cancel();
    _doneSub?.cancel();
    _failSub?.cancel();
    _controller.dispose();
    _input.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _onShared(String text) {
    final url = extractUrl(text);
    if (url == null || !mounted) return;
    Navigator.of(context).popUntil((route) => route.isFirst || route is ModalBottomSheetRoute);
    _input.text = url;
    _submit();
  }

  void _onCompleted(LibraryItem item) {
    if (!mounted) return;
    HapticFeedback.lightImpact();
    showImagePopup(context, asset: 'assets/images/done.jpg', caption: 'Saved!');
    showSnack(context, 'Saved  ·  ${item.title}', actionLabel: 'Open', onAction: () => _services.library.open(item));
  }

  void _onFailed(DownloadTask task) {
    if (!mounted) return;
    HapticFeedback.heavyImpact();
    showImagePopup(context, asset: 'assets/images/error.jpg', caption: "Couldn't download", glitch: true);
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim();
    if (!mounted) return;
    if (text == null || text.isEmpty || extractUrl(text) == null) {
      showSnack(context, 'Copy a link first');
      return;
    }
    _input.text = extractUrl(text)!;
    _submit();
  }

  void _submit() {
    final text = _input.text.trim();
    if (text.isEmpty) return;
    _focus.unfocus();
    _controller.fetch(text);
    _openSheet();
  }

  Future<void> _openSheet() async {
    if (_sheetOpen) return;
    _sheetOpen = true;
    final queued = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => LinkSheet(
        controller: _controller,
        onOpenSettings: _openSettings,
        onInstagramSignIn: _services.signInToInstagram,
      ),
    );
    _sheetOpen = false;
    if (queued == true) _input.clear();
    _controller.reset();
  }

  void _openSettings() {
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SettingsPage()));
  }

  @override
  Widget build(BuildContext context) {
    final downloads = _services.downloads;
    final library = _services.library;
    final settings = _services.settings;
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: (context.isDark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark).copyWith(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
      ),
      child: PopScope(
        canPop: false,
        // Keep the app (and its downloads) alive instead of closing it.
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _services.android?.moveToBackground();
        },
        child: Scaffold(
          body: _Backdrop(
            child: GestureDetector(
              onTap: () => _focus.unfocus(),
              behavior: HitTestBehavior.translucent,
              child: ListenableBuilder(
                listenable: Listenable.merge([downloads, library, settings]),
                builder: (context, _) {
                  final tasks = downloads.tasks;
                  final items = library.items;
                  final needsServer = settings.engine == EngineKind.remote && !settings.serverConfigured;
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 620),
                      child: CustomScrollView(
                        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                        slivers: [
                          SliverSafeArea(
                            bottom: false,
                            sliver: SliverPadding(
                              padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
                              sliver: SliverList.list(
                                children: [
                                  _Header(onSettings: _openSettings, attention: needsServer)
                                      .animate()
                                      .fadeIn(duration: 400.ms)
                                      .slideY(begin: -0.2, curve: Curves.easeOutCubic),
                                  const SizedBox(height: 28),
                                  _Greeting(
                                    saved: items.length,
                                    bytes: items.fold<int>(0, (sum, i) => sum + i.sizeBytes),
                                    active: downloads.activeCount,
                                  ),
                                  const SizedBox(height: 22),
                                  _LinkBar(
                                    controller: _input,
                                    focusNode: _focus,
                                    onPaste: _paste,
                                    onSubmit: _submit,
                                  )
                                      .animate()
                                      .fadeIn(delay: 90.ms, duration: 450.ms)
                                      .slideY(begin: 0.25, curve: Curves.easeOutCubic),
                                  AnimatedSize(
                                    duration: const Duration(milliseconds: 300),
                                    curve: Curves.easeOutCubic,
                                    child: needsServer
                                        ? Padding(
                                            padding: const EdgeInsets.only(top: 14),
                                            child: _ServerBanner(onTap: _openSettings),
                                          )
                                        : const SizedBox(width: double.infinity),
                                  ),
                                  const SizedBox(height: 30),
                                ],
                              ),
                            ),
                          ),
                          if (tasks.isNotEmpty)
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(horizontal: 20),
                              sliver: SliverToBoxAdapter(child: SectionLabel('Downloading', count: tasks.length)),
                            ),
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            sliver: AnimatedSliverItems<DownloadTask>(
                              items: tasks,
                              idOf: (t) => t.id,
                              itemBuilder: (context, task) => Padding(
                                padding: const EdgeInsets.only(bottom: 10),
                                child: TaskTile(task: task, downloads: downloads),
                              ),
                            ),
                          ),
                          if (tasks.isNotEmpty) const SliverToBoxAdapter(child: SizedBox(height: 20)),
                          if (items.isNotEmpty)
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(horizontal: 20),
                              sliver: SliverToBoxAdapter(
                                child: const SectionLabel('Saved').animate().fadeIn(delay: 160.ms, duration: 400.ms),
                              ),
                            ),
                          SliverPadding(
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            sliver: AnimatedSliverItems<LibraryItem>(
                              items: items,
                              idOf: (i) => i.id,
                              itemBuilder: (context, item) => SavedTile(item: item, library: library),
                            ),
                          ),
                          if (tasks.isEmpty && items.isEmpty)
                            const SliverFillRemaining(hasScrollBody: false, child: _EmptyState()),
                          SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The night-street artwork behind the home screen: drifts slowly and fades into the
/// background color so the text on top stays readable.
class _Backdrop extends StatelessWidget {
  const _Backdrop({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bg = context.nx.background;
    return Stack(
      children: [
        Positioned.fill(
          child: Image.asset('assets/images/background.jpg', fit: BoxFit.cover, alignment: const Alignment(-0.3, 0))
              .animate(onPlay: (c) => c.repeat(reverse: true))
              .scaleXY(begin: 1, end: 1.1, duration: 16.seconds, curve: Curves.easeInOut)
              .animate()
              .fadeIn(duration: 900.ms),
        ),
        Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  bg.withValues(alpha: 0.6),
                  bg.withValues(alpha: 0.1),
                  bg.withValues(alpha: 0.35),
                  bg.withValues(alpha: 0.92),
                ],
                stops: const [0, 0.3, 0.72, 1],
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// Time-of-day greeting with a few live numbers about the library.
class _Greeting extends StatelessWidget {
  const _Greeting({required this.saved, required this.bytes, required this.active});

  final int saved;
  final int bytes;
  final int active;

  @override
  Widget build(BuildContext context) {
    final nx = context.nx;
    final hour = DateTime.now().hour;
    final hello = hour < 5
        ? 'Up late?'
        : hour < 12
            ? 'Good morning'
            : hour < 17
                ? 'Good afternoon'
                : 'Good evening';
    final chips = <(IconData, String)>[
      if (saved > 0) (Icons.video_library_rounded, '$saved saved'),
      if (bytes > 0) (Icons.sd_storage_rounded, formatBytes(bytes, decimals: 0)),
      if (active > 0) (Icons.downloading_rounded, '$active downloading'),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(hello, style: context.text.headlineLarge?.copyWith(fontSize: 34, height: 1.05))
            .animate()
            .fadeIn(delay: 120.ms, duration: 500.ms)
            .slideX(begin: -0.08, curve: Curves.easeOutCubic),
        const SizedBox(height: 4),
        Text(
          'What are we saving today?',
          style: TextStyle(color: nx.text.withValues(alpha: 0.75), fontSize: 16, fontWeight: FontWeight.w600),
        ).animate().fadeIn(delay: 260.ms, duration: 500.ms),
        if (chips.isNotEmpty) const SizedBox(height: 14),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (i, (icon, label)) in chips.indexed)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                decoration: BoxDecoration(
                  color: nx.card.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: nx.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 15, color: nx.accent),
                    const SizedBox(width: 6),
                    Text(label, style: TextStyle(color: nx.text, fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ],
                ),
              )
                  .animate()
                  .fadeIn(delay: (360 + 80 * i).ms, duration: 350.ms)
                  .scaleXY(begin: 0.7, end: 1, curve: Curves.easeOutBack, duration: 450.ms),
          ],
        ),
      ],
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.onSettings, required this.attention});

  final VoidCallback onSettings;
  final bool attention;

  @override
  Widget build(BuildContext context) {
    final nx = context.nx;
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(
            color: nx.accent,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [BoxShadow(color: nx.accent.withValues(alpha: 0.35), blurRadius: 16)],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: Image.asset('assets/images/logo.jpg', fit: BoxFit.cover),
          ),
        )
            .animate()
            .scaleXY(begin: 0.4, end: 1, duration: 700.ms, curve: Curves.elasticOut)
            .animate(onPlay: (c) => c.repeat(reverse: true), delay: 900.ms)
            .scaleXY(begin: 1, end: 1.06, duration: 1800.ms, curve: Curves.easeInOut),
        const SizedBox(width: 12),
        Expanded(
          child: Text.rich(
            TextSpan(
              text: 'NxSaves',
              children: [TextSpan(text: ' Riyo', style: TextStyle(color: nx.accent))],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: context.text.headlineSmall?.copyWith(fontSize: 26),
          ),
        ),
        const SizedBox(width: 12),
        Stack(
          clipBehavior: Clip.none,
          children: [
            RoundIconButton(icon: Icons.tune_rounded, tooltip: 'Settings', onTap: onSettings, size: 42),
            if (attention)
              Positioned(
                right: 2,
                top: 2,
                child: Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: NxColors.amber,
                    shape: BoxShape.circle,
                    border: Border.all(color: nx.background, width: 2),
                  ),
                ).animate(onPlay: (c) => c.repeat(reverse: true)).scaleXY(begin: 0.8, end: 1.15, duration: 900.ms),
              ),
          ],
        ),
      ],
    );
  }
}

/// The link field. Empty: a Paste button. With text: a go arrow.
class _LinkBar extends StatelessWidget {
  const _LinkBar({required this.controller, required this.focusNode, required this.onPaste, required this.onSubmit});

  final TextEditingController controller;
  final FocusNode focusNode;
  final VoidCallback onPaste;
  final VoidCallback onSubmit;

  @override
  Widget build(BuildContext context) {
    final nx = context.nx;
    final empty = controller.text.trim().isEmpty;
    final focused = focusNode.hasFocus;
    // Frosted glass over the background art.
    return ClipRRect(
      borderRadius: BorderRadius.circular(22),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
          height: 68,
          padding: const EdgeInsets.only(left: 18, right: 8),
          decoration: BoxDecoration(
            color: nx.card.withValues(alpha: 0.62),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: focused ? nx.accent : nx.border, width: focused ? 1.6 : 1),
          ),
          child: Row(
            children: [
              Icon(Icons.link_rounded, color: nx.muted, size: 22),
              const SizedBox(width: 12),
              Expanded(
                child: TextField(
                  key: const ValueKey('linkField'),
                  controller: controller,
                  focusNode: focusNode,
                  keyboardType: TextInputType.url,
                  textInputAction: TextInputAction.go,
                  autocorrect: false,
                  enableSuggestions: false,
                  onSubmitted: (_) => onSubmit(),
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                  decoration: const InputDecoration(
                    hintText: 'Paste a link',
                    filled: false,
                    isCollapsed: true,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 260),
                transitionBuilder: (child, animation) => ScaleTransition(
                  scale: CurvedAnimation(parent: animation, curve: Curves.easeOutBack),
                  child: FadeTransition(opacity: animation, child: child),
                ),
                child: empty
                    ? Pressable(
                        key: const ValueKey('paste'),
                        onTap: () {
                          HapticFeedback.selectionClick();
                          onPaste();
                        },
                        child: Container(
                          height: 50,
                          padding: const EdgeInsets.symmetric(horizontal: 18),
                          decoration: BoxDecoration(color: nx.accent, borderRadius: BorderRadius.circular(16)),
                          child: Row(
                            children: [
                              Icon(Icons.content_paste_rounded, color: nx.onAccent, size: 19),
                              const SizedBox(width: 8),
                              Text(
                                'Paste',
                                style: TextStyle(color: nx.onAccent, fontSize: 15.5, fontWeight: FontWeight.w800),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RoundIconButton(
                        key: const ValueKey('fetchButton'),
                        icon: Icons.arrow_forward_rounded,
                        filled: true,
                        size: 50,
                        tooltip: 'Go',
                        onTap: onSubmit,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ServerBanner extends StatelessWidget {
  const _ServerBanner({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final nx = context.nx;
    return Pressable(
      onTap: onTap,
      child: NxCard(
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
        child: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: NxColors.amber.withValues(alpha: 0.16), shape: BoxShape.circle),
              child: const Icon(Icons.dns_rounded, color: NxColors.amber, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text('Connect your server', style: context.text.titleSmall?.copyWith(fontSize: 15))),
            Icon(Icons.chevron_right_rounded, color: nx.muted),
          ],
        ),
      ),
    ).animate().fadeIn(duration: 300.ms).slideY(begin: -0.1);
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState();

  @override
  Widget build(BuildContext context) {
    final nx = context.nx;
    return Padding(
      padding: const EdgeInsets.only(bottom: 80),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 120,
            height: 120,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 120,
                  height: 120,
                  decoration: BoxDecoration(color: nx.field.withValues(alpha: 0.6), shape: BoxShape.circle),
                ).animate(onPlay: (c) => c.repeat(reverse: true)).scaleXY(begin: 0.92, end: 1, duration: 1600.ms),
                Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(color: nx.card, shape: BoxShape.circle, border: Border.all(color: nx.border)),
                ),
                Icon(Icons.arrow_downward_rounded, size: 34, color: nx.text)
                    .animate(onPlay: (c) => c.repeat())
                    .moveY(begin: -14, end: 6, duration: 1300.ms, curve: Curves.easeIn)
                    .fadeIn(duration: 300.ms)
                    .then(delay: 700.ms)
                    .fadeOut(duration: 300.ms),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text('Nothing saved yet', style: context.text.titleMedium?.copyWith(color: nx.muted)),
        ],
      ).animate().fadeIn(delay: 250.ms, duration: 500.ms),
    );
  }
}
