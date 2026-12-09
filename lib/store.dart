// Saves everything in one small file on the phone. Nothing goes online.

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'logic.dart';

class AppData {
  AppData({
    List<Snap>? snaps,
    Set<String>? keep,
    Set<String>? opened,
    this.account,
  })  : snaps = snaps ?? [],
        keep = keep ?? {},
        opened = opened ?? {};

  List<Snap> snaps;

  /// People the user wants to keep, and profiles already opened.
  /// Saved as "account|name", because you can check more than one account.
  final Set<String> keep;
  final Set<String> opened;
  String? account;

  Map<String, dynamic> toJson() => {
        'version': 1,
        'account': account,
        'keep': keep.toList(),
        'opened': opened.toList(),
        'snaps': [for (final s in snaps) s.toJson()],
      };

  factory AppData.fromJson(Map<String, dynamic> j) => AppData(
        account: j['account'] as String?,
        keep: {...(j['keep'] as List).cast<String>()},
        opened: {...(j['opened'] as List).cast<String>()},
        snaps: [
          for (final s in j['snaps'] as List)
            Snap.fromJson(s as Map<String, dynamic>),
        ],
      );
}

class Store {
  Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    return File('${dir.path}/follow_check.json');
  }

  /// Gives null if there is nothing saved, or the saved file is broken.
  Future<AppData?> load() async {
    try {
      final f = await _file();
      if (!await f.exists()) return null;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final data = AppData.fromJson(j);
      return data.snaps.isEmpty ? null : data;
    } catch (_) {
      return null;
    }
  }

  // Saves wait in a line, one after one, so two saves never mix.
  Future<void> _last = Future<void>.value();

  /// Gives false if the phone could not save (for example, no space).
  Future<bool> save(AppData data) {
    final text = jsonEncode(data.toJson());
    final job = _last.then((_) => _write(text));
    _last = job;
    return job;
  }

  Future<bool> _write(String text) async {
    try {
      final f = await _file();
      // Write a new file first, then swap. A crash can't break the old one.
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(text, flush: true);
      await tmp.rename(f.path);
      return true;
    } catch (_) {
      return false;
    }
  }

  Future<void> clear() async {
    await _last;
    final f = await _file();
    if (await f.exists()) await f.delete();
  }
}
