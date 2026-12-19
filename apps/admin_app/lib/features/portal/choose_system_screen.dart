import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';

import '../../routing/admin_routes.dart';
import 'portal_choice.dart';

/// Shown after sign-in when the same admin may open both Abra Travels and
/// Corporate travels (Fleet). With only one system it is never seen: it
/// passes straight on to the management app.
class ChooseSystemScreen extends ConsumerStatefulWidget {
  const ChooseSystemScreen({super.key});

  @override
  ConsumerState<ChooseSystemScreen> createState() => _ChooseSystemScreenState();
}

class _ChooseSystemScreenState extends ConsumerState<ChooseSystemScreen> {
  bool _opening = false;
  bool _failed = false;

  void _enterAbra() {
    ref.read(portalChoicePendingProvider.notifier).set(false);
    context.go(AdminRoutes.home);
    // The greeting ("Control Room") belongs to Abra Travels: shown now, after the choice
    ref.read(pendingWelcomeProvider).release();
  }

  Future<void> _enterFleet() async {
    setState(() {
      _opening = true;
      _failed = false;
    });
    final opened = await openFleet(ref);
    if (!mounted) return;
    // On success the browser leaves this page; nothing more to do here.
    if (!opened) {
      setState(() {
        _opening = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final systems = ref.watch(portalSystemsProvider);
    return systems.when(
      loading: () => const Scaffold(
        body: AbraBrandSurface(child: AbraLoadingView(onDark: true)),
      ),
      error: (_, _) => const Scaffold(body: SizedBox.shrink()),
      data: (list) {
        if (list.length < 2) {
          // Nothing to choose: carry on to the management app.
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _enterAbra();
          });
          return const Scaffold(
            body: AbraBrandSurface(child: AbraLoadingView(onDark: true)),
          );
        }
        final scheme = Theme.of(context).colorScheme;
        return Scaffold(
          body: Container(
            width: double.infinity,
            height: double.infinity,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: <Color>[
                  scheme.primary.withValues(alpha: 0.10),
                  scheme.surface,
                  scheme.tertiary.withValues(alpha: 0.10),
                ],
              ),
            ),
            // Scrolls on a small or short screen (a phone turned sideways);
            // centred on a large one. Cards stack on phones and sit side by
            // side from 600 wide.
            child: SafeArea(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isWide = constraints.maxWidth >= 600;
                  final cardsVertical = isWide;

                  final abraCard = _SystemCard(
                    key: const Key('choose-abra-travels'),
                    icon: Icons.directions_bus_outlined,
                    title: 'Abra Travels admin',
                    subtitle: 'Bus bookings, operators, payments',
                    accent: scheme.primary,
                    vertical: cardsVertical,
                    onTap: _opening ? null : _enterAbra,
                  );
                  final fleetCard = _SystemCard(
                    key: const Key('choose-fleet'),
                    icon: Icons.business_outlined,
                    title: 'Corporate travels (Fleet) admin',
                    subtitle: 'Fleet, drivers, employee transport',
                    accent: scheme.tertiary,
                    vertical: cardsVertical,
                    busy: _opening,
                    onTap: _opening ? null : _enterFleet,
                  );

                  return Center(
                    child: SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: isWide ? 760 : 480,
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(
                            constraints.maxWidth < 480
                                ? AbraSpacing.md
                                : AbraSpacing.lg,
                          ),
                          child: TweenAnimationBuilder<double>(
                            tween: Tween<double>(begin: 0, end: 1),
                            duration: const Duration(milliseconds: 450),
                            curve: Curves.easeOutCubic,
                            builder: (context, t, child) => Opacity(
                              opacity: t,
                              child: Transform.translate(
                                offset: Offset(0, (1 - t) * 24),
                                child: child,
                              ),
                            ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: <Widget>[
                                Center(
                                  child: Container(
                                    width: 64,
                                    height: 64,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      gradient: LinearGradient(
                                        begin: Alignment.topLeft,
                                        end: Alignment.bottomRight,
                                        colors: <Color>[
                                          scheme.primary,
                                          scheme.tertiary,
                                        ],
                                      ),
                                      boxShadow: <BoxShadow>[
                                        BoxShadow(
                                          color: scheme.primary.withValues(
                                            alpha: 0.30,
                                          ),
                                          blurRadius: 20,
                                          offset: const Offset(0, 8),
                                        ),
                                      ],
                                    ),
                                    child: Icon(
                                      Icons.swap_horiz_rounded,
                                      size: 32,
                                      color: scheme.onPrimary,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: AbraSpacing.md),
                                Text(
                                  'Where do you want to go?',
                                  style: Theme.of(context)
                                      .textTheme
                                      .headlineSmall
                                      ?.copyWith(fontWeight: FontWeight.w800),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: AbraSpacing.xs),
                                Text(
                                  'Your account has access to both. You can switch later from the account menu.',
                                  style: Theme.of(context)
                                      .textTheme
                                      .bodyMedium
                                      ?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: AbraSpacing.lg),
                                if (isWide)
                                  IntrinsicHeight(
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      children: <Widget>[
                                        Expanded(child: abraCard),
                                        const SizedBox(width: AbraSpacing.md),
                                        Expanded(child: fleetCard),
                                      ],
                                    ),
                                  )
                                else ...<Widget>[
                                  abraCard,
                                  const SizedBox(height: AbraSpacing.sm),
                                  fleetCard,
                                ],
                                if (_failed) ...<Widget>[
                                  const SizedBox(height: AbraSpacing.md),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 12,
                                    ),
                                    decoration: BoxDecoration(
                                      color: scheme.errorContainer,
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: <Widget>[
                                        Icon(
                                          Icons.error_outline,
                                          size: 20,
                                          color: scheme.onErrorContainer,
                                        ),
                                        const SizedBox(width: 8),
                                        Flexible(
                                          child: Text(
                                            'Corporate travels could not be opened. Please try again.',
                                            key: const Key(
                                              'choose-fleet-failed',
                                            ),
                                            style: TextStyle(
                                              color: scheme.onErrorContainer,
                                            ),
                                            textAlign: TextAlign.center,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }
}

class _SystemCard extends StatefulWidget {
  const _SystemCard({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.accent,
    this.vertical = false,
    this.busy = false,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Color accent;

  /// Tile layout (icon on top) used on wide screens; otherwise a row.
  final bool vertical;
  final bool busy;

  @override
  State<_SystemCard> createState() => _SystemCardState();
}

class _SystemCardState extends State<_SystemCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final enabled = widget.onTap != null;
    final lifted = _hover && enabled;

    final badge = Container(
      width: 56,
      height: 56,
      decoration: BoxDecoration(
        color: widget.accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Icon(widget.icon, size: 30, color: widget.accent),
    );

    final trailing = widget.busy
        ? SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              color: widget.accent,
            ),
          )
        : AnimatedSlide(
            duration: const Duration(milliseconds: 180),
            offset: Offset(lifted ? 0.25 : 0, 0),
            child: Icon(Icons.arrow_forward, color: widget.accent),
          );

    final titleText = Text(
      widget.title,
      style: textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
    );
    final subtitleText = Text(
      widget.subtitle,
      style: textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant),
    );

    final content = widget.vertical
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              badge,
              const SizedBox(height: 16),
              titleText,
              const SizedBox(height: 4),
              subtitleText,
              const Spacer(),
              const SizedBox(height: 16),
              Align(alignment: Alignment.centerRight, child: trailing),
            ],
          )
        : Row(
            children: <Widget>[
              badge,
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    titleText,
                    const SizedBox(height: 2),
                    subtitleText,
                  ],
                ),
              ),
              const SizedBox(width: 12),
              trailing,
            ],
          );

    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: (!enabled && !widget.busy) ? 0.55 : 1,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          transform: Matrix4.translationValues(0, lifted ? -4 : 0, 0),
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: lifted ? widget.accent : scheme.outlineVariant,
              width: lifted ? 1.5 : 1,
            ),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: (lifted ? widget.accent : Colors.black).withValues(
                  alpha: lifted ? 0.18 : 0.06,
                ),
                blurRadius: lifted ? 24 : 12,
                offset: Offset(0, lifted ? 12 : 4),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: widget.onTap,
              child: Padding(
                padding: EdgeInsets.all(widget.vertical ? 24 : AbraSpacing.md),
                child: content,
              ),
            ),
          ),
        ),
      ),
    );
  }
}