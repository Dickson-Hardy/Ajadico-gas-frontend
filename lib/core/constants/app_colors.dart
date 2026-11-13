import 'package:flutter/material.dart';

/// Ajadico Operational Color System (aligned with DIRECTION.md).
/// Deep Teal (#0F7B6C), Forest Ink (#1C302A), warm off-white surfaces, and crisp borders.
class AppColors {
  // Light mode surfaces & neutrals
  static const Color ink = Color(0xFF1C302A); // Deep Forest Ink - high contrast
  static const Color muted = Color(0xFF5A6B65); // Muted Forest Slate
  static const Color background = Color(0xFFF7F8F5); // Warm off-white canvas
  static const Color card = Color(0xFFFFFFFF); // Crisp elevated card
  static const Color line = Color(0xFFE0E5E1); // Warm forest hairline border

  // Dark mode surfaces & neutrals (Deep Forest Obsidian)
  static const Color darkBackground = Color(0xFF0A1210); // Deep Forest Obsidian
  static const Color darkCard = Color(0xFF121E1A); // Elevated forest dark card
  static const Color darkSurface = Color(0xFF121E1A);
  static const Color darkLine = Color(0xFF21342E); // Forest dark border
  static const Color darkInk = Color(0xFFF3F6F4); // Crisp warm off-white text
  static const Color darkMuted = Color(0xFF93A8A0); // Soft forest-slate
  static const Color darkInput = Color(0xFF172722); // Deep forest input field
  static const Color darkOnPrimary = Color(0xFFFFFFFF);

  // Status & semantic colors (Accessible, unambiguous)
  static const Color ok = Color(0xFF0F7B6C); // Deep Teal: verified / positive
  static const Color warn = Color(0xFFD97706); // Amber 600: pending / warning
  static const Color bad = Color(0xFFDC2626); // Red 600: discrepancy / shortage
  static const Color bank = Color(0xFF2563EB); // Blue 600: bank deposit / focus
  static const Color draft = Color(0xFF5A6B65); // Forest muted: neutral / draft

  // Brand, UI Surface & Layout Aliases
  static const Color primary = Color(0xFF0F7B6C); // Approved Deep Teal brand
  static const Color brandPrimary = Color(0xFF0F7B6C);
  static const Color border = Color(0xFFE0E5E1); // Form & card border
  static const Color cardSurface = Color(0xFFFFFFFF);
  static const Color lightBackground = Color(0xFFF7F8F5);
  static const Color slate = Color(0xFF5A6B65);
  static const Color mutedSlate = Color(0xFF8C9B95);
  static const Color amber = Color(0xFFD97706);
  static const Color emerald = Color(0xFF149684);
  static const Color lightEmerald = Color(0xFFCDEBE6);
  static const Color cherry = Color(0xFFDC2626);
  static const Color accent = Color(0xFF0284C7);
  static const Color pos = Color(0xFF6366F1); // Indigo 500
  static const Color gold = Color(0xFFF59E0B); // Amber 500

  // Soft status surfaces (light mode)
  static const Color okSurface = Color(0xFFEBF5F3); // Soft Teal 50
  static const Color warnSurface = Color(0xFFFFFBEB); // Amber 50
  static const Color badSurface = Color(0xFFFEF2F2); // Red 50
  static const Color lightCherry = Color(0xFFFEE2E2);
  static const Color warnInk = Color(0xFFB45309);
  static const Color okInk = Color(0xFF0A5C50);
  static const Color badInk = Color(0xFFB91C1C);
  static const Color bankInk = Color(0xFF1D4ED8);
  static const Color bankSurface = Color(0xFFEFF6FF); // Blue 50

  // Soft status surfaces (dark mode)
  static const Color darkOkSurface = Color(0xFF0E3831);
  static const Color darkWarnSurface = Color(0xFF78350F);
  static const Color darkBadSurface = Color(0xFF7F1D1D);

  // Semantic ink tones (dark mode)
  static const Color darkOkInk = Color(0xFF5EEAD4); // Soft Teal 300
  static const Color darkWarnInk = Color(0xFFFCD34D); // Amber 300
  static const Color darkBadInk = Color(0xFFFCA5A5); // Red 300
  static const Color darkBankInk = Color(0xFF93C5FD); // Blue 300
  static const Color darkDraftInk = Color(0xFFCBD5D1);

  // Dark mode structural surfaces
  static const Color darkPrimary = Color(0xFF149684); // Teal dark accent
  static const Color darkElevatedSurface = Color(0xFF172722);
  static const Color darkBadBorder = Color(0xFF991B1B);
  static const Color darkOutline = Color(0xFF21342E);

  // Shared surface tints
  static const Color tableHeaderSurface = Color(0xFFF7F8F5);
  static const Color okTintStrong = Color(0xFFA7DCD4);

  // Executive Duotone & Gradient Palettes
  static const LinearGradient heroGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF0F7B6C), // Approved Deep Teal
      Color(0xFF1C302A), // Deep Forest Ink
      Color(0xFF0A1210), // Forest Obsidian
    ],
  );

  static const LinearGradient executiveEmeraldGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF0F7B6C),
      Color(0xFF149684),
    ],
  );

  static const LinearGradient nightCardGradient = LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    colors: [
      Color(0xFF1A2E28),
      Color(0xFF0E1A16),
    ],
  );

  static const LinearGradient sparklineGradientPMS = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0x800F7B6C),
      Color(0x000F7B6C),
    ],
  );

  static const LinearGradient sparklineGradientAGO = LinearGradient(
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
    colors: [
      Color(0x803B82F6),
      Color(0x003B82F6),
    ],
  );
}
