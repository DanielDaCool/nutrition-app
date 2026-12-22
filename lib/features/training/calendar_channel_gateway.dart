// CalendarGateway backed by a hand-written Android MethodChannel
// (CalendarContract, see MainActivity.kt / CalendarChannel.kt).

import 'package:flutter/services.dart';

import 'calendar_logic.dart';
import 'calendar_sync.dart';

class ChannelCalendarGateway implements CalendarGateway {
  ChannelCalendarGateway([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel(calendarChannelName);

  static const calendarChannelName = 'nutrition_app/calendar';

  final MethodChannel _channel;

  @override
  Future<bool> hasPermission() async {
    try {
      return await _channel.invokeMethod<bool>('hasPermission') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> requestPermission() async {
    try {
      return await _channel.invokeMethod<bool>('requestPermission') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<List<DeviceCalendarInfo>> writableCalendars() async {
    try {
      final raw =
          await _channel.invokeListMethod<Map<Object?, Object?>>(
            'writableCalendars',
          ) ??
          const [];
      return [
        for (final m in raw)
          DeviceCalendarInfo(
            id: '${m['id']}',
            name: '${m['name'] ?? ''}',
            account: m['account'] as String?,
          ),
      ];
    } on PlatformException {
      return const [];
    } on MissingPluginException {
      return const [];
    }
  }

  @override
  Future<String?> createEvent(
    String calendarId,
    CalendarEventSpec event,
  ) async {
    try {
      final id = await _channel.invokeMethod<Object?>('createEvent', {
        'calendarId': calendarId,
        'title': event.title,
        'description': event.description,
        'startMillis': event.start.millisecondsSinceEpoch,
        'endMillis': event.end.millisecondsSinceEpoch,
      });
      return id == null ? null : '$id';
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> deleteEvent(String calendarId, String eventId) async {
    try {
      await _channel.invokeMethod<void>('deleteEvent', {
        'calendarId': calendarId,
        'eventId': eventId,
      });
    } on PlatformException {
      // Already gone or no access; nothing more to do.
    } on MissingPluginException {
      // No native side.
    }
  }
}
