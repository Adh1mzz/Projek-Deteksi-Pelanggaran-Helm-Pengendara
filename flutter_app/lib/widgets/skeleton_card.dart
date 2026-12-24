import 'package:material_ui/material_ui.dart';

/// Kartu placeholder shimmer halus murni Flutter (tanpa package tambahan).
class SkeletonCard extends StatefulWidget {
  final double height;
  final double borderRadius;

  const SkeletonCard({
    super.key,
    this.height = 76,
    this.borderRadius = 16,
  });

  @override
  State<SkeletonCard> createState() => _SkeletonCardState();
}

class _SkeletonCardState extends State<SkeletonCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final baseColor = isDark
        ? const Color(0xFF152229)
        : const Color(0xFFE7EFEC);
    final highlightColor = isDark
        ? const Color(0xFF1F3338)
        : const Color(0xFFF2F7F5);

    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final fill = Color.lerp(baseColor, highlightColor, _controller.value)!;
        return Container(
          height: widget.height,
          decoration: BoxDecoration(
            color: fill,
            borderRadius: BorderRadius.circular(widget.borderRadius),
          ),
        );
      },
    );
  }
}

class SkeletonCardList extends StatelessWidget {
  final int count;
  final double cardHeight;
  final EdgeInsetsGeometry padding;

  const SkeletonCardList({
    super.key,
    this.count = 4,
    this.cardHeight = 76,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Column(
        children: List.generate(
          count,
          (idx) => Padding(
            padding: EdgeInsets.only(bottom: idx == count - 1 ? 0 : 10),
            child: SkeletonCard(height: cardHeight),
          ),
        ),
      ),
    );
  }
}
