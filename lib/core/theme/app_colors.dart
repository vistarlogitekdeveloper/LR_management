import 'package:flutter/material.dart';

class AppColors {
  AppColors._();

  static const plum = Color(0xFF7A1F6E);
  static const plumDark = Color(0xFF5E1654);
  static const plumLight = Color(0xFF9C3A90);

  static const orange = Color(0xFFF5821F);
  static const amber = Color(0xFFFFB422);
  static const red = Color(0xFFE8342A);

  static const ink = Color(0xFF241726);
  static const slate = Color(0xFF5E5766);
  static const mist = Color(0xFFF7F4F9);
  static const line = Color(0x297A1F6E);

  static const white = Color(0xFFFFFFFF);
  static const ok = Color(0xFF11694A);
  static const warn = Color(0xFF8A5200);
  static const danger = Color(0xFFB3281F);

  static const inputBg = Color(0xFFFCFBFD);

  static const brandGradient = LinearGradient(
    begin: Alignment(-1, -0.2),
    end: Alignment(1, 0.2),
    stops: [0, 0.34, 0.56, 1.0],
    colors: [red, orange, amber, plumLight],
  );

  /// Filled buttons and the selected menu item, lit from the top left.
  static const plumGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [plumLight, plum, plumDark],
    stops: [0, 0.5, 1],
  );

  static const loginHeroGradient = RadialGradient(
    center: Alignment(-1, -1),
    radius: 1.4,
    colors: [plumLight, plum, plumDark],
    stops: [0, 0.4, 1],
  );
}
