import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_localization/shared_localization.dart';
import 'package:shared_theme/shared_theme.dart';

import '../abra_brand.dart';

/// "Good morning, Name" by India time. Without a name the greeting stands
/// alone. [morning], [afternoon] and [evening] are translation keys with a
/// `{name}` placeholder.
String abraDayGreeting(
  AbraLocalizations l10n, {
  required String morning,
  required String afternoon,
  required String evening,
  String? name,
  DateTime? now,
}) {
  final hour = toIndiaTime(now ?? DateTime.now()).hour;
  final key = hour < 12
      ? morning
      : hour < 17
      ? afternoon
      : evening;
  return l10n
      .text(key, <String, Object?>{'name': name?.trim() ?? ''})
      .trim()
      .replaceFirst(RegExp(r'[,،]$'), '');
}

/// The screen the admin and the operator see right after signing in: the
/// brand, the moving map, a greeting, the app's own [children] and one
/// button. It closes by itself after [duration].
class AbraWorkspaceWelcome extends StatefulWidget {
  const AbraWorkspaceWelcome({
    required this.role,
    required this.greeting,
    required this.actionLabel,
    required this.onAction,
    required this.onDone,
    this.children = const <Widget>[],
    this.duration = defaultDuration,
    super.key,
  });

  static const Duration defaultDuration = Duration(seconds: 6);

  /// The line under the brand, e.g. "Control Room".
  final String role;
  final String greeting;
  final List<Widget> children;
  final String actionLabel;

  /// Run when the button is pressed, before the screen closes.
  final VoidCallback onAction;
  final VoidCallback onDone;
  final Duration duration;

  @override
  State<AbraWorkspaceWelcome> createState() => _AbraWorkspaceWelcomeState();
}

