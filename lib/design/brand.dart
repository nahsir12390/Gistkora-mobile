import 'package:flutter/material.dart';

abstract final class Brand {
  static const coral = Color(0xffff6252);
  static const actionInk = Color(0xffa12639);
  static const plum = Color(0xff32133d);
  static const cream = Color(0xfffff6f1);
  static const blush = Color(0xffffe2e3);
  static const lavender = Color(0xffe8dfff);
  static const teal = Color(0xff35b6a4);
  static const muted = Color(0xff67596b);
  static const purple = Color(0xff6b2b72);
  static const border = Color(0xfff5e7e5);
  static const gap = 12.0;
  static const inset = 16.0;
  static const radius = 16.0;
  static const controlRadius = 14.0;
  static const controlBorder = Color(0xffae97a4);
  static const logo = 'assets/images/logo.png';
  static const icon = 'assets/images/app-icon.png';
  static const couple = 'assets/images/couple.jpg';
  static const skyline = 'assets/images/skyline.png';
  static const peach = 'assets/images/peach-background.jpg';
  static const gradient = LinearGradient(
    colors: [Color(0xffff7657), Color(0xfffa4c57)],
  );
  static const shadow = [
    BoxShadow(color: Color(0x0c32133d), blurRadius: 8, offset: Offset(0, 2)),
  ];

  static ThemeData get theme => ThemeData(
    scaffoldBackgroundColor: cream,
    colorScheme: const ColorScheme.light(
      primary: coral,
      onPrimary: plum,
      secondary: purple,
      surface: cream,
      onSurface: plum,
    ),
    textTheme: const TextTheme(
      headlineMedium: TextStyle(
        fontSize: 28,
        letterSpacing: -.7,
        height: 1.15,
        fontWeight: FontWeight.w600,
      ),
      headlineSmall: TextStyle(
        fontSize: 24,
        letterSpacing: -.45,
        height: 1.15,
        fontWeight: FontWeight.w600,
      ),
      titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
      titleMedium: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
      titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      bodySmall: TextStyle(fontSize: 12, height: 1.35, color: muted),
      bodyLarge: TextStyle(fontSize: 16, height: 1.4),
      bodyMedium: TextStyle(fontSize: 14, height: 1.4),
    ).apply(bodyColor: plum, displayColor: plum),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: actionInk,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(controlRadius),
        ),
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: plum,
        minimumSize: const Size(0, 48),
        side: const BorderSide(color: controlBorder),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(controlRadius),
        ),
      ),
    ),
    chipTheme: const ChipThemeData(
      backgroundColor: Colors.white,
      selectedColor: lavender,
      labelStyle: TextStyle(color: plum, fontWeight: FontWeight.w600),
      secondaryLabelStyle: TextStyle(color: plum),
      checkmarkColor: purple,
      side: BorderSide(color: controlBorder),
      shape: StadiumBorder(),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(foregroundColor: actionInk),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: cream,
      foregroundColor: plum,
      centerTitle: true,
      scrolledUnderElevation: 0,
      toolbarHeight: 56,
      titleTextStyle: TextStyle(
        color: plum,
        fontSize: 24,
        fontWeight: FontWeight.w600,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(controlRadius),
        borderSide: const BorderSide(color: controlBorder),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(controlRadius),
        borderSide: const BorderSide(color: actionInk),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(controlRadius),
        borderSide: const BorderSide(color: actionInk, width: 2),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(controlRadius),
        borderSide: const BorderSide(color: actionInk, width: 1.5),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(controlRadius),
        borderSide: const BorderSide(color: controlBorder),
      ),
    ),
  );
}

class BrandButton extends StatelessWidget {
  const BrandButton(
    this.label, {
    super.key,
    this.onPressed,
    this.icon,
    this.secondary = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool secondary;

  @override
  Widget build(BuildContext context) {
    final child = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: 19), const SizedBox(width: 8)],
        Flexible(child: Text(label, textAlign: TextAlign.center)),
      ],
    );
    return SizedBox(
      width: double.infinity,
      child: secondary
          ? OutlinedButton(onPressed: onPressed, child: child)
          : FilledButton(onPressed: onPressed, child: child),
    );
  }
}

class BrandCard extends StatelessWidget {
  const BrandCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(12),
  });
  final Widget child;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(Brand.radius),
      border: Border.all(color: Brand.border),
      boxShadow: Brand.shadow,
    ),
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(Brand.radius),
      child: child,
    ),
  );
}

class BrandChip extends StatelessWidget {
  const BrandChip(
    this.label, {
    super.key,
    this.icon,
    this.color = Brand.lavender,
  });
  final String label;
  final IconData? icon;
  final Color color;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(30),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: Brand.purple),
            const SizedBox(width: 4),
          ],
          Text(
            label,
            style: const TextStyle(
              color: Brand.plum,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}

class BrandAvatar extends StatelessWidget {
  const BrandAvatar(this.initials, {super.key, this.radius = 20});
  final String initials;
  final double radius;
  @override
  Widget build(BuildContext context) => CircleAvatar(
    radius: radius,
    backgroundColor: Brand.blush,
    foregroundColor: Brand.plum,
    child: Text(initials, style: const TextStyle(fontWeight: FontWeight.w600)),
  );
}

class BrandState extends StatelessWidget {
  const BrandState(
    this.title,
    this.description, {
    super.key,
    this.icon = Icons.info_outline,
    this.action,
  });
  final String title;
  final String description;
  final IconData icon;
  final Widget? action;
  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: Brand.lavender,
            child: Icon(icon, color: Brand.purple, size: 27),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 8),
          Text(description, textAlign: TextAlign.center),
          if (action != null) ...[const SizedBox(height: 20), action!],
        ],
      ),
    ),
  );
}

class BrandSkeleton extends StatelessWidget {
  const BrandSkeleton({super.key});
  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Loading',
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          for (final height in [40.0, 115.0, 80.0])
            Container(
              height: height,
              margin: const EdgeInsets.only(bottom: 12),
              decoration: BoxDecoration(
                color: Brand.blush,
                borderRadius: BorderRadius.circular(16),
              ),
            ),
        ],
      ),
    ),
  );
}
