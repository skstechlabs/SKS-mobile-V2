import 'package:flutter/material.dart';
import 'package:shimmer/shimmer.dart';

import '../theme/design_tokens.dart';

class ShimmerLoading extends StatelessWidget {
  final double width;
  final double height;
  final BorderRadius? borderRadius;

  const ShimmerLoading({
    Key? key,
    required this.width,
    required this.height,
    this.borderRadius,
  }) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final AppColorTokens colors = DesignTokens.of(context).colors;
    // `surfaceElevated` -> `parchment` is the one step of the surface ladder
    // that goes LIGHTER in both palettes (#F7F1E8 -> #FFF3E8 in light,
    // #262120 -> #2A2521 in dark), so the sweep reads as a highlight rather
    // than inverting into a dark pulse on the dark canvas.
    return Shimmer.fromColors(
      baseColor: colors.surfaceElevated,
      highlightColor: colors.parchment,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: colors.surfaceElevated,
          borderRadius: borderRadius ?? BorderRadius.circular(8),
        ),
      ),
    );
  }
}
