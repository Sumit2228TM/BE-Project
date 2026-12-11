import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;

import 'voice_log.dart';

/// Walking directions spoken as short sentences.
class NavigationService {
  NavigationService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const Duration _timeout = Duration(seconds: 12);

  Future<Position> getCurrentPosition() async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw Exception('Location services are disabled.');
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.deniedForever ||
        permission == LocationPermission.denied) {
      throw Exception('Location permission is required for navigation.');
    }

    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high),
    ).timeout(const Duration(seconds: 20));
  }

  /// Builds spoken turn-by-turn guidance from the user's position to [destinationLabel].
  ///
  /// The destination is looked up near the user with OpenStreetMap; if it cannot be
  /// found (or the network is down) a clear message is returned instead of fake steps.
  Future<List<String>> buildVoiceGuidance({
    required String destinationLabel,
  }) async {
    final position = await getCurrentPosition();
    final generic = _isGeneric(destinationLabel);

    _Place? place;
    if (!generic) {
      place = await _geocode(destinationLabel, position);
      if (place == null) {
        return [
          'I could not find $destinationLabel near you.',
          'Try saying a well known place, for example navigate to the nearest hospital, or a street name.',
        ];
      }
    }

    try {
      final dest =
          place ??
          _Place(
            'a point nearby',
            position.latitude + 0.0018,
            position.longitude + 0.0018,
          );
      final url = Uri.parse(
        // FOSSGIS-hosted OSRM with a real pedestrian profile.
        'https://routing.openstreetmap.de/routed-foot/route/v1/foot/'
        '${position.longitude},${position.latitude};${dest.lon},${dest.lat}'
        '?steps=true&overview=false',
      );
      final res = await _client.get(url).timeout(_timeout);
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        final routes = data['routes'] as List<dynamic>? ?? [];
        if (routes.isNotEmpty) {
          final route = routes.first as Map<String, dynamic>;
          final totalMeters = ((route['distance'] ?? 0) as num).round();
          final legs = route['legs'] as List<dynamic>? ?? [];
          final steps = <String>[];
          for (final leg in legs) {
            final legSteps =
                (leg as Map<String, dynamic>)['steps'] as List<dynamic>? ?? [];
            for (final step in legSteps) {
              final sentence = _describeStep(step as Map<String, dynamic>);
              if (sentence != null) steps.add(sentence);
            }
          }
          if (steps.isNotEmpty) {
            return [
              'Starting navigation to ${dest.name}. It is about ${_distanceWords(totalMeters)} away.',
              ...steps.take(12),
              if (steps.length > 12) 'More directions will follow as you walk.',
            ];
          }
        }
      }
      VoiceLog.navigation('route failed', detail: 'status=${res.statusCode}');
    } catch (e) {
      VoiceLog.error('route request failed', error: e);
    }

    return [
      'I could not get walking directions right now.',
      'Please check your internet connection and try again.',
    ];
  }

  bool _isGeneric(String label) {
    final l = label.toLowerCase().trim();
    return l.isEmpty || l == 'nearby destination' || l == 'navigation';
  }

  Future<_Place?> _geocode(String query, Position near) async {
    // Prefer results within roughly 10 km of the user, then fall back to anywhere.
    const d = 0.09;
    final viewbox =
        '${near.longitude - d},${near.latitude + d},${near.longitude + d},${near.latitude - d}';
    for (final bounded in [true, false]) {
      try {
        final uri = Uri.https('nominatim.openstreetmap.org', '/search', {
          'q': query,
          'format': 'jsonv2',
          'limit': '1',
          'viewbox': viewbox,
          'bounded': bounded ? '1' : '0',
        });
        final res = await _client
            .get(uri, headers: const {'Accept-Language': 'en'})
            .timeout(_timeout);
        if (res.statusCode != 200) continue;
        final list = jsonDecode(res.body) as List<dynamic>;
        if (list.isEmpty) continue;
        final first = list.first as Map<String, dynamic>;
        final name = (first['name'] as String?)?.trim();
        return _Place(
          (name == null || name.isEmpty) ? query : name,
          double.parse(first['lat'].toString()),
          double.parse(first['lon'].toString()),
        );
      } catch (e) {
        VoiceLog.error('geocode failed', error: e);
      }
    }
    return null;
  }

  String? _describeStep(Map<String, dynamic> step) {
    final maneuver = step['maneuver'] as Map<String, dynamic>? ?? {};
    final type = (maneuver['type'] ?? '').toString();
    final modifier = (maneuver['modifier'] ?? '').toString();
    final road = (step['name'] ?? '').toString().trim();
    final meters = ((step['distance'] ?? 0) as num).round();
    final onto = road.isEmpty ? '' : ' onto $road';
    final along = road.isEmpty ? '' : ' along $road';

    if (type == 'arrive') return 'You have arrived at your destination.';
    if (type == 'depart') {
      return 'Head ${_direction(modifier)}$along for ${_distanceWords(meters)}.';
    }
    if (meters < 3 && type != 'turn') return null;

    final turn = switch (modifier) {
      'left' => 'Turn left',
      'right' => 'Turn right',
      'slight left' => 'Bear slightly left',
      'slight right' => 'Bear slightly right',
      'sharp left' => 'Make a sharp left',
      'sharp right' => 'Make a sharp right',
      'uturn' => 'Turn around',
      _ => 'Continue straight',
    };
    return '$turn$onto and walk ${_distanceWords(meters)}.';
  }

  String _direction(String modifier) {
    if (modifier.contains('left')) return 'left';
    if (modifier.contains('right')) return 'right';
    return 'straight';
  }

  String _distanceWords(int meters) {
    if (meters >= 1000) {
      final km = (meters / 100).round() / 10;
      return '$km kilometers';
    }
    final rounded = meters < 20 ? meters : (meters / 10).round() * 10;
    return '$rounded meters';
  }
}

