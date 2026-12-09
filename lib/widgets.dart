// The parts of the screen: colour blocks, dots, one row, and the help page.

import 'logic.dart';
import 'material.dart';

/// Text on the colour blocks is always dark, in light and dark mode.
const onColor = Color(0xFF15171C);

const groupColor = {
  Group.notBack: Color(0xFFFFD21F), // yellow: only you follow
  Group.mutual: Color(0xFF45C486), // green: yellow + blue = both
  Group.fans: Color(0xFF7FC2FF), // blue: only they follow
  Group.lost: Color(0xFFFF6F5B), // red: they left
  Group.gained: Color(0xFFE8EAEE),
};

const groupLabel = {
  Group.notBack: "Don't follow you back",
  Group.mutual: 'Follow each other',
  Group.fans: "You don't follow back",
  Group.lost: 'Unfollowed you',
  Group.gained: 'New followers',
};

const titleFont = TextStyle(
  fontFamily: 'Gabarito',
  fontWeight: FontWeight.w800,
  height: 1.05,
);

/// One colour block that you can tap.
class GroupBlock extends StatelessWidget {
  const GroupBlock({
    super.key,
    required this.group,
    required this.count,
    required this.selected,
    required this.onTap,
    this.dots,
  });

  final Group group;

  /// null = we don't know yet (we need a second file).
  final int? count;
  final bool selected;
  final VoidCallback onTap;

  /// The dots under the number. The two bottom blocks have no dots.
  final Widget? dots;

  @override
  Widget build(BuildContext context) {
    final big = dots != null;
    final number = FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Text(
        count == null ? '?' : formatCount(count!),
        style: titleFont.copyWith(fontSize: big ? 36 : 30, color: onColor),
      ),
    );
    final label = Text(
      groupLabel[group]!,
      style: const TextStyle(
        color: onColor,
        fontSize: 14,
        height: 1.2,
        fontWeight: FontWeight.w600,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: groupColor[group],
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  width: 7,
                  color: selected ? onColor : Colors.transparent,
                ),
              ),
            ),
            child: big
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      number,
                      const SizedBox(height: 4),
                      label,
                      const Spacer(),
                      const SizedBox(height: 12),
                      dots!,
                    ],
                  )
                : Row(
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 80),
                        child: number,
                      ),
                      const SizedBox(width: 10),
                      Expanded(child: label),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

/// The big picture: yellow, green and blue, with one dot for each account.
class Overlap extends StatelessWidget {
  const Overlap({
    super.key,
    required this.result,
    required this.selected,
    required this.onSelect,
  });

  final Result result;
  final Group selected;
  final ValueChanged<Group> onSelect;

  static const _groups = [Group.notBack, Group.mutual, Group.fans];
  static const _dotHeight = 130.0;

