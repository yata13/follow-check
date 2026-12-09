import 'home.dart';
import 'material.dart';
import 'store.dart';

void main() => runApp(FollowCheckApp(store: Store()));

class FollowCheckApp extends StatelessWidget {
  const FollowCheckApp({super.key, required this.store});

  /// Where the app saves data. Tests give a fake one.
  final Store store;

  ThemeData _theme(Brightness b) {
    final dark = b == Brightness.dark;
    final ink = dark ? const Color(0xFFF2F3F5) : const Color(0xFF15171C);
    final bg = dark ? const Color(0xFF14161A) : Colors.white;
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF15171C),
      brightness: b,
    ).copyWith(
      primary: ink,
      onPrimary: bg,
      surface: bg,
      onSurface: ink,
      onSurfaceVariant:
          dark ? const Color(0xFFAAB0BB) : const Color(0xFF565B66),
      outlineVariant: dark ? const Color(0xFF343841) : const Color(0xFFD9DCE1),
      surfaceContainerHighest:
          dark ? const Color(0xFF1F2228) : const Color(0xFFF3F4F6),
    );
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: bg,
    );
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Follow Check',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: HomePage(store: store),
      );
}