class _Place {
  const _Place(this.name, this.lat, this.lon);
  final String name;
  final double lat;
  final double lon;
}

/// Tracks the name of the top-most route so voice navigation can avoid
/// stacking duplicate screens.
class _TopRouteTracker extends NavigatorObserver {
  String? topName;

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    topName = route.settings.name;
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    topName = previousRoute?.settings.name;
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    topName = newRoute?.settings.name;
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    topName = previousRoute?.settings.name;
  }
}

/// Global voice-triggered navigation for Vocal Mode (named routes on [navigatorKey]).
class VoiceNavigationService {
  VoiceNavigationService();

  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

  /// Lets screens react when they become visible again (see [RouteAware]).
  final RouteObserver<ModalRoute<void>> routeObserver =
      RouteObserver<ModalRoute<void>>();
  final _TopRouteTracker _tracker = _TopRouteTracker();

  List<NavigatorObserver> get observers => [routeObserver, _tracker];

  static const String vocalHome = '/vocal';
  static const String learn = '/vocal/learn';
  static const String communicate = '/vocal/communicate';
  static const String play = '/vocal/play';
  static const String control = '/vocal/control';
  static const String community = '/vocal/community';
  static const String navigation = '/vocal/navigation';
  static const String connect = '/vocal/connect';

  /// The five sections reachable from the Vocal bottom bar, in bar order.
  static const List<String> sections = [
    learn,
    communicate,
    play,
    control,
    community,
  ];

  NavigatorState? get _nav => navigatorKey.currentState;

  /// Name of the route currently on top of the stack.
  String? get currentRoute => _tracker.topName;

  void pushLearn() => goToSection(learn);
  void pushCommunicate() => goToSection(communicate);
  void pushPlay() => goToSection(play);
  void pushControl() => goToSection(control);
  void pushCommunity() => goToSection(community);
  void pushNavigation() => goToSection(navigation);

  /// Opens a Vocal section. Switching between sections replaces the current
  /// section screen instead of stacking a new one on top each time.
  void goToSection(String route, {NavigatorState? navigator}) {
    final nav = navigator ?? _nav;
    if (nav == null) {
      VoiceLog.navigation('navigator null, skip', detail: route);
      return;
    }
    final top = currentRoute;
    if (top == route) return;
    final onSection = top != null && top.startsWith('/vocal/');
    VoiceLog.navigation(
      onSection ? 'pushReplacementNamed' : 'pushNamed',
      detail: route,
    );
    if (onSection) {
      nav.pushReplacementNamed(route);
    } else {
      nav.pushNamed(route);
    }
  }

  /// Pops one route if possible (voice "back").
  void pop() {
    final nav = _nav;
    if (nav == null) return;
    if (nav.canPop()) {
      VoiceLog.navigation('pop', detail: null);
      nav.pop();
    }
  }

  /// Pops until Vocal home dashboard.
  void popToVocalHome({NavigatorState? navigator}) {
    final nav = navigator ?? _nav;
    if (nav == null) return;
    VoiceLog.navigation('popToVocalHome', detail: vocalHome);
    nav.popUntil((route) {
      final name = route.settings.name;
      return name == vocalHome || route.isFirst;
    });
  }

  /// Pops to app mode picker (root).
  void popToAppRoot() {
    final nav = _nav;
    if (nav == null) return;
    VoiceLog.navigation('popToAppRoot', detail: '/');
    nav.popUntil((route) => route.isFirst);
  }
}
