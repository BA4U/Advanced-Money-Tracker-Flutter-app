import 'dart:async';
import 'package:flutter/material.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with TickerProviderStateMixin {
  late AnimationController _entranceController;
  late Animation<double> _entranceOpacity;
  late Animation<Offset> _entranceSlide;

  late AnimationController _taglineController;
  late Animation<double> _taglineFade;

  final List<String> _taglines = [
    "Track your income and expenses",
    "Achieve your savings goals",
    "Share with family members",
    "Save smarter, spend wisely",
    "Plan your financial future",
    "AI-powered insights daily",
  ];

  int _currentTagline = 0;
  Timer? _taglineTimer;

  @override
  void initState() {
    super.initState();

    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 400),
    );
    _entranceOpacity = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _entranceController, curve: Curves.easeIn),
    );
    _entranceSlide = Tween<Offset>(begin: const Offset(0, 0.02), end: Offset.zero).animate(
      CurvedAnimation(parent: _entranceController, curve: Curves.easeOutCubic),
    );
    _entranceController.forward();

    _taglineController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    );

    _taglineFade = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _taglineController, curve: Curves.easeIn),
    );

    // Start tagline cycling as soon as the entrance animation completes
    Future.delayed(const Duration(milliseconds: 500), () {
      if (mounted) _startCycling();
    });
  }

  void _startCycling() {
    _taglineController.forward();
    _taglineTimer = Timer.periodic(const Duration(milliseconds: 1000), (_) {
      _taglineController.reverse().then((_) {
        if (!mounted) return;
        setState(() => _currentTagline = (_currentTagline + 1) % _taglines.length);
        _taglineController.forward();
      });
    });
  }

  @override
  void dispose() {
    _taglineTimer?.cancel();
    _entranceController.dispose();
    _taglineController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0B0F19),
      body: Stack(
        children: [
          Center(
            child: FadeTransition(
              opacity: _entranceOpacity,
              child: SlideTransition(
                position: _entranceSlide,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Image.asset('assets/images/logo_horizontal.png', height: 48),
                    const SizedBox(height: 28),
                    const Text(
                      'Advanced Money Tracker',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w900,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 48),
                    FadeTransition(
                      opacity: _taglineFade,
                      child: Text(
                        _taglines[_currentTagline],
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white60,
                          fontSize: 16,
                          fontWeight: FontWeight.w400,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Positioned(
            bottom: 50,
            left: 0,
            right: 0,
            child: Center(
              child: Text(
                'Made by Anuj',
                style: TextStyle(
                  color: Colors.white.withOpacity(0.3),
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