  @override
  Widget build(BuildContext context) {
    final counts = [for (final g in _groups) result.of(g).length];
    final total = counts.fold<int>(0, (a, b) => a + b);
    // Every block gets at least 28% of the width, so the words always fit.
    final flex = [
      for (final n in counts)
        (280 + 160 * (total == 0 ? 1 / 3 : n / total)).round(),
    ];
    final flexSum = flex.fold<int>(0, (a, b) => a + b);

    return LayoutBuilder(
      builder: (context, box) {
        final widths = [
          for (final f in flex) box.maxWidth * f / flexSum - 24,
        ];
        final plan = dotPlan(counts, widths, _dotHeight);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < _groups.length; i++)
                    Expanded(
                      flex: flex[i],
                      child: GroupBlock(
                        group: _groups[i],
                        count: counts[i],
                        selected: selected == _groups[i],
                        onTap: () => onSelect(_groups[i]),
                        dots: SizedBox(
                          height: _dotHeight,
                          width: double.infinity,
                          child: CustomPaint(
                            painter: _DotPainter(
                              (counts[i] / plan.unit).ceil(),
                              plan.size,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final g in const [Group.lost, Group.gained])
                    Expanded(
                      child: GroupBlock(
                        group: g,
                        count: result.knows(g) ? result.of(g).length : null,
                        selected: selected == g,
                        onTap: () => onSelect(g),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
              child: Text(
                plan.unit == 1
                    ? '1 dot = 1 account'
                    : '1 dot = ${formatCount(plan.unit)} accounts',
                style: TextStyle(
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _DotPainter extends CustomPainter {
  const _DotPainter(this.count, this.cell);
  final int count;
  final double cell;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = onColor;
    final fit = (size.width / cell).floor();
    final columns = fit < 1 ? 1 : fit;
    for (var i = 0; i < count; i++) {
      canvas.drawCircle(
        Offset(
          (i % columns + 0.32) * cell,
          (i ~/ columns + 0.5) * cell,
        ),
        cell * 0.32,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DotPainter old) =>
      old.count != count || old.cell != cell;
}

/// One account in the list. Tap the row to open the profile in Instagram.
class PersonRow extends StatelessWidget {
  const PersonRow({
    super.key,
    required this.name,
    required this.detail,
    required this.color,
    required this.faded,
    required this.onOpen,
    this.kept = false,
    this.onKeep,
  });

  final String name;
  final String detail;
  final Color color;

  /// Profiles you already opened are lighter.
  final bool faded;
  final VoidCallback onOpen;
  final bool kept;
  final VoidCallback? onKeep;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final letter = RegExp('[a-z0-9]').firstMatch(name)?.group(0) ?? '?';
    return InkWell(
      onTap: onOpen,
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.outlineVariant)),
        ),
        child: Row(
          children: [
            Opacity(
              opacity: faded ? 0.5 : 1,
              child: CircleAvatar(
                radius: 20,
                backgroundColor: color,
                child: Text(
                  letter.toUpperCase(),
                  style: titleFont.copyWith(fontSize: 18, color: onColor),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                      color: faded ? colors.onSurfaceVariant : colors.onSurface,
                    ),
                  ),
                  if (detail.isNotEmpty)
                    Text(
                      detail,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (onKeep != null)
              TextButton(onPressed: onKeep, child: Text(kept ? 'Undo' : 'Keep')),
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Icon(
                Icons.open_in_new,
                size: 20,
                color: colors.onSurfaceVariant,
                semanticLabel: 'Open in Instagram',
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "How to get the file" page.
class HowPage extends StatelessWidget {
  const HowPage({super.key});

  static const _steps = [
    (
      'Open the export page',
      'In Instagram: Settings > Accounts Center > Your information and '
          'permissions > Export your information.'
    ),
    ('Create export', 'Choose your profile, then Export to device.'),
    (
      'Pick only one thing',
      'In Customize information, keep only Followers and following.'
    ),
    (
      'Set All time and JSON',
      'Date range: All time. Format: JSON. If you skip All time, the list '
          'will be wrong.'
    ),
    (
      'Wait for the email',
      'Usually some minutes, sometimes a few hours. Download the ZIP.'
    ),
    (
      'Add the ZIP in this app',
      'Do it again next week. Then you will see who unfollowed you.'
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final yellow = groupColor[Group.notBack]!;
    return Scaffold(
      backgroundColor: yellow,
      appBar: AppBar(
        backgroundColor: yellow,
        foregroundColor: onColor,
        surfaceTintColor: Colors.transparent,
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
            16, 0, 16, 32 + MediaQuery.paddingOf(context).bottom),
        children: [
          Text(
            'How to get your file from Instagram',
            style: titleFont.copyWith(fontSize: 30, color: onColor),
          ),
          const SizedBox(height: 12),
          const Text(
            'Why not just search my name? Instagram does not let apps read '
            'follow lists by name. Apps that ask for your password can get '
            'your account blocked. This way is safe.',
            style: TextStyle(fontSize: 16, color: onColor, height: 1.35),
          ),
          const SizedBox(height: 20),
          for (final (i, step) in _steps.indexed)
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(width: 3, color: onColor)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 40,
                    child: Text(
                      '${i + 1}',
                      style: titleFont.copyWith(fontSize: 30, color: onColor),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          step.$1,
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: onColor,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          step.$2,
                          style: const TextStyle(fontSize: 16, color: onColor),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
