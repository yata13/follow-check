// The main screen.

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:url_launcher/url_launcher.dart';

import 'logic.dart';
import 'material.dart';
import 'store.dart';
import 'widgets.dart';

enum SortBy { newest, oldest, name }

class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.store});
  final Store store;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final _search = TextEditingController();
  final _scroll = ScrollController();

  late AppData _data;
  late Result _result;
  bool _example = true;

  /// Before the first real file, the fake accounts show only when asked.
  bool _showExample = false;
  bool _busy = false;
  String _message = '';
  bool _messageIsError = false;

  Group _group = Group.notBack;
  SortBy _sort = SortBy.newest;
  bool _showKept = false;
  DateTime? _compareWith;

  @override
  void initState() {
    super.initState();
    _useExample();
    _loadSaved();
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ data

  void _useExample() {
    _data = AppData(snaps: exampleSnaps(DateTime.now()), account: 'Example');
    _example = true;
    _showExample = false;
    _say('These are example accounts. Add your own file to see your real '
        'list.');
    _calculate();
  }

  Future<void> _loadSaved() async {
    final saved = await widget.store.load();
    // If the person was faster and already added a file, keep that one.
    if (saved == null || !mounted || !_example) return;
    setState(() {
      _data = saved;
      _example = false;
      _calculate();
      _say('Your file from ${formatDate(_result.now.date)} is open. Add a '
          'newer one to check again.');
    });
  }

  void _say(String text, {bool error = false}) {
    _message = text;
    _messageIsError = error;
  }

  /// Call this after every change of files or account.
  void _calculate() {
    var mine = snapsOf(_data.snaps, _data.account ?? '');
    if (mine.isEmpty) {
      _data.account = _data.snaps.first.account;
      mine = snapsOf(_data.snaps, _data.account!);
    }
    final older = mine.skip(1).toList();
    Snap? before = older.isEmpty ? null : older.first;
    for (final s in older) {
      if (s.date == _compareWith) before = s;
    }
    _result = compare(mine.first, before);
  }

  Future<void> _addFile() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final picked = await openFiles();
      if (picked.isEmpty) return;
      final files = [
        for (final x in picked)
          PickedFile(x.name, await x.readAsBytes(), DateTime.now()),
      ];
      // compute() works in the background, so the screen does not freeze.
      final snaps = await compute(readFiles, files);
      if (!mounted) return;

      if (_example) {
        _data = AppData();
        _example = false;
      }
      for (final s in snaps) {
        _data.snaps = addSnap(_data.snaps, s);
      }
      _data.account = snaps.last.account;
      _compareWith = null;
      _showKept = false;
      _calculate();
      var text = _describe(snaps.last);
      if (!await widget.store.save(_data)) {
        text += ' But the phone could not save it. Keep the ZIP file.';
      }
      _say(text);
      _toTop();
    } on ReadError catch (e) {
      _say(e.message, error: true);
      _toTop();
    } catch (_) {
      _say(
        'I could not open this file. It may be too big. In Instagram, export '
        'only "Followers and following".',
        error: true,
      );
      _toTop();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The result message is at the top, so go there to show it.
  void _toTop() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          0,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _describe(Snap added) {
    final before = _result.before;
    var text = _result.now.date != added.date
        ? 'This file is older (${formatDate(added.date)}). I use it to compare.'
        : before != null
            ? 'Done. Compared with your file from ${formatDate(before.date)}.'
            : 'Done. Add a new file next week to see who unfollowed you.';
    if (looksCut(added)) {
      text += ' Check: did you choose "All time" in Instagram? Everything here '
          'is less than about 1 year old, so some people may be missing.';
    }
    return text;
  }

  // ------------------------------------------------------------ actions

  String _key(String name) => '${_data.account}|$name';

  int _keptCount() => _result
      .of(Group.notBack)
      .where((p) => _data.keep.contains(_key(p.name)))
      .length;

  void _toggleKeep(String name) {
    setState(() {
      final k = _key(name);
      if (!_data.keep.remove(k)) _data.keep.add(k);
      if (_keptCount() == 0) _showKept = false;
    });
    if (!_example) widget.store.save(_data);
  }

  Future<void> _open(String name) async {
    if (_example) {
      _toast('This is only an example account.');
      return;
    }
    var ok = false;
    try {
      ok = await launchUrl(
        Uri.parse('https://www.instagram.com/$name/'),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      ok = false;
    }
    if (!mounted) return;
    if (!ok) {
      _toast('I could not open Instagram.');
      return;
    }
    setState(() => _data.opened.add(_key(name)));
    widget.store.save(_data);
  }

  Future<void> _copy(List<Person> people) async {
    await Clipboard.setData(
      ClipboardData(text: people.map((p) => p.name).join('\n')),
    );
    if (mounted) _toast('Copied ${formatCount(people.length)} names.');
  }

  void _openHow() => Navigator.push(
        context,
        MaterialPageRoute<void>(builder: (_) => const HowPage()),
      );

  void _toast(String text) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _askDelete() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete saved data?'),
        content: const Text(
            'This deletes all files saved in this app. Your Instagram account '
            'does not change.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (yes != true) return;
    try {
      await widget.store.clear();
    } catch (_) {
      if (mounted) _toast('I could not delete the data.');
      return;
    }
    if (!mounted) return;
    setState(() {
      _group = Group.notBack;
      _showKept = false;
      _compareWith = null;
      _search.clear();
      _useExample();
    });
  }

  // ------------------------------------------------------------ list

  List<Person> _visible() {
    final q = _search.text.trim().toLowerCase().replaceFirst('@', '');
    final people = _result.of(_group).where((p) {
      if (_group == Group.notBack &&
          _data.keep.contains(_key(p.name)) != _showKept) {
        return false;
      }
      return p.name.contains(q);
    }).toList();
    people.sort((a, b) {
      final byTime = switch (_sort) {
        SortBy.newest => b.time.compareTo(a.time),
        SortBy.oldest => a.time.compareTo(b.time),
        SortBy.name => 0,
      };
      return byTime != 0 ? byTime : a.name.compareTo(b.name);
    });
    return people;
  }

  String _detail(Person p) {
    final verb = _group == Group.notBack ? 'You followed' : 'Followed you';
    return [
      if (p.time > 0)
        '$verb ${formatDate(DateTime.fromMillisecondsSinceEpoch(p.time))}',
      if (_group == Group.lost)
        _result.now.following.containsKey(p.name)
            ? 'You still follow them'
            : 'You do not follow them',
      if (_data.opened.contains(_key(p.name))) 'Opened',
    ].join(', ');
  }

  String get _explain => switch (_group) {
        Group.notBack =>
          'You follow them. They do not follow you. Tap a name to open the '
              'profile and unfollow there. Keep hides people you want to keep.',
        Group.mutual => 'You follow them and they follow you.',
        Group.fans => 'They follow you. You do not follow them.',
        Group.lost =>
          'They were in your old file and are not in the new one. Sometimes a '
              'person only changed their name or closed the account.',
        Group.gained => 'They are in your new file and were not in the old one.',
      };

  String _emptyText(int kept) {
    if (_example && _search.text.trim().isNotEmpty) {
      return 'These are example accounts, so your name is not here. Add your '
          'Instagram file first.';
    }
    if (!_result.knows(_group)) {
      return 'I need two files to see this. Add one now, then a new one after '
          'some days.';
    }
    if (_search.text.trim().isNotEmpty) return 'No name like this here.';
    return switch (_group) {
      Group.notBack => kept > 0
          ? 'All done. The rest are people you chose to keep.'
          : 'Everyone you follow also follows you.',
      Group.mutual => 'No one yet.',
      Group.fans => 'You follow all your followers.',
      Group.lost => 'Good news: no one left between these two files.',
      Group.gained => 'No new followers between these two files.',
    };
  }

  // ------------------------------------------------------------ screen

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final people = _visible();
    final kept = _keptCount();

    return Scaffold(
      appBar: AppBar(
        title: Text(
          'Follow Check',
          style: titleFont.copyWith(fontSize: 26, color: colors.onSurface),
        ),
        centerTitle: false,
        surfaceTintColor: Colors.transparent,
        actions: [
          IconButton(
            tooltip: 'How to get the file',
            icon: const Icon(Icons.help_outline),
            onPressed: _openHow,
          ),
          if (!_example)
            IconButton(
              tooltip: 'Delete saved data',
              icon: const Icon(Icons.delete_outline),
              onPressed: _busy ? null : _askDelete,
            ),
        ],
        bottom: _example && _showExample ? _exampleBar() : null,
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _busy ? null : _addFile,
        backgroundColor: colors.primary,
        foregroundColor: colors.onPrimary,
        icon: _busy
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: colors.onPrimary,
                ),
              )
            : const Icon(Icons.add),
        label: Text(_busy ? 'Reading…' : 'Add Instagram file'),
      ),
      body: _example && !_showExample
          ? _startScreen(colors)
          : CustomScrollView(
        controller: _scroll,
        slivers: [
          SliverToBoxAdapter(child: _top(colors)),
          SliverToBoxAdapter(child: _listHeader(colors, people, kept)),
          if (people.isEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  _emptyText(kept),
                  style: TextStyle(
                      fontSize: 16, color: colors.onSurfaceVariant),
                ),
              ),
            )
          else
            SliverList.builder(
              itemCount: people.length,
              itemBuilder: (context, i) {
                final p = people[i];
                final k = _key(p.name);
                return PersonRow(
                  key: ValueKey(k),
                  name: p.name,
                  detail: _detail(p),
                  color: groupColor[_group]!,
                  faded: _data.opened.contains(k),
                  onOpen: () => _open(p.name),
                  kept: _data.keep.contains(k),
                  onKeep: _group == Group.notBack
                      ? () => _toggleKeep(p.name)
                      : null,
                );
              },
            ),
          // Space so the button does not cover the last name.
          SliverToBoxAdapter(
            child: SizedBox(height: 100 + MediaQuery.paddingOf(context).bottom),
          ),
        ],
      ),
    );
  }

  /// First screen, before any real file: only the steps, no fake numbers.
  Widget _startScreen(ColorScheme colors) => ListView(
        controller: _scroll,
        padding: EdgeInsets.only(
          bottom: 100 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          if (_messageIsError) _messageBox(colors),
          _startCard(),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: OutlinedButton(
              onPressed: () => setState(() => _showExample = true),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 48),
              ),
              child: const Text('See an example first'),
            ),
          ),
        ],
      );

  PreferredSizeWidget _exampleBar() => PreferredSize(
        preferredSize: const Size.fromHeight(52),
        child: Material(
          color: groupColor[Group.notBack],
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                const SizedBox(width: 16),
                const Expanded(
                  child: Text(
                    'Example: not real accounts',
                    style: TextStyle(
                      color: onColor,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _showExample = false;
                    _search.clear();
                  }),
                  style: TextButton.styleFrom(foregroundColor: onColor),
                  child: const Text('Close'),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
        ),
      );

  Widget _messageBox(ColorScheme colors) => Container(
        width: double.infinity,
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 14),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: _messageIsError
              ? groupColor[Group.lost]
              : colors.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          _message,
          style: TextStyle(
            fontSize: 15,
            color: _messageIsError ? onColor : colors.onSurface,
          ),
        ),
      );

  Widget _top(ColorScheme colors) {
    final accounts = {for (final s in _data.snaps) s.account}.toList();
    final older = snapsOf(_data.snaps, _data.account!).skip(1).toList();
    final before = _result.before;
    final small = TextStyle(fontSize: 14, color: colors.onSurfaceVariant);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!_example || _messageIsError) _messageBox(colors),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'You follow ${formatCount(_result.now.following.length)}',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '${formatCount(_result.now.followers.length)} follow you',
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
        Overlap(
          result: _result,
          selected: _group,
          onSelect: (g) => setState(() {
            _group = g;
            _showKept = false;
          }),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Wrap(
            spacing: 16,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (accounts.length > 1)
                DropdownButton<String>(
                  value: _data.account,
                  items: [
                    for (final a in accounts)
                      DropdownMenuItem(value: a, child: Text(a)),
                  ],
                  onChanged: (a) {
                    setState(() {
                      _data.account = a;
                      _compareWith = null;
                      _showKept = false;
                      _calculate();
                      _say('Now showing $a, file from '
                          '${formatDate(_result.now.date)}.');
                    });
                    widget.store.save(_data);
                  },
                ),
              if (before == null)
                Text('Red and grey need a second, newer file', style: small)
              else if (older.length == 1)
                Text(
                  'Red and grey: ${formatDate(before.date)} to '
                  '${formatDate(_result.now.date)}',
                  style: small,
                )
              else
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Compare with ', style: small),
                    DropdownButton<DateTime>(
                      value: before.date,
                      items: [
                        for (final s in older)
                          DropdownMenuItem(
                            value: s.date,
                            child: Text(formatDate(s.date)),
                          ),
                      ],
                      onChanged: (d) => setState(() {
                        _compareWith = d;
                        _calculate();
                      }),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ],
    );
  }

  /// Shown until the person adds a real file.
  Widget _startCard() {
    const text = TextStyle(fontSize: 16, color: onColor, height: 1.35);
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.fromLTRB(16, 4, 16, 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: groupColor[Group.notBack],
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Start here',
            style: titleFont.copyWith(fontSize: 28, color: onColor),
          ),
          const SizedBox(height: 8),
          const Text(
            "You can't search your name. Instagram does not let apps read "
            'follow lists by name. Do this:',
            style: text,
          ),
          const SizedBox(height: 8),
          const Text(
            '1. Ask Instagram for your followers file.\n'
            '2. Download the ZIP. This can take some hours.\n'
            '3. Tap Add Instagram file.',
            style: text,
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: _openHow,
            style: FilledButton.styleFrom(
              backgroundColor: onColor,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 48),
            ),
            child: const Text('Show me how'),
          ),
        ],
      ),
    );
  }

  Widget _listHeader(ColorScheme colors, List<Person> people, int kept) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  groupLabel[_group]!,
                  key: const ValueKey('list-title'),
                  style:
                      titleFont.copyWith(fontSize: 26, color: colors.onSurface),
                ),
              ),
              IconButton(
                tooltip: 'Copy names',
                icon: const Icon(Icons.copy),
                onPressed: people.isEmpty ? null : () => _copy(people),
              ),
            ],
          ),
          Text(
            _explain,
            style: TextStyle(fontSize: 15, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            autocorrect: false,
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Search in this list',
              prefixIcon: Icon(Icons.search),
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          Wrap(
            spacing: 16,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              DropdownButton<SortBy>(
                value: _sort,
                items: const [
                  DropdownMenuItem(
                      value: SortBy.newest, child: Text('Newest first')),
                  DropdownMenuItem(
                      value: SortBy.oldest, child: Text('Oldest first')),
                  DropdownMenuItem(value: SortBy.name, child: Text('A to Z')),
                ],
                onChanged: (s) => setState(() => _sort = s ?? _sort),
              ),
              if (_group == Group.notBack && kept > 0)
                TextButton(
                  onPressed: () => setState(() => _showKept = !_showKept),
                  child: Text(_showKept ? 'Back to list' : 'Kept ($kept)'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
