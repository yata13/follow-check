// The brain of the app: read Instagram's file and compare the lists.
// There is no Flutter UI here, so it is easy to test (see test/logic_test.dart).

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:archive/archive.dart';

/// One file the person picked on the phone.
class PickedFile {
  const PickedFile(this.name, this.bytes, this.modified);
  final String name;
  final Uint8List bytes;
  final DateTime modified;
}

/// A problem we can explain to the person in simple words.
class ReadError implements Exception {
  const ReadError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The two lists on one day ("snapshot").
/// Each map is: username -> time of the follow in milliseconds (0 = unknown).
class Snap {
  const Snap({
    required this.account,
    required this.date,
    required this.followers,
    required this.following,
  });

  final String account;
  final DateTime date;
  final Map<String, int> followers;
  final Map<String, int> following;

  Map<String, dynamic> toJson() => {
        'account': account,
        'date': date.millisecondsSinceEpoch,
        'followers': followers,
        'following': following,
      };

  factory Snap.fromJson(Map<String, dynamic> j) => Snap(
        account: j['account'] as String,
        date: DateTime.fromMillisecondsSinceEpoch(j['date'] as int),
        followers: Map<String, int>.from(j['followers'] as Map),
        following: Map<String, int>.from(j['following'] as Map),
      );
}

class Person {
  const Person(this.name, this.time);
  final String name;
  final int time;
}

/// The five lists in the app.
enum Group { notBack, mutual, fans, lost, gained }

class Result {
  const Result(this.now, this.before, this.groups);
  final Snap now;
  final Snap? before;
  final Map<Group, List<Person>> groups;

  List<Person> of(Group g) => groups[g] ?? const [];

  /// "lost" and "gained" need two files. With one file they are not known.
  bool knows(Group g) => groups.containsKey(g);
}

// ---------------------------------------------------------------- compare

/// People in [a] who are not in [b].
List<Person> _minus(Map<String, int> a, Map<String, int> b) => [
      for (final e in a.entries)
        if (!b.containsKey(e.key)) Person(e.key, e.value),
    ];

Result compare(Snap now, Snap? before) => Result(now, before, {
      Group.notBack: _minus(now.following, now.followers),
      Group.fans: _minus(now.followers, now.following),
      Group.mutual: [
        for (final e in now.followers.entries)
          if (now.following.containsKey(e.key)) Person(e.key, e.value),
      ],
      if (before != null) Group.lost: _minus(before.followers, now.followers),
      if (before != null) Group.gained: _minus(now.followers, before.followers),
    });

bool _sameNames(Map<String, int> a, Map<String, int> b) =>
    a.length == b.length && a.keys.every(b.containsKey);

/// All files of one account, newest first.
List<Snap> snapsOf(List<Snap> all, String account) =>
    all.where((s) => s.account == account).toList()
      ..sort((a, b) => b.date.compareTo(a.date));

/// Adds [s]. The same file added twice is saved only once.
/// We keep the newest [keep] files of each account.
List<Snap> addSnap(List<Snap> all, Snap s, {int keep = 12}) {
  final others = all.where((o) => o.account != s.account);
  final mine = all.where((o) =>
      o.account == s.account &&
      o.date != s.date &&
      !(_sameNames(o.followers, s.followers) &&
          _sameNames(o.following, s.following)));
  final sorted = snapsOf([...mine, s], s.account);
  return [...others, ...sorted.take(keep)];
}

/// Instagram's normal export is not "All time". Then the lists are cut and the
/// result is wrong. If everything is newer than about 1 year, we warn.
bool looksCut(Snap s) {
  final times = [...s.followers.values, ...s.following.values]
      .where((t) => t > 0)
      .toList();
  if (times.isEmpty) return false;
  final oldest = DateTime.fromMillisecondsSinceEpoch(times.reduce(min));
  return s.date.difference(oldest).inDays < 372;
}

// -------------------------------------------------------------- read files

final _fileName =
    RegExp(r'^(followers|following)(_\d+)?( ?\(\d+\))?\.(json|html?)$');
final _zipName = RegExp(r'^instagram-([a-z0-9._]+)-(\d{4}-\d{2}-\d{2})');
final _userName = RegExp(r'^[a-z0-9._]{1,60}$');
final _profileUrl =
    RegExp(r'instagram\.com/(?:_u/)?([^/?#"]+)', caseSensitive: false);
final _link = RegExp(r'<a\b[^>]*href="([^"]*instagram\.com/[^"]+)"',
    caseSensitive: false);

String _clean(Object? v) {
  var s = (v is String ? v : '').trim().toLowerCase();
  if (s.startsWith('@')) s = s.substring(1);
  return _userName.hasMatch(s) ? s : '';
}

String _fromUrl(Object? url) =>
    _clean(_profileUrl.firstMatch(url is String ? url : '')?.group(1));

void _readJson(String text, Map<String, int> into) {
  final Object? root = jsonDecode(text);
  // followers_1.json is a list. following.json is a map with one list inside.
  var list = const <dynamic>[];
  if (root is List) {
    list = root;
  } else if (root is Map) {
    for (final v in root.values) {
      if (v is List) {
        list = v;
        break;
      }
    }
  }
  for (final item in list) {
    if (item is! Map) continue;
    final data = item['string_list_data'];
    final first = data is List && data.isNotEmpty && data.first is Map
        ? data.first as Map
        : const <String, dynamic>{};
    // Old files have the name in "value". New files have it in "title".
    var name = _clean(first['value']);
    if (name.isEmpty) name = _clean(item['title']);
    if (name.isEmpty) name = _fromUrl(first['href']);
    if (name.isEmpty) continue;
    final t = first['timestamp'];
    into[name] = t is num ? t.toInt() * 1000 : 0;
  }
}

void _readHtml(String text, Map<String, int> into) {
  for (final m in _link.allMatches(text)) {
    final name = _fromUrl(m.group(1));
    if (name.isNotEmpty) into[name] = 0;
  }
}

class _Parts {
  final followers = <String, int>{};
  final following = <String, int>{};
  bool hasFollowers = false;
  bool hasFollowing = false;
  DateTime? date;

