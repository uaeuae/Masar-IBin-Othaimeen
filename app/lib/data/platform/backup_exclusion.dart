import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart';

/// Keeps a directory out of the phone's cloud backup.
///
/// iOS backs up Application Support along with Documents, so downloaded audio
/// (re-downloadable, and gigabytes of it) would otherwise land in the user's
/// iCloud backup, which Apple's data storage guidelines forbid. Only
/// `isExcludedFromBackup` keeps it out. Setting it on the folder covers every
/// file inside it.
///
/// Android needs no call: `res/xml/data_extraction_rules.xml` and
/// `backup_rules.xml` exclude the same folder in the manifest.
class BackupExclusion {
  static const _channel = MethodChannel('app.masar.talib/storage');

  static Future<void> exclude(Directory dir) async {
    if (!Platform.isIOS) return;
    try {
      await _channel.invokeMethod<void>('excludeFromBackup', {
        'path': dir.path,
      });
    } catch (error) {
      // A missed exclusion bloats a backup. It must never stop a download.
      debugPrint('could not exclude ${dir.path} from backup: $error');
    }
  }
}