class _AbraWorkspaceWelcomeState extends State<AbraWorkspaceWelcome>
    with SingleTickerProviderStateMixin {
  // The time the screen stays, also drawn as a thin bar. It keeps its length
  // on a device with animations turned off.
  late final AnimationController _time = AnimationController(
    vsync: this,
    duration: widget.duration,
    animationBehavior: AnimationBehavior.preserve,
  );
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    _time
      ..addStatusListener((status) {
        if (status == AnimationStatus.completed) _finish();
      })
      ..forward();
  }

  void _finish() {
    if (_finished || !mounted) return;
    _finished = true;
    widget.onDone();
  }

  @override
  void dispose() {
    _time.dispose();
    super.dispose();
  }

  // The big-screen layout is drawn at this width and then scaled to the
  // window, so a large monitor gets a large screen and not a thin column.
  static const double _wideFrom = 860;
  static const double _wideDesignWidth = 1040;
  static const double _wideMaxScale = 1.8;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AbraColors.white,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, box) {
            final wide =
                box.maxWidth >= _wideFrom &&
                box.maxHeight >= 500 &&
                // Large text keeps its size: scaling down would undo it.
                MediaQuery.textScalerOf(context).scale(10) <= 13;
            return wide ? _wide(box) : _narrow(context);
          },
        ),
      ),
    );
  }

  /// Phones and small windows: one column.
  Widget _narrow(BuildContext context) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              ..._brand(),
              const SizedBox(height: 10),
              Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: math.max(220, screenHeight * 0.4),
                  ),
                  child: const AbraBusMap(),
                ),
              ),
              const SizedBox(height: 14),
              ..._details(),
            ],
          ),
        ),
      ),
    );
  }

  /// Computers and tablets held sideways: the map beside everything else.
  Widget _wide(BoxConstraints box) {
    return Center(
      child: SizedBox(
        width: math.min(box.maxWidth, _wideDesignWidth * _wideMaxScale),
        height: math.min(box.maxHeight, 600 * _wideMaxScale),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: FittedBox(
            child: SizedBox(
              width: _wideDesignWidth,
              child: Row(
                children: <Widget>[
                  const Expanded(child: AbraBusMap()),
                  const SizedBox(width: 48),
                  SizedBox(
                    width: 400,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        ..._brand(),
                        const SizedBox(height: 18),
                        ..._details(),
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

  List<Widget> _brand() => <Widget>[
    const Center(child: AbraLogo(size: 52)),
    const SizedBox(height: 4),
    const Text(
      'ABRA TRAVELS',
      textAlign: TextAlign.center,
      style: TextStyle(
        color: AbraColors.navy,
        fontSize: 20,
        fontWeight: FontWeight.w800,
      ),
    ),
    Text(
      widget.role,
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: AbraColors.blue,
        fontSize: 15,
        fontWeight: FontWeight.w700,
      ),
    ),
  ];

  List<Widget> _details() => <Widget>[
    Semantics(
      header: true,
      liveRegion: true,
      child: Text(
        widget.greeting,
        textAlign: TextAlign.center,
        style: const TextStyle(
          color: AbraColors.navy,
          fontSize: 21,
          fontWeight: FontWeight.w800,
        ),
      ),
    ),
    ...widget.children,
    const SizedBox(height: 16),
    Center(
      child: FilledButton.icon(
        style: FilledButton.styleFrom(
          backgroundColor: AbraColors.blue,
          foregroundColor: AbraColors.white,
          minimumSize: const Size(230, 48),
          shape: const StadiumBorder(),
        ),
        iconAlignment: IconAlignment.end,
        icon: const Icon(Icons.arrow_forward_rounded, size: 20),
        label: Text(widget.actionLabel),
        onPressed: () {
          widget.onAction();
          _finish();
        },
      ),
    ),
    const SizedBox(height: 10),
    ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _time,
        builder: (context, _) => LinearProgressIndicator(
          value: _time.value,
          minHeight: 3,
          color: AbraColors.skyBlue,
          backgroundColor: const Color(0xFFE2E8F0),
        ),
      ),
    ),
  ];
}

/// A real street map without names (data © OpenStreetMap contributors, which
/// the corner of the picture must keep saying) with buses driving its roads.
/// The buses are decoration, not anyone's live position.
class AbraBusMap extends StatefulWidget {
  const AbraBusMap({super.key});

  @override
  State<AbraBusMap> createState() => _AbraBusMapState();
}

class _AbraBusMapState extends State<AbraBusMap>
    with SingleTickerProviderStateMixin {
  static const String _routes =
      'packages/shared_ui/assets/welcome_map_buses.json';

  late final AnimationController _loop = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 70),
    animationBehavior: AnimationBehavior.preserve,
  );
  List<_BusRound> _rounds = const <_BusRound>[];

  @override
  void initState() {
    super.initState();
    _loop.repeat();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final data =
          jsonDecode(await rootBundle.loadString(_routes))
              as Map<String, dynamic>;
      final rounds = <_BusRound>[
        for (final bus in data['buses'] as List<dynamic>)
          _BusRound.fromJson(bus as Map<String, dynamic>),
      ];
      if (mounted) setState(() => _rounds = rounds);
    } on Object {
      // The map alone.
    }
  }

  @override
  void dispose() {
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: AspectRatio(
        aspectRatio: 4 / 3,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            const ColoredBox(color: Color(0xFFF1EEE8)),
            Image.asset(
              'assets/welcome_map.jpg',
              package: 'shared_ui',
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
            CustomPaint(painter: _BusPainter(_rounds, _loop)),
          ],
        ),
      ),
    ),
  );
}

/// One bus's closed round, in the map's 1280 x 960 points.
class _BusRound {
  _BusRound(this.points, this.start) {
    var total = 0.0;
    lengths.add(0);
    for (var i = 1; i < points.length; i++) {
      total += (points[i] - points[i - 1]).distance;
      lengths.add(total);
    }
  }

