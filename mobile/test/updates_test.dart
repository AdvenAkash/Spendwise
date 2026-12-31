import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:spendwise/features/updates/releases.dart';
import 'package:spendwise/features/updates/update_view.dart';

class _TestService extends UpdateService {
  final prefs = <String, dynamic>{'version': '0.1.2'};
  int calls = 0;
  String? opened;
  bool offline = false;
  @override
  Future<Map<String, dynamic>> read() async => prefs;
  @override
  Future<void> save(Map<String, String> values) async {
    prefs.addAll(values);
  }

  @override
  Future<void> open(Release release) async {
    opened = release.tag;
  }

  @override
  Future<Release> fetch() async {
    calls++;
    if (offline) throw Exception();
    return const Release('v0.1.10', 'Improved reports', true);
  }
}

void main() {
  test('choose highest numbered published APK including pre-releases', () {
    Map item(String tag) => {
      'tag_name': tag,
      'draft': false,
      'prerelease': true,
      'assets': [
        {'name': assetName, 'state': 'uploaded', 'size': 10},
      ],
    };
    expect(
      Release.newest([
        item('v0.1.9'),
        item('v0.1.10'),
        item('v1-beta'),
        {...item('v1.0.0'), 'draft': true},
        {...item('v2.0.0'), 'assets': []},
      ])?.tag,
      'v0.1.10',
    );
  });
  test('automatic schedule, skip, snooze and manual override', () async {
    final s = _TestService();
    final now = DateTime.utc(2026);
    Future<bool> available(int days, {bool manual = false}) async =>
        (await s.check(
          manual: manual,
          now: now.add(Duration(days: days)),
        ))?.update !=
        null;
    expect(await available(0), true);
    expect(await available(0), false);
    expect(s.calls, 1);
    await s.save({
      'later': 'v0.1.10',
      'until': now.add(const Duration(days: 3)).toIso8601String(),
    });
    expect(await available(1), false);
    expect(await available(3), true);
    await s.save({'skip': 'v0.1.10'});
    expect(await available(4), false);
    expect(await available(4, manual: true), true);
    s.prefs['version'] = '0.1.10';
    expect(await available(4, manual: true), false);
    s.prefs['version'] = '0.2.0';
    expect(await available(4, manual: true), false);
  });
  testWidgets('automatic prompt, skip, manual download and offline handling', (
    tester,
  ) async {
    final s = _TestService();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [updateServiceProvider.overrideWithValue(s)],
        child: const MaterialApp(
          home: UpdateMonitor(child: Scaffold(body: UpdateTile())),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Improved reports'), findsOneWidget);
    Future<void> tap(String text) async {
      await tester.tap(find.text(text));
      await tester.pumpAndSettle();
    }

    await tap('Skip this version');
    expect(s.prefs['skip'], 'v0.1.10');
    await tap('Check for updates');
    await tap('Remind me in 3 days');
    expect(s.prefs['later'], 'v0.1.10');
    expect(s.prefs['skip'], '');
    await tap('Check for updates');
    await tap('Update now');
    expect(s.opened, 'v0.1.10');
    s.offline = true;
    await tap('Check for updates');
    expect(find.textContaining('Could not check'), findsOneWidget);
  });
}
