// OWNER: engine agent (A).
// Full-database JSON export, shared through the system share sheet (on web,
// the browser's, falling back to a download).

import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/day_key.dart';
import '../../data/db/database.dart';

/// Key name for the integrity checksum in the export envelope.
const exportChecksumKey = 'checksum';

/// Computes a simple checksum of [data] for integrity verification.
///
/// Not cryptographic — detects corruption and casual tampering. Proper
/// HMAC signing would require the `crypto` package as a direct dependency,
/// which needs lead approval (see REMEDIATION_CRITICAL_HIGH.md).
int exportChecksumOf(Map<String, dynamic> data) {
  final json = const JsonEncoder().convert(data);
  var hash = 0;
  for (var i = 0; i < json.length; i++) {
    hash = ((hash << 5) - hash) + json.codeUnitAt(i);
    hash &= 0xFFFFFFFF;
  }
  return hash;
}

/// All tables as `{table_name: [row, ...]}`. DateTimes are ISO-8601 strings.
///
/// Wrapped with `app`, `schemaVersion`, `exportedAt` and `checksum`
/// ([now]) metadata. The [checksum] lets `parseExport` detect tampered or
/// corrupted backup files before any data is replaced.
Future<Map<String, Object?>> exportAllTables(
  AppDatabase db, {
  required DateTime now,
}) async {
  const serializer = ValueSerializer.defaults(
    serializeDateTimeValuesAsString: true,
  );
  final tables = <String, Object?>{};
  for (final table in db.allTables) {
    final rows = await db.select(table).get();
    tables[table.actualTableName] = [
      for (final row in rows)
        if (row is DataClass) row.toJson(serializer: serializer),
    ];
  }
  final envelope = <String, Object?>{
    'app': 'nutrition_app',
    'schemaVersion': db.schemaVersion,
    'exportedAt': now.toIso8601String(),
    'tables': tables,
  };
  final checksum = exportChecksumOf(envelope.cast<String, dynamic>());
  return {...envelope, exportChecksumKey: checksum.toString()};
}

/// Opens the share sheet with the export as a JSON file. On Android the file
/// is written to a temp directory first; the web has no file system, so it
/// shares the bytes and the browser downloads them if it can't share files.
///
/// The file is named after [now]'s day key. Errors (I/O, sharing) propagate
/// to the caller.
Future<ShareResult> shareExport(AppDatabase db, DateTime now) async {
  final data = await exportAllTables(db, now: now);
  return shareTextFile(
    name: 'nutrition-export-${dayKeyOf(now)}.json',
    mimeType: 'application/json',
    text: const JsonEncoder.withIndent(' ').convert(data),
    subject: 'Nutrition data export',
    title: 'Export data',
  );
}

/// Shares [text] as one file called [name] through the system share sheet.
/// On Android the file is written to a temp directory first; the web has no
/// file system, so it shares the bytes and the browser downloads them if it
/// can't share files. Errors (I/O, sharing) propagate to the caller.
Future<ShareResult> shareTextFile({
  required String name,
  required String mimeType,
  required String text,
  required String subject,
  required String title,
}) async {
  final XFile file;
  if (kIsWeb) {
    file = XFile.fromData(utf8.encode(text), name: name, mimeType: mimeType);
  } else {
    final dir = await getTemporaryDirectory();
    final path = '${dir.path}/$name';
    await File(path).writeAsString(text);
    file = XFile(path, mimeType: mimeType);
  }
  return SharePlus.instance.share(
    ShareParams(
      files: [file],
      fileNameOverrides: [name],
      subject: subject,
      title: title,
    ),
  );
}
