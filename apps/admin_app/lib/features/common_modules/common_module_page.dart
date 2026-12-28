import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../routing/admin_routes.dart';
import '../../shell/admin_refresh_provider.dart';
import 'common_modules.dart';

/// One HRM, TMS or Sales & Marketing page. The page itself is the real one, in a
/// frame of Corporate Travels, which checks the access again on its own server.
/// The same frame stays while the person moves between these pages.
class CommonModulePage extends ConsumerStatefulWidget {
  const CommonModulePage({required this.pageId, super.key});

  final String pageId;

  @override
  ConsumerState<CommonModulePage> createState() => _CommonModulePageState();
}

class _CommonModulePageState extends ConsumerState<CommonModulePage> {
  int _attempt = 0;

  /// Asks for the menu again and loads the frame from the start.
  void _tryAgain() {
    unawaited(ref.read(commonModulesProvider.notifier).reload());
    setState(() => _attempt++);
  }

  @override
  Widget build(BuildContext context) {
    final menu = ref.watch(commonModulesProvider);
    if (!menu.loaded) return const Center(child: CircularProgressIndicator());
    if (menu.enabled && !menu.available && menu.modules.isNotEmpty) {
      return _Unavailable(onTryAgain: _tryAgain);
    }
    final url = menu.frameUrl;
    if (url == null || menu.page(widget.pageId) == null) {
      // The address of a module (shown while Corporate Travels was down): it is
      // back now, so go to its first page.
      for (final module in menu.modules) {
        if (module.id == widget.pageId && module.pages.isNotEmpty) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) context.go(AdminRoutes.commonOf(module.pages.first.id));
          });
          return const Center(child: CircularProgressIndicator());
        }
      }
      return const AbraStateView(kind: AbraStateKind.forbidden);
    }
    return _CommonFrame(
      key: ValueKey<String>('$url#$_attempt'),
      url: url,
      pageId: widget.pageId,
      title: menu.page(widget.pageId)!.title,
      onTryAgain: _tryAgain,
    );
  }
}

/// The frame with its own sign-in and its loading or "not available" cover.
class _CommonFrame extends ConsumerStatefulWidget {
  const _CommonFrame({
    required this.url,
    required this.pageId,
    required this.title,
    required this.onTryAgain,
    super.key,
  });

  final String url;
  final String pageId;
  final String title;
  final VoidCallback onTryAgain;

  @override
  ConsumerState<_CommonFrame> createState() => _CommonFrameState();
}

class _CommonFrameState extends ConsumerState<_CommonFrame> {
  static const _slowAfter = Duration(seconds: 45);
  static const _signInAgainAfter = Duration(seconds: 20);

  final AbraModuleFrameController _frame = AbraModuleFrameController();
  bool _ready = false;
  bool _slow = false;
  late final Timer _slowTimer;
  DateTime? _lastStart;

  @override
  void initState() {
    super.initState();
    _slowTimer = Timer(_slowAfter, () {
      if (mounted && !_ready) setState(() => _slow = true);
    });
  }

  @override
  void didUpdateWidget(_CommonFrame oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageId != widget.pageId) _openPage();
  }

  @override
  void dispose() {
    _slowTimer.cancel();
    super.dispose();
  }

  void _openPage() {
    if (!_ready) return; // the sign-in opens the page
    _frame.send(<String, Object?>{'type': 'open', 'page': widget.pageId});
  }

  void _refresh() {
    if (_slow) return widget.onTryAgain();
    unawaited(ref.read(commonModulesProvider.notifier).reload());
    _openPage();
  }

  Future<void> _onMessage(Map<String, dynamic> message) async {
    final modules = ref.read(commonModulesProvider.notifier);
    switch (message['type']) {
      case 'ready':
        await _signIn();
      case 'needCode':
        final code = await modules.newCode();
        if (code != null) _frame.send(<String, Object?>{'type': 'code', 'code': code});
      case 'ended':
        // For example after the laptop slept. Once is enough: if Corporate
        // Travels says no again, its message stays on screen.
        final last = _lastStart;
        if (last == null || DateTime.now().difference(last) > _signInAgainAfter) {
          await _signIn();
        }
      case 'unavailable':
        setState(() => _ready = true); // shows the frame's own message
        unawaited(modules.reload());
      case 'refused':
        unawaited(modules.reload());
      case 'closed':
        // The page's own back arrow: in Corporate Travels it leads to the dashboard.
        context.go(AdminRoutes.dashboard);
    }
  }

  Future<void> _signIn() async {
    _lastStart = DateTime.now();
    final code = await ref.read(commonModulesProvider.notifier).newCode();
    if (!mounted) return;
    if (code == null) {
      setState(() => _slow = true);
      return;
    }
    _frame.send(<String, Object?>{
      'type': 'start',
      'code': code,
      'page': widget.pageId,
    });
    setState(() {
      _ready = true;
      _slow = false;
    });
  }

  @override
  Widget build(BuildContext context) => AdminPageRefreshHook(
    onRefresh: _refresh,
    child: Stack(
      fit: StackFit.expand,
      children: <Widget>[
        AbraModuleFrame(
          url: widget.url,
          controller: _frame,
          interactive: !CommonFrameCover.of(context),
          onMessage: (message) => unawaited(_onMessage(message)),
        ),
        if (_slow)
          _Unavailable(onTryAgain: widget.onTryAgain)
        else if (!_ready)
          ColoredBox(
            color: Colors.white,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  const CircularProgressIndicator(),
                  const SizedBox(height: AbraSpacing.lg),
                  Text(
                    'Opening ${widget.title}...',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AbraColors.textSecondary),
                  ),
                ],
              ),
            ),
          ),
      ],
    ),
  );
}

class _Unavailable extends StatelessWidget {
  const _Unavailable({required this.onTryAgain});

  final VoidCallback onTryAgain;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: Colors.white,
    child: Center(
      child: Padding(
        padding: const EdgeInsets.all(AbraSpacing.lg),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(
              Icons.cloud_off_outlined,
              size: 48,
              color: AbraColors.textSecondary,
            ),
            const SizedBox(height: AbraSpacing.lg),
            const Text(
              'This page is not available right now',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: AbraColors.textPrimary,
              ),
            ),
            const SizedBox(height: AbraSpacing.sm),
            const Text(
              'HRM, TMS and Sales & Marketing cannot be opened at the moment. '
              'Everything else works as usual.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AbraColors.textSecondary),
            ),
            const SizedBox(height: AbraSpacing.lg),
            FilledButton(onPressed: onTryAgain, child: const Text('Try again')),
          ],
        ),
      ),
    ),
  );
}
