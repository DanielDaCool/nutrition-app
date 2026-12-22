package com.danieldacool.nutrition_app

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.ContentValues
import android.content.pm.PackageManager
import android.os.Handler
import android.os.Looper
import android.provider.CalendarContract
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.TimeZone
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

// Calendar access for the Training feature: list writable calendars, insert
// and delete events through CalendarContract.
class CalendarChannel(
  private val activity: Activity,
  messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
  private val channel = MethodChannel(messenger, "nutrition_app/calendar")
  private var pendingPermission: MethodChannel.Result? = null

  // ContentResolver calls can block, so they run on one background thread and
  // the reply goes back to the main thread.
  private val executor = Executors.newSingleThreadExecutor()
  private val mainHandler = Handler(Looper.getMainLooper())

  private fun background(result: MethodChannel.Result, work: () -> Any?) {
    // Reply exactly once, whatever happens (including Errors such as
    // SecurityException subclasses or OutOfMemoryError).
    val replied = AtomicBoolean(false)
    fun reply(block: () -> Unit) {
      if (replied.compareAndSet(false, true)) mainHandler.post(block)
    }
    try {
      executor.execute {
        try {
          val value = work()
          reply { result.success(value) }
        } catch (e: Throwable) {
          reply { result.error("calendar", e.message, null) }
        }
      }
    } catch (e: Throwable) {
      // The executor was shut down (dispose) or rejected the task.
      reply { result.error("calendar", e.message, null) }
    }
  }

  /// Called from MainActivity.cleanUpFlutterEngine: stops the background
  /// thread and detaches the channel handler.
  fun dispose() {
    channel.setMethodCallHandler(null)
    executor.shutdown()
    pendingPermission = null
  }

  init {
    channel.setMethodCallHandler(this)
  }

  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "hasPermission" -> result.success(hasPermission())
      "requestPermission" -> requestPermission(result)
      "writableCalendars" ->
        if (hasPermission()) background(result) { writableCalendars() }
        else result.success(emptyList<Any>())
      "createEvent" ->
        if (hasPermission()) background(result) { createEvent(call) }
        else result.success(null)
      "deleteEvent" ->
        if (hasPermission()) background(result) { deleteEvent(call); null }
        else result.error("calendar", "no calendar permission", null)
      else -> result.notImplemented()
    }
  }

  private fun hasPermission(): Boolean =
    ContextCompat.checkSelfPermission(activity, Manifest.permission.READ_CALENDAR) ==
      PackageManager.PERMISSION_GRANTED &&
      ContextCompat.checkSelfPermission(activity, Manifest.permission.WRITE_CALENDAR) ==
      PackageManager.PERMISSION_GRANTED

  private fun requestPermission(result: MethodChannel.Result) {
    if (hasPermission()) {
      result.success(true)
      return
    }
    if (pendingPermission != null) {
      result.success(false)
      return
    }
    pendingPermission = result
    ActivityCompat.requestPermissions(
      activity,
      arrayOf(Manifest.permission.READ_CALENDAR, Manifest.permission.WRITE_CALENDAR),
      REQUEST_CODE,
    )
  }

  /// Called from MainActivity.onRequestPermissionsResult. Returns true when
  /// the result was ours.
  fun onPermissionResult(requestCode: Int, grantResults: IntArray): Boolean {
    if (requestCode != REQUEST_CODE) return false
    val granted =
      grantResults.isNotEmpty() && grantResults.all { it == PackageManager.PERMISSION_GRANTED }
    val pending = pendingPermission
    pendingPermission = null
    pending?.success(granted)
    return true
  }

  private fun writableCalendars(): List<Map<String, Any?>> {
    val out = ArrayList<Map<String, Any?>>()
    val projection = arrayOf(
      CalendarContract.Calendars._ID,
      CalendarContract.Calendars.CALENDAR_DISPLAY_NAME,
      CalendarContract.Calendars.ACCOUNT_NAME,
    )
    val selection =
      "${CalendarContract.Calendars.CALENDAR_ACCESS_LEVEL} >= ${CalendarContract.Calendars.CAL_ACCESS_CONTRIBUTOR}" +
        " AND ${CalendarContract.Calendars.VISIBLE} = 1"
    activity.contentResolver
      .query(CalendarContract.Calendars.CONTENT_URI, projection, selection, null, null)
      ?.use { c ->
        while (c.moveToNext()) {
          out.add(
            mapOf(
              "id" to c.getLong(0).toString(),
              "name" to (c.getString(1) ?: ""),
              "account" to c.getString(2),
            ),
          )
        }
      }
    return out
  }

  private fun createEvent(call: MethodCall): String? {
    val calendarId = (call.argument<String>("calendarId") ?: return null).toLongOrNull() ?: return null
    val startMillis = (call.argument<Number>("startMillis") ?: return null).toLong()
    val endMillis = (call.argument<Number>("endMillis") ?: return null).toLong()
    val values = ContentValues().apply {
      put(CalendarContract.Events.CALENDAR_ID, calendarId)
      put(CalendarContract.Events.TITLE, call.argument<String>("title") ?: "")
      put(CalendarContract.Events.DESCRIPTION, call.argument<String>("description") ?: "")
      put(CalendarContract.Events.DTSTART, startMillis)
      put(CalendarContract.Events.DTEND, endMillis)
      put(CalendarContract.Events.EVENT_TIMEZONE, TimeZone.getDefault().id)
    }
    val uri = activity.contentResolver.insert(CalendarContract.Events.CONTENT_URI, values) ?: return null
    return ContentUris.parseId(uri).toString()
  }

  private fun deleteEvent(call: MethodCall) {
    val eventId = call.argument<String>("eventId")?.toLongOrNull() ?: return
    val calendarId = call.argument<String>("calendarId")?.toLongOrNull() ?: return
    val uri = ContentUris.withAppendedId(CalendarContract.Events.CONTENT_URI, eventId)
    // Only delete when the event is still in the calendar we wrote it to.
    activity.contentResolver.delete(
      uri,
      "${CalendarContract.Events.CALENDAR_ID} = ?",
      arrayOf(calendarId.toString()),
    )
  }

  companion object {
    private const val REQUEST_CODE = 7311
  }
}