  void add(String path, Uint8List Function() bytes, DateTime day) {
    final m = _fileName.firstMatch(path.split('/').last.toLowerCase());
    if (m == null) return;
    final isFollowers = m.group(1) == 'followers';
    final text = utf8.decode(bytes(), allowMalformed: true);
    final into = isFollowers ? followers : following;
    if (text.trimLeft().startsWith('<')) {
      _readHtml(text, into);
    } else {
      _readJson(text, into);
    }
    if (isFollowers) {
      hasFollowers = true;
    } else {
      hasFollowing = true;
    }
    if (date == null || day.isAfter(date!)) date = day;
  }
}

bool _isZip(Uint8List b) => b.length > 3 && b[0] == 0x50 && b[1] == 0x4B;

/// Reads the picked files. Throws [ReadError] with a simple message.
List<Snap> readFiles(List<PickedFile> files) {
  final found = <String, _Parts>{};
  try {
    for (final f in files) {
      if (!_isZip(f.bytes)) {
        found
            .putIfAbsent('My account', _Parts.new)
            .add(f.name, () => f.bytes, f.modified);
        continue;
      }
      // The ZIP name has the account: instagram-NAME-2026-12-08-xxxx.zip
      final m = _zipName.firstMatch(f.name.toLowerCase());
      final account = m == null ? 'My account' : '@${m.group(1)}';
      final nameDate =
          m == null ? null : DateTime.tryParse('${m.group(2)} 12:00:00');
      for (final e in ZipDecoder().decodeBytes(f.bytes).files) {
        if (!e.isFile) continue;
        final d = e.lastModDateTime;
        found.putIfAbsent(account, _Parts.new).add(
              e.name,
              () => e.readBytes() ?? Uint8List(0),
              d.year > 2010 ? d : nameDate ?? f.modified,
            );
      }
    }
  } on FormatException {
    throw const ReadError(
        'This file is broken. Download it again from Instagram.');
  }

  found.removeWhere((_, p) => !p.hasFollowers && !p.hasFollowing);
  if (found.isEmpty) {
    throw const ReadError(
        'I did not find followers in this file. In Instagram, choose '
        '"Followers and following", then try again.');
  }
  return [
    for (final e in found.entries) _finish(e.key, e.value),
  ];
}

Snap _finish(String account, _Parts p) {
  if (!p.hasFollowers || !p.hasFollowing) {
    final have = p.hasFollowers ? 'followers' : 'following';
    final miss = p.hasFollowers ? 'following' : 'followers';
    throw ReadError('I found "$have" but not "$miss". Add the full ZIP, or '
        'choose both files together.');
  }
  if (p.followers.isEmpty && p.following.isEmpty) {
    throw const ReadError('The file is empty. Ask Instagram for a new one '
        'with date range "All time".');
  }
  return Snap(
    account: account,
    date: p.date!,
    followers: p.followers,
    following: p.following,
  );
}

// ------------------------------------------------------------ small helpers

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String formatDate(DateTime d) => '${d.day} ${_months[d.month - 1]} ${d.year}';

/// 12000 -> 12,000
String formatCount(int n) => n
    .toString()
    .replaceAllMapped(RegExp(r'\B(?=(\d{3})+$)'), (_) => ',');

/// How big each dot is, and how many accounts one dot means, so that all dots
/// fit in boxes with these [widths] and this [height].
({double size, int unit}) dotPlan(
    List<int> counts, List<double> widths, double height) {
  for (final unit in const [1, 2, 5, 10, 20, 50, 100, 500, 1000, 5000]) {
    for (var size = 22.0; size >= 5; size -= 0.5) {
      var fits = true;
      for (var i = 0; i < counts.length; i++) {
        final room = (widths[i] / size).floor() * (height / size).floor();
        if (room < (counts[i] / unit).ceil()) fits = false;
      }
      if (fits) return (size: size, unit: unit);
    }
  }
  return (size: 5.0, unit: 50000);
}

/// Made-up accounts, so the app is not empty the first time.
List<Snap> exampleSnaps(DateTime now) {
  final r = Random(77);
  const a = [
    'blue', 'paper', 'quiet', 'tiny', 'golden', 'lazy', 'brave', //
    'salty', 'cosmic', 'wooden', 'rainy', 'happy', 'silver', 'dusty',
  ];
  const b = [
    'teapot', 'lantern', 'bicycle', 'mango', 'kite', 'camera', //
    'pigeon', 'guitar', 'ladder', 'cactus', 'button', 'rocket',
  ];
  final names = [
    for (final x in a)
      for (final y in b) '${x}_$y',
  ]..shuffle(r);
  int old() => now
      .subtract(Duration(days: 20 + r.nextInt(1500)))
      .millisecondsSinceEpoch;

  final followers = <String, int>{
    for (final n in names.sublist(0, 88)) n: old(),
    for (final n in names.sublist(129, 156)) n: old(),
  };
  final following = <String, int>{
    for (final n in names.sublist(0, 129)) n: old(),
  };
  final before = <String, int>{
    for (final e in followers.entries.skip(9)) e.key: e.value,
    for (final n in names.sublist(124, 129)) n: old(),
    for (final n in names.sublist(156, 158)) n: old(),
  };
  for (var i = 0; i < 9; i++) {
    followers[names[i]] =
        now.subtract(Duration(days: i % 6 + 1)).millisecondsSinceEpoch;
  }
  return [
    Snap(
        account: 'Example',
        date: now,
        followers: followers,
        following: following),
    Snap(
        account: 'Example',
        date: now.subtract(const Duration(days: 7)),
        followers: before,
        following: following),
  ];
}