  factory _BusRound.fromJson(Map<String, dynamic> json) => _BusRound(<Offset>[
    for (final point in json['points'] as List<dynamic>)
      Offset(
        ((point as List<dynamic>)[0] as num).toDouble(),
        (point[1] as num).toDouble(),
      ),
  ], (json['start'] as num).toDouble());

  final List<Offset> points;
  final double start;
  final List<double> lengths = <double>[];

  double get total => lengths.last;

  Offset at(double distance) {
    final d = distance % total;
    var i = 1;
    while (i < lengths.length - 1 && lengths[i] < d) {
      i++;
    }
    final span = lengths[i] - lengths[i - 1];
    return Offset.lerp(
      points[i - 1],
      points[i],
      span == 0 ? 0 : (d - lengths[i - 1]) / span,
    )!;
  }
}

class _BusPainter extends CustomPainter {
  _BusPainter(this.rounds, this.loop) : super(repaint: loop);

  final List<_BusRound> rounds;
  final Animation<double> loop;

  static final Paint _trail = Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = 6
    ..strokeJoin = StrokeJoin.round
    ..strokeCap = StrokeCap.round
    ..color = const Color(0x731677C8);

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..scale(size.width / 1280);
    for (final round in rounds) {
      canvas.drawPath(Path()..addPolygon(round.points, false), _trail);
    }
    for (final round in rounds) {
      if (round.total == 0) continue;
      final d = ((loop.value + round.start) % 1) * round.total;
      final ahead = round.at(d + 24) - round.at(d - 24 + round.total);
      _bus(canvas, round.at(d), math.atan2(ahead.dy, ahead.dx));
    }
    canvas.restore();
    _credit(canvas, size);
  }

  /// A coach seen from above, front towards +x.
  void _bus(Canvas canvas, Offset at, double angle) {
    canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(angle)
      ..scale(1.15);
    final body = RRect.fromLTRBAndCorners(
      -39,
      -15,
      39,
      15,
      topLeft: const Radius.circular(6),
      bottomLeft: const Radius.circular(6),
      topRight: const Radius.circular(12),
      bottomRight: const Radius.circular(12),
    );
    canvas
      ..drawRRect(
        body.shift(const Offset(0, 5)),
        Paint()
          ..color = const Color(0x660F172A)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
      )
      ..drawRRect(body, Paint()..color = AbraColors.navy)
      ..drawRRect(
        body,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..color = AbraColors.white,
      );
    void box(double x, double y, double w, double h, int color) =>
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(x, y, w, h),
            const Radius.circular(3),
          ),
          Paint()..color = Color(color),
        );
    box(24, -12, 10, 24, 0xFFBFE3FB); // windscreen
    box(-37, -12, 4, 24, 0xFF7EA2D6); // rear glass
    box(-31, -13, 53, 4, 0xFF7EA2D6); // side windows
    box(-31, 9, 53, 4, 0xFF7EA2D6);
    box(-27, -6, 20, 12, 0xFF36BDF5); // roof units
    box(-3, -6, 20, 12, 0xFFE2E8F0);
    box(28, -20, 4, 6, 0xFF0A2A66); // mirrors
    box(28, 14, 4, 6, 0xFF0A2A66);
    canvas.restore();
  }

  void _credit(Canvas canvas, Size size) {
    final text = TextPainter(
      text: const TextSpan(
        text: '© OpenStreetMap contributors',
        style: TextStyle(
          color: Color(0xFF475569),
          fontFamily: 'Roboto',
          fontSize: 9,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final at = Offset(
      size.width - text.width - 8,
      size.height - text.height - 4,
    );
    canvas.drawRect(
      Rect.fromLTRB(at.dx - 6, at.dy - 3, size.width, size.height),
      Paint()..color = const Color(0xCCFFFFFF),
    );
    text.paint(canvas, at);
    text.dispose();
  }

  @override
  bool shouldRepaint(_BusPainter old) => old.rounds != rounds;
}
