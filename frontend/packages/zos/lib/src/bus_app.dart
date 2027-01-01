import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import 'browser.dart';
import 'bus_lines_page.dart' show zosBusPin, zosLineRoutes, zosStationPin;
import 'client.dart';
import 'bus_tickets.dart';
import 'customer_app.dart' show zosPhoneBar;
import 'frame.dart';
import 'models.dart';
import 'strings.dart';
import 'theme.dart';
import 'transport_layout.dart';
import 'zos_map.dart';

/// The bus driver's phone page, opened by a bus account at /KSS or a
/// secret GPS link at /KSS/bus?key=…. Sharing shows the bus on the live maps.
class ZosBusApp extends StatefulWidget {
  const ZosBusApp({
    super.key,
    required this.client,
    this.linkKey,
    this.language = ZosLanguage.english,
    this.onLanguageChanged,
    this.tileProvider,
    this.gps,
    this.onSignOut,
  });

  final ZosClient client;

  /// The key from the link. Kept in the browser, so the page opens again
  /// without it.
  final String? linkKey;
  final ZosLanguage language;
  final ValueChanged<ZosLanguage>? onLanguageChanged;
  final TileProvider? tileProvider;

  /// The phone's GPS; the browser's by default.
  final Stream<ZosFix> Function()? gps;

  /// Account sign-out is managed by the enclosing ZOS login.
  final Future<void> Function()? onSignOut;

  @override
  State<ZosBusApp> createState() => _ZosBusAppState();
}

enum _Stage { loading, offline, noLink, oldLink, home }

enum _Gps { off, waiting, sharing, denied, none, outside }

class _ZosBusAppState extends State<ZosBusApp> {
  late ZosLanguage language = widget.language;
  _Stage stage = _Stage.loading;
  Map<String, dynamic> me = const {};
  final map = MapController();
  bool going = true;
  _Gps gps = _Gps.off;
  LatLng? here;
  StreamSubscription<ZosFix>? watch;
  DateTime? lastSent;
  ZosFix? lastFix;
  String? problem;

  @override
  void initState() {
    super.initState();
    final key = widget.linkKey?.trim();
    if (key != null && key.isNotEmpty) widget.client.keep(key);
    if (widget.onSignOut == null) {
      widget.client.onSignedOut = () {
        stopGps();
        if (mounted) setState(() => stage = _Stage.oldLink);
      };
    }
    unawaited(start());
  }

  @override
  void didUpdateWidget(ZosBusApp old) {
    super.didUpdateWidget(old);
    if (old.language != widget.language) language = widget.language;
  }

  @override
  void dispose() {
    watch?.cancel();
    super.dispose();
  }

  void pickLanguage(ZosLanguage value) {
    setState(() => language = value);
    widget.onLanguageChanged?.call(value);
  }

  Future<void> start() async {
    if (!widget.client.signedIn) return setState(() => stage = _Stage.noLink);
    setState(() {
      stage = _Stage.loading;
      problem = null;
    });
    try {
      final data = await widget.client.call('/zos/bus/me');
      if (!mounted || data is! Map) return;
      setState(() {
        me = Map<String, dynamic>.from(data);
        going = me['direction'] != 'back';
        stage = _Stage.home;
      });
    } on ZosError catch (e) {
      if (mounted && e.status != 401) {
        setState(() {
          problem = zosErrorText(language, e.message, e.status);
          stage = _Stage.offline;
        });
      }
    } catch (_) {
      if (mounted) setState(() => stage = _Stage.offline);
    }
  }

  ZosBusLine? get line => ZosBusLine.fromJson(me['line']);
  bool get stopped => me['status'] == 'stopped';

  void startGps() {
    watch?.cancel();
    lastSent = null;
    setState(() {
      problem = null;
      gps = _Gps.waiting;
    });
    watch = (widget.gps ?? watchPosition)().listen(
      (fix) => unawaited(send(fix)),
      onError: (Object e) {
        if (mounted) {
          setState(
            () => gps = e is ZosGpsError && e.denied ? _Gps.denied : _Gps.none,
          );
        }
      },
    );
  }

  void stopGps() {
    watch?.cancel();
    watch = null;
    if (mounted) setState(() => gps = _Gps.off);
  }

  Future<void> stopSharing() async {
    stopGps();
    try {
      await widget.client.call('/zos/bus/stop', method: 'POST');
    } catch (_) {
      // The server hides the bus by itself when no GPS comes.
    }
  }

  Future<void> signOut() async {
    await stopSharing();
    if (widget.onSignOut != null) {
      await widget.onSignOut!();
    } else {
      widget.client.forget();
      if (mounted) setState(() => stage = _Stage.noLink);
    }
  }

  Future<void> send(ZosFix fix, {bool now = false}) async {
    lastFix = fix;
    final point = LatLng(fix.lat, fix.lng);
    final first = here == null;
    if (mounted) setState(() => here = point);
    if (first) {
      try {
        map.move(point, 15);
      } catch (_) {}
    }
    // At most one GPS point every 5 seconds.
    final time = DateTime.now();
    if (!now &&
        lastSent != null &&
        time.difference(lastSent!) < const Duration(seconds: 5)) {
      return;
    }
    lastSent = time;
    try {
      await widget.client.call(
        '/zos/bus/location',
        method: 'POST',
        body: {
          'lat': fix.lat,
          'lng': fix.lng,
          if (fix.heading != null) 'heading': fix.heading!.clamp(0, 360),
          if (fix.speed != null) 'speed': fix.speed!.clamp(0, 100),
          'direction': going ? 'going' : 'back',
        },
      );
      if (mounted && watch != null) setState(() => gps = _Gps.sharing);
    } on ZosError catch (e) {
      if (!mounted) return;
      if (e.status == 422) setState(() => gps = _Gps.outside);
      if (e.status == 403) {
        stopGps();
        await start();
      }
    } catch (_) {
      // The next point tries again.
    }
  }

