import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';
import 'package:shared_ui/shared_ui.dart';
import 'package:video_player/video_player.dart';

import '../../core/l10n/driver_strings.dart';
import '../../routing/driver_router.dart';
import '../../routing/driver_routes.dart';
import '../driver_core/driver_core_driver_screen.dart';

/// The screen a captain sees right after signing in: the greeting, the next
/// departure, today's own numbers and a way straight to the trip. Anything
/// the server cannot answer is left out, never guessed.
class CaptainWelcomeBack extends ConsumerStatefulWidget {
  const CaptainWelcomeBack({
    required this.loadStats,
    required this.onDone,
    this.name,
    super.key,
  });

  final String? name;
  final AbraWelcomeStatsLoader loadStats;
  final VoidCallback onDone;

  /// It closes by itself after this long.
  static const Duration duration = Duration(seconds: 6);

  @override
  ConsumerState<CaptainWelcomeBack> createState() => _CaptainWelcomeBackState();
}

class _CaptainWelcomeBackState extends ConsumerState<CaptainWelcomeBack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _time = AnimationController(
    vsync: this,
    duration: CaptainWelcomeBack.duration,
  );
  VideoPlayerController? _video;
  List<AbraWelcomeStat> _stats = const <AbraWelcomeStat>[];
  bool _loading = false;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _time
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _finish();
      })
      ..forward();
    unawaited(_startVideo());
  }

  Future<void> _startVideo() async {
    VideoPlayerController? video;
    try {
      video = VideoPlayerController.asset('assets/images/driver_welcome.mp4');
      await video.initialize();
      await video.setVolume(0);
      await video.setLooping(true);
      await video.play();
      if (!mounted) {
        await video.dispose();
        return;
      }
      setState(() => _video = video);
    } on Object {
      // No video on this device: the plain panel stays
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loading) return;
    _loading = true;
    unawaited(_load(AbraLocalizations.of(context)));
  }

  Future<void> _load(AbraLocalizations l10n) async {
    try {
      final stats = await widget.loadStats(l10n);
      if (mounted) setState(() => _stats = stats.take(3).toList());
    } on Object {
      // The greeting alone
    }
  }

  void _finish() {
    if (_finished || !mounted) return;
    _finished = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _time.dispose();
    final video = _video;
    if (video != null) unawaited(video.dispose());
    super.dispose();
  }

  String _greeting(AbraLocalizations l10n) {
    final hour = toIndiaTime(DateTime.now()).hour;
    final key = hour < 12
        ? DriverStrings.greetMorning
        : hour < 17
        ? DriverStrings.greetAfternoon
        : DriverStrings.greetEvening;
    return l10n.text(key, <String, Object?>{'name': widget.name?.trim() ?? ''}).trim();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AbraLocalizations.of(context);
    final trip = ref.watch(driverCurrentTripProvider);
    final video = _video;

    return Material(
      color: Colors.white,
      child: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: AbraLogo(size: 56)),
                  const SizedBox(height: 4),
                  const Text(
                    'ABRA TRAVELS',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AbraColors.navy, fontSize: 20, fontWeight: FontWeight.w800),
                  ),
                  const Text(
                    'Captain',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AbraColors.blue, fontSize: 16, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: SizedBox(
                      height: 170,
                      child: video == null
                          ? const ColoredBox(color: AbraColors.navy)
                          : FittedBox(
                              fit: BoxFit.cover,
                              clipBehavior: Clip.hardEdge,
                              child: SizedBox(
                                width: video.value.size.width,
                                height: video.value.size.height,
                                child: VideoPlayer(video),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Semantics(
                    header: true,
                    liveRegion: true,
                    child: Text(
                      _greeting(l10n),
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AbraColors.navy, fontSize: 22, fontWeight: FontWeight.w800),
                    ),
                  ),
                  if (trip != null &&
                      const ['SCHEDULED', 'BOARDING'].contains(trip['status'])) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(colors: [AbraColors.navy, AbraColors.blue]),
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(l10n.text(DriverStrings.nextDeparture), style: const TextStyle(color: Colors.white70)),
                          const SizedBox(height: 4),
                          Text(
                            '${departureText(l10n, trip['departureAt'])} · ${trip['route'] ?? ''}',
                            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (_stats.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    IntrinsicHeight(
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < _stats.length; i++) ...[
                            if (i > 0) const SizedBox(width: 8),
                            Expanded(
                              child: Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  border: Border.all(color: const Color(0xFFDBE4EE)),
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Column(
                                  children: [
                                    Text(
                                      l10n.formatters.number(_stats[i].value),
                                      style: const TextStyle(color: AbraColors.navy, fontSize: 22, fontWeight: FontWeight.w800),
                                    ),
                                    Text(
                                      _stats[i].label,
                                      textAlign: TextAlign.center,
                                      style: const TextStyle(color: Color(0xFF475569), fontSize: 12),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 18),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AbraColors.blue,
                      minimumSize: const Size.fromHeight(54),
                      shape: const StadiumBorder(),
                    ),
                    icon: const Icon(Icons.arrow_forward_rounded),
                    label: Text(l10n.text(DriverStrings.goToMyTrip)),
                    onPressed: () {
                      ref.read(driverRouterProvider).go(DriverRoutes.trip);
                      _finish();
                    },
                  ),
                  const SizedBox(height: 10),
                  ExcludeSemantics(
                    child: AnimatedBuilder(
                      animation: _time,
                      builder: (context, _) => LinearProgressIndicator(
                        value: _time.value,
                        minHeight: 3,
                        color: AbraColors.skyBlue,
                      ),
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
}
