import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The TV's sign-in lives in the Android preferences file `tv_account` (TvAccountStore.PREFS); it must never leave the
/// device, in a system backup, a device transfer or the app's own library backup.
void main() {
  String read(String path) => File(path).readAsStringSync();
  const main = 'android/app/src/main';
  const excluded = '<exclude domain="sharedpref" path="tv_account.xml" />';

  test('the manifest turns backup off and names the rules that leave tv_account out', () {
    final manifest = read('$main/AndroidManifest.xml');
    expect(manifest, contains('android:allowBackup="false"'));
    expect(manifest, contains('android:dataExtractionRules="@xml/data_extraction_rules"'));
    expect(manifest, contains('android:fullBackupContent="@xml/backup_rules"'));
  });

  test('tv_account is left out of cloud backups and device transfers', () {
    final rules = read('$main/res/xml/data_extraction_rules.xml');
    for (final section in ['cloud-backup', 'device-transfer']) {
      final body = RegExp('<$section>(.*?)</$section>', dotAll: true).firstMatch(rules)?.group(1);
      expect(body, isNotNull, reason: section);
      expect(body, contains(excluded), reason: section);
    }
    expect(read('$main/res/xml/backup_rules.xml'), contains(excluded));
  });

  test('the store uses that file, and the library backup reads no preferences at all', () {
    expect(read('$main/kotlin/app/sapoche/tv/TvAccountStore.kt'), contains('const val PREFS = "tv_account"'));
    for (final file in ['LibraryBackup.kt', 'BackupFiles.kt']) {
      final source = read('$main/kotlin/app/sapoche/$file');
      expect(source, isNot(contains('SharedPreferences')), reason: file);
      expect(source, isNot(contains('tv_account')), reason: file);
    }
  });
}
