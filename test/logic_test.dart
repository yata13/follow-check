import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:follow_check/logic.dart';
import 'package:follow_check/store.dart';

/// Old style: the name is in "value". New style: the name is in "title".
Map<String, dynamic> entry(String name, {bool newStyle = false}) => {
      'title': newStyle ? name : '',
      'media_list_data': <dynamic>[],
      'string_list_data': [
        {
          'href': 'https://www.instagram.com/${newStyle ? '_u/' : ''}$name',
          if (!newStyle) 'value': name,
          'timestamp': 1600000000,
        },
      ],
    };

PickedFile file(String name, String text) => PickedFile(
    name, Uint8List.fromList(utf8.encode(text)), DateTime(2026, 12, 8));

PickedFile zip(String name, DateTime date, List<String> followers,
    List<String> following) {
  const dir = 'connections/followers_and_following';
  final files = {
    '$dir/followers_1.json': [for (final n in followers.take(2)) entry(n)],
    '$dir/followers_2.json': [for (final n in followers.skip(2)) entry(n)],
    '$dir/following.json': {
      'relationships_following': [
        for (final n in following) entry(n, newStyle: true),
      ],
    },
    // The app must not read these two.
    '$dir/following_hashtags.json': {
      'x': [entry('trap1')],
    },
    '$dir/recently_unfollowed_profiles.json': {
      'x': [entry('trap2')],
    },
  };
  final archive = Archive();
  files.forEach((path, content) {
    archive.add(ArchiveFile.string(path, jsonEncode(content))
      ..lastModTime = date.millisecondsSinceEpoch ~/ 1000);
  });
  return PickedFile(name, Uint8List.fromList(ZipEncoder().encode(archive)),
      DateTime(2026, 12, 8));
}

List<String> names(Result r, Group g) =>
    [for (final p in r.of(g)) p.name]..sort();

void main() {
  final oldZip = zip('instagram-studio.one-2026-12-01-abc.zip',
      DateTime(2026, 12, 1, 9), ['a1', 'b1', 'c1', 'gone.x'], ['a1', 'zz_no', 'gone.x']);
  final newZip = zip('instagram-studio.one-2026-12-08-abc.zip',
      DateTime(2026, 12, 8, 9), ['a1', 'b1', 'c1', 'newbie'], ['a1', 'zz_no', 'gone.x']);

  test('reads the ZIP, the account name and the date', () {
    final s = readFiles([newZip]).single;
    expect(s.account, '@studio.one');
    expect(formatDate(s.date), '8 Dec 2026');
    expect(s.followers.keys, unorderedEquals(['a1', 'b1', 'c1', 'newbie']));
    expect(s.following.keys, unorderedEquals(['a1', 'zz_no', 'gone.x']));
  });

  test('one file: follow back lists work, unfollowers are not known', () {
    final r = compare(readFiles([newZip]).single, null);
    expect(names(r, Group.notBack), ['gone.x', 'zz_no']);
    expect(names(r, Group.mutual), ['a1']);
    expect(names(r, Group.fans), ['b1', 'c1', 'newbie']);
    expect(r.knows(Group.lost), isFalse);
  });

  test('two files in any order: finds who left and who is new', () {
    var all = addSnap([], readFiles([newZip]).single);
    all = addSnap(all, readFiles([oldZip]).single);
    final mine = snapsOf(all, '@studio.one');
    final r = compare(mine[0], mine[1]);
    expect(names(r, Group.lost), ['gone.x']);
    expect(names(r, Group.gained), ['newbie']);
  });

  test('the same file two times is saved one time', () {
    var all = addSnap([], readFiles([newZip]).single);
    all = addSnap(all, readFiles([newZip]).single);
    expect(all, hasLength(1));
  });

  test('two accounts do not mix', () {
    final other = zip('instagram-other-2026-12-08-x.zip', DateTime(2026, 12, 8),
        ['q1'], ['q2']);
    final all = addSnap([readFiles([newZip]).single], readFiles([other]).single);
    expect(snapsOf(all, '@other'), hasLength(1));
    expect(snapsOf(all, '@studio.one'), hasLength(1));
  });

  test('reads HTML files too', () {
    String page(String url) =>
        '<html><body><a target="_blank" href="$url">x</a></body></html>';
    final s = readFiles([
      file('followers_1.html', page('https://www.instagram.com/h_one')),
      file('following.html', page('https://www.instagram.com/_u/h_two')),
    ]).single;
    expect(s.followers.keys, ['h_one']);
    expect(s.following.keys, ['h_two']);
  });

  test('wrong files give a clear message', () {
    Matcher says(String t) => throwsA(
        isA<ReadError>().having((e) => e.message, 'message', contains(t)));
    expect(() => readFiles([file('photo.txt', 'hi')]), says('did not find'));
    expect(() => readFiles([file('following.json', '[]')]),
        says('not "followers"'));
    expect(() => readFiles([file('followers_1.json', '{broken')]),
        says('broken'));
  });

  test('warns when the export is not "All time"', () {
    Snap s(DateTime oldest) => Snap(
          account: 'a',
          date: DateTime(2026, 12, 8),
          followers: {'x': oldest.millisecondsSinceEpoch},
          following: const {},
        );
    expect(looksCut(s(DateTime(2026, 3, 1))), isTrue);
    expect(looksCut(s(DateTime(2020, 3, 1))), isFalse);
  });

  test('save and load gives the same data', () {
    final data = AppData(
      snaps: [readFiles([newZip]).single],
      keep: {'@studio.one|zz_no'},
      account: '@studio.one',
    );
    final back = AppData.fromJson(
        jsonDecode(jsonEncode(data.toJson())) as Map<String, dynamic>);
    expect(back.account, '@studio.one');
    expect(back.keep, {'@studio.one|zz_no'});
    expect(back.snaps.single.followers, data.snaps.single.followers);
    expect(back.snaps.single.date, data.snaps.single.date);
  });

  test('dots always fit, and big accounts group the dots', () {
    final small = dotPlan([41, 88, 27], [90, 120, 80], 130);
    expect(small.unit, 1);
    final big = dotPlan([900, 6000, 6000], [90, 120, 80], 130);
    expect(big.unit, greaterThan(1));
    expect((80 / big.size).floor() * (130 / big.size).floor(),
        greaterThanOrEqualTo((6000 / big.unit).ceil()));
  });

  test('numbers are easy to read', () {
    expect(formatCount(7), '7');
    expect(formatCount(12000), '12,000');
    expect(formatCount(1234567), '1,234,567');
  });
}