  void turn(bool value) {
    setState(() => going = value);
    // Tell the server now, so the bus changes colour at once.
    if (watch != null && lastFix != null) {
      unawaited(send(lastFix!, now: true));
    }
  }

  @override
  Widget build(BuildContext context) => ZosFrame(
    dayNight: true,
    language: language,
    child: Builder(
      builder: (context) => Scaffold(
        body: SafeArea(
          child: switch (stage) {
            _Stage.loading => Center(child: Text(context.zos('connecting'))),
            _Stage.home => home(context),
            _ => ZosNarrow(
              children: [
                ZosSignInHeader(
                  dayNight: true,
                  title: context.zos('busGpsTitle'),
                  language: language,
                  onLanguage: pickLanguage,
                ),
                ZosNotice(
                  problem ??
                      context.zos(switch (stage) {
                        _Stage.offline => 'serverDown',
                        _Stage.oldLink => 'busLinkOld',
                        _ => 'busNoLink',
                      }),
                  error: true,
                ),
                if (stage == _Stage.offline)
                  ZosButton(label: context.zos('tryAgain'), onPressed: start),
                if (widget.onSignOut != null)
                  TextButton(
                    onPressed: signOut,
                    child: Text(context.zos('signOut')),
                  ),
              ],
            ),
          },
        ),
      ),
    ),
  );

  Widget home(BuildContext context) {
    final l = line;
    final stations =
        (going ? l?.stations : l?.backStations) ?? const <ZosStation>[];
    final sharing = watch != null;
    return Column(
      children: [
        zosPhoneBar(
          name: context
              .zos('busHere')
              .replaceAll('{number}', '${me['number'] ?? ''}'),
          language: language,
          onLanguage: pickLanguage,
          onSignOut: signOut,
        ),
        if (widget.onSignOut != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(context.zos('busTickets')),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ZosFrame(
                    language: language,
                    dayNight: true,
                    child: ZosBusTickets(client: widget.client),
                  ),
                ),
              ),
            ),
          ),
        Expanded(
          child: ZosMapPanel(
            map: ZosMap(
              controller: map,
              tileProvider: widget.tileProvider,
              routes: l == null ? const [] : zosLineRoutes(l),
              markers: [
                for (final (i, s) in stations.indexed)
                  zosStationPin(s, i, stations.length),
                if (here != null)
                  zosBusPin(
                    ZosBusSpot(
                      point: here!,
                      number: '${me['number'] ?? ''}',
                      going: going,
                    ),
                  ),
              ],
            ),
            panel: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              key: const ValueKey('zos-bus-phone'),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (problem != null) ZosNotice(problem!, error: true),
                  Text(
                    l?.name ?? context.zos('busGpsTitle'),
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    context.zos('busGpsNote'),
                    style: TextStyle(color: context.zosMuted),
                  ),
                  const SizedBox(height: 12),
                  if (stopped)
                    ZosNotice(context.zos('busStoppedNote'), error: true)
                  else if (l == null || stations.length < 2)
                    ZosNotice(context.zos('busNoLine'), error: true)
                  else ...[
                    SegmentedButton<bool>(
                      key: const ValueKey('zos-bus-direction'),
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: true,
                          label: Text(
                            context
                                .zos('goingTo')
                                .replaceAll('{name}', l.stations.last.name),
                            key: const ValueKey('zos-bus-going'),
                          ),
                        ),
                        ButtonSegment(
                          value: false,
                          label: Text(
                            context
                                .zos('comingBackTo')
                                .replaceAll('{name}', l.backStations.last.name),
                            key: const ValueKey('zos-bus-back'),
                          ),
                        ),
                      ],
                      selected: {going},
                      onSelectionChanged: (value) => turn(value.first),
                      style: ButtonStyle(
                        backgroundColor: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.selected)
                              ? (going ? ZosColors.busGoing : ZosColors.busBack)
                              : null,
                        ),
                        foregroundColor: WidgetStateProperty.resolveWith(
                          (states) => states.contains(WidgetState.selected)
                              ? ZosColors.white
                              : context.zosInk,
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    ZosButton(
                      key: ValueKey(
                        sharing ? 'zos-bus-stop-sharing' : 'zos-bus-start',
                      ),
                      dark: sharing,
                      icon: sharing ? Icons.stop_circle : Icons.play_arrow,
                      label: context.zos(
                        sharing ? 'stopSharing' : 'startSharing',
                      ),
                      onPressed: sharing ? stopSharing : startGps,
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(
                          gps == _Gps.sharing
                              ? Icons.gps_fixed
                              : Icons.gps_not_fixed,
                          color: gps == _Gps.sharing
                              ? context.zosInk
                              : context.zosMuted,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            context.zos('gps_${gps.name}'),
                            key: const ValueKey('zos-bus-gps-state'),
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}
