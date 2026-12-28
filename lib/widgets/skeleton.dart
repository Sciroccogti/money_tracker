/*
 * @file skeleton.dart
 * @brief 加载骨架屏的基础占位块（静态，不引入闪烁动画依赖）。
 * @date 2026-12-26
 */

import 'package:flutter/material.dart';

class SkeletonBox extends StatelessWidget {
  const SkeletonBox({
    Key? key,
    this.width,
    required this.height,
    this.radius = 6,
  }) : super(key: key);

  final double? width;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: scheme.onSurface.withOpacity(0.08),
        borderRadius: BorderRadius.circular(radius),
      ),
    );
  }
}
