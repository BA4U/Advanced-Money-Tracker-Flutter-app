import 'package:flutter/material.dart';
import '../../theme/colors.dart';

class SpotlightOverlay extends StatefulWidget {
  final GlobalKey targetKey;
  final String title;
  final String description;
  final String stepIndicator;
  final VoidCallback? onSkip;
  final double spotlightRadius;

  const SpotlightOverlay({
    super.key,
    required this.targetKey,
    required this.title,
    required this.description,
    required this.stepIndicator,
    this.onSkip,
    this.spotlightRadius = 44,
  });

  @override
  State<SpotlightOverlay> createState() => _SpotlightOverlayState();
}

class _SpotlightOverlayState extends State<SpotlightOverlay>
    with SingleTickerProviderStateMixin {
  Offset? _targetCenter;
  late AnimationController _animController;
  late Animation<double> _pulseAnim;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    )..repeat(reverse: true);
    _pulseAnim = CurvedAnimation(parent: _animController, curve: Curves.easeInOut);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateTarget());
  }

  @override
  void didUpdateWidget(SpotlightOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.targetKey != widget.targetKey) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateTarget());
    }
  }

  void _updateTarget() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final renderBox = widget.targetKey.currentContext?.findRenderObject() as RenderBox?;
      final overlayBox = context.findRenderObject() as RenderBox?;
      if (renderBox != null && renderBox.hasSize && overlayBox != null && overlayBox.hasSize) {
        final targetGlobal = renderBox.localToGlobal(Offset.zero);
        final overlayGlobal = overlayBox.localToGlobal(Offset.zero);
        setState(() {
          _targetCenter = Offset(
            targetGlobal.dx - overlayGlobal.dx + renderBox.size.width / 2,
            targetGlobal.dy - overlayGlobal.dy + renderBox.size.height / 2,
          );
        });
      } else if (mounted) {
        Future.delayed(const Duration(milliseconds: 100), _updateTarget);
      }
    });
  }

  @override
  void dispose() {
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);

        if (_targetCenter == null) {
          return Stack(
            children: [
              Positioned.fill(child: Container(color: Colors.black.withOpacity(0.55))),
              Center(child: _buildCardContent()),
            ],
          );
        }

        final center = _targetCenter!;
        final showAbove = center.dy > size.height * 0.55;

        return Stack(
          children: [
            Positioned.fill(
              child: IgnorePointer(
                child: AnimatedBuilder(
                  animation: _pulseAnim,
                  builder: (context, _) {
                    return CustomPaint(
                      painter: _SpotlightPainter(
                        barrierColor: Colors.black.withOpacity(0.55),
                        cutoutCenter: center,
                        cutoutRadius: widget.spotlightRadius,
                        glowColor: AppColors.primaryColor,
                        pulseValue: _pulseAnim.value,
                      ),
                    );
                  },
                ),
              ),
            ),
            _buildInstructionCard(showAbove, center, size),
          ],
        );
      },
    );
  }

  Widget _buildInstructionCard(
      bool showAbove, Offset targetCenter, Size screenSize) {
    const cardWidth = 320.0;
    const gap = 16.0;
    final left = (screenSize.width - cardWidth) / 2;

    double top;
    if (showAbove) {
      top = targetCenter.dy - widget.spotlightRadius - gap - 200;
    } else {
      top = targetCenter.dy + widget.spotlightRadius + gap;
    }
    top = top.clamp(24, screenSize.height - 224);

    return Positioned(
      top: top,
      left: left.clamp(12, screenSize.width - cardWidth - 12),
      width: cardWidth,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          if (!showAbove) _buildArrow(up: true),
          _buildCardContent(),
          if (showAbove) _buildArrow(up: false),
        ],
      ),
    );
  }

  Widget _buildArrow({required bool up}) {
    return CustomPaint(
      size: const Size(24, 10),
      painter: _ArrowPainter(color: AppColors.surface, up: up),
    );
  }

  Widget _buildCardContent() {
    return Material(
      color: Colors.transparent,
      child: Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [
            BoxShadow(color: Colors.black38, blurRadius: 24, offset: Offset(0, 8)),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.title,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: AppColors.textMain,
              )),
            const SizedBox(height: 12),
            Text(widget.description,
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textMuted,
                fontWeight: FontWeight.w500,
                height: 1.4,
              )),
            const SizedBox(height: 20),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(widget.stepIndicator,
                  style: TextStyle(
                    color: AppColors.textMuted.withOpacity(0.4),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  )),
                if (widget.onSkip != null)
                  GestureDetector(
                    onTap: widget.onSkip,
                    child: Text('Skip',
                      style: TextStyle(
                        color: AppColors.textMuted.withOpacity(0.6),
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                      )),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ArrowPainter extends CustomPainter {
  final Color color;
  final bool up;

  _ArrowPainter({required this.color, required this.up});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    final path = Path();
    if (up) {
      path.moveTo(0, size.height);
      path.lineTo(size.width / 2, 0);
      path.lineTo(size.width, size.height);
    } else {
      path.moveTo(0, 0);
      path.lineTo(size.width / 2, size.height);
      path.lineTo(size.width, 0);
    }
    path.close();
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_ArrowPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.up != up;
}

class _SpotlightPainter extends CustomPainter {
  final Color barrierColor;
  final Offset cutoutCenter;
  final double cutoutRadius;
  final Color glowColor;
  final double pulseValue;

  _SpotlightPainter({
    required this.barrierColor,
    required this.cutoutCenter,
    required this.cutoutRadius,
    required this.glowColor,
    required this.pulseValue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addRect(Rect.fromLTWH(0, 0, size.width, size.height))
      ..addOval(Rect.fromCircle(center: cutoutCenter, radius: cutoutRadius))
      ..fillType = PathFillType.evenOdd;

    canvas.drawPath(path, Paint()..color = barrierColor);

    final glowRadius = cutoutRadius + 8 + pulseValue * 12;
    final glowPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6)
      ..color = glowColor.withOpacity(0.6 + pulseValue * 0.4);
    canvas.drawCircle(cutoutCenter, glowRadius, glowPaint);

    final innerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3)
      ..color = glowColor.withOpacity(0.3 + pulseValue * 0.3);
    canvas.drawCircle(cutoutCenter, cutoutRadius + 4, innerPaint);
  }

  @override
  bool shouldRepaint(_SpotlightPainter oldDelegate) =>
      oldDelegate.pulseValue != pulseValue ||
      oldDelegate.cutoutCenter != cutoutCenter;
}
