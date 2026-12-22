import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nutrition_app/features/training/calendar_channel_gateway.dart';
import 'package:nutrition_app/features/training/calendar_logic.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('nutrition_app/calendar');
  final calls = <MethodCall>[];

  void mock(Future<Object?> Function(MethodCall) h) {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (c) {
          calls.add(c);
          return h(c);
        });
  }

  setUp(calls.clear);
  tearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null),
  );

  test('permission and calendars', () async {
    mock((c) async {
      if (c.method == 'requestPermission') return true;
      if (c.method == 'hasPermission') return false;
      return [
        {'id': '3', 'name': 'Home', 'account': 'a@b.c'},
        {'id': '4', 'name': 'Local'},
      ];
    });
    final g = ChannelCalendarGateway();
    expect(await g.requestPermission(), isTrue);
    expect(await g.hasPermission(), isFalse);
    expect(calls.last.method, 'hasPermission');
    final cals = await g.writableCalendars();
    expect(cals.map((c) => c.id), ['3', '4']);
    expect(cals.first.account, 'a@b.c');
    expect(cals.last.account, isNull);
  });

  test('createEvent sends millis and returns id; delete sends ids', () async {
    mock((c) async => c.method == 'createEvent' ? 42 : null);
    final g = ChannelCalendarGateway();
    final start = DateTime(2026, 1, 5, 7, 30);
    final id = await g.createEvent(
      '3',
      CalendarEventSpec(
        key: 'k',
        title: 'Run',
        start: start,
        end: start.add(const Duration(hours: 1)),
        description: 'd',
      ),
    );
    expect(id, '42');
    expect(calls.single.arguments['startMillis'], start.millisecondsSinceEpoch);
    expect(
      calls.single.arguments['endMillis'],
      start.add(const Duration(hours: 1)).millisecondsSinceEpoch,
    );
    expect(await g.deleteEvent('3', '42'), isTrue);
    expect(calls.last.method, 'deleteEvent');
    expect(calls.last.arguments, {'calendarId': '3', 'eventId': '42'});
  });

  test('errors and missing plugin degrade quietly', () async {
    mock((c) async => throw PlatformException(code: 'x'));
    final g = ChannelCalendarGateway();
    expect(await g.requestPermission(), isFalse);
    expect(await g.hasPermission(), isFalse);
    expect(await g.writableCalendars(), isEmpty);
    expect(
      await g.createEvent(
        '1',
        CalendarEventSpec(
          key: 'k',
          title: 't',
          start: DateTime(2026),
          end: DateTime(2026),
        ),
      ),
      isNull,
    );
    expect(await g.deleteEvent('1', '2'), isFalse);
  });
}
