import 'package:flutter/material.dart';
import '../theme/design_tokens.dart';

/// Applies the active palette's page canvas behind [child].
///
/// This used to be a fixed warm cream, i.e. a whole-screen light sheet
/// laid over dark-themed content. The file carries no raw color literal,
/// which is why a literals-only scan could never see it.
class SpiritualBackground extends StatelessWidget {
  final Widget child;
  const SpiritualBackground({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: DesignTokens.of(context).colors.background,
      child: child,
    );
  }
}
