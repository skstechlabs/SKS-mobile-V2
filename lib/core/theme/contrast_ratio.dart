// Pure WCAG 2.x contrast-ratio calculation, shared across the UI
// Modernization & Production Readiness initiative
// (`.kiro/specs/ui-modernization-production-readiness`).
//
// Used by:
//   - Task 10.5 (Requirement 3.9): verifying the Phase 2 icon-token stub's
//     dark-mode icon colors against their background.
//   - Task 20.2 / Property 5 (Requirements 3.9, 13.3, 14.1): verifying the
//     full Design_Tokens color pairs once Phase 4 lands.
//   - Task 31.2 (Requirement 13.3): fixing contrast violations found by the
//     Accessibility_Report.
//
// Implements the WCAG 2.x relative luminance and contrast ratio formulas:
// https://www.w3.org/TR/WCAG21/#dfn-relative-luminance
// https://www.w3.org/TR/WCAG21/#dfn-contrast-ratio

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Returns the WCAG relative luminance of [color], a value in `[0, 1]`.
///
/// Each sRGB channel (`0.0`-`1.0`) is linearized per the WCAG formula before
/// being weighted and summed:
///   - `channel <= 0.03928`: `channel / 12.92`
///   - otherwise: `((channel + 0.055) / 1.055) ^ 2.4`
///
/// `L = 0.2126*R + 0.7152*G + 0.0722*B`
double relativeLuminance(Color color) {
  double linearize(double channel) {
    return channel <= 0.03928
        ? channel / 12.92
        : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  }

  final r = linearize(color.r);
  final g = linearize(color.g);
  final b = linearize(color.b);

  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

/// Returns the WCAG contrast ratio between [a] and [b], a value in
/// `[1.0, 21.0]`.
///
/// `(L1 + 0.05) / (L2 + 0.05)`, where `L1` is the lighter (higher-luminance)
/// color and `L2` the darker one, so the result is always `>= 1.0`
/// regardless of argument order.
double contrastRatio(Color a, Color b) {
  final luminanceA = relativeLuminance(a);
  final luminanceB = relativeLuminance(b);

  final lighter = luminanceA > luminanceB ? luminanceA : luminanceB;
  final darker = luminanceA > luminanceB ? luminanceB : luminanceA;

  return (lighter + 0.05) / (darker + 0.05);
}
