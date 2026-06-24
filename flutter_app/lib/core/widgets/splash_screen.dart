import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import '../theme/colors.dart';
import '../services/auth_service.dart';

class SplashScreen extends ConsumerStatefulWidget {
  final bool isReady;
  final VoidCallback onFinish;
  const SplashScreen({super.key, required this.isReady, required this.onFinish});

  @override
  ConsumerState<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen> with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _opacityAnimation;
  bool _minTimeReached = false;
  bool _dataSynced = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );

    _opacityAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeIn),
    );

    _controller.forward();

    // Minimum display time for the logo
    Future.delayed(const Duration(milliseconds: 1500), () {
      if (mounted) {
        setState(() => _minTimeReached = true);
        _checkProgress();
      }
    });
  }

  void _checkProgress() {
    if (_minTimeReached && _dataSynced && widget.isReady) {
      widget.onFinish();
    }
  }

  @override
  void didUpdateWidget(SplashScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isReady != oldWidget.isReady) {
      _checkProgress();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // If the core engine isn't ready, we show a blank screen to match native splash
    // but without the "wait" time of main().
    if (!widget.isReady) {
      return const Scaffold(backgroundColor: AppColors.bgDeep);
    }

    // Watch the sync status during the splash screen
    final syncStatus = ref.watch(userSyncProvider);
    final user = ref.watch(currentUserProvider);

    // If no user is logged in, we don't need to wait for sync
    if (user == null || syncStatus.hasValue) {
       if (!_dataSynced) {
         _dataSynced = true;
         WidgetsBinding.instance.addPostFrameCallback((_) => _checkProgress());
       }
    }

    return Scaffold(
      backgroundColor: AppColors.bgDeep,
      body: Stack(
        children: [
          Center(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, child) {
                return Opacity(
                  opacity: _opacityAnimation.value,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 220,
                        height: 220,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(32),
                        ),
                        child: Image.asset(
                          'assets/images/logo_horizontal.png',
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) => Container(
                            padding: const EdgeInsets.all(25),
                            decoration: BoxDecoration(
                              color: AppColors.primaryColor,
                              borderRadius: BorderRadius.circular(32),
                            ),
                            child: Icon(
                              PhosphorIcons.coin(PhosphorIconsStyle.fill),
                              color: Colors.white,
                              size: 60,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                    ],
                  ),
                );
              },
            ),
          ),
          Positioned(
            bottom: 50,
            left: 0,
            right: 0,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!_dataSynced) ...[
                     const SizedBox(
                       width: 20,
                       height: 20,
                       child: CircularProgressIndicator(
                         strokeWidth: 2,
                         valueColor: AlwaysStoppedAnimation<Color>(AppColors.primaryColor),
                       ),
                     ),
                     const SizedBox(height: 16),
                  ],
                  Text(
                    'Made by Anuj',
                    style: TextStyle(
                      color: AppColors.textMuted.withOpacity(0.5),
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.2,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
