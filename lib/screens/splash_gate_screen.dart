import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/app_startup.dart';
import '../services/storage_service.dart';
import 'home_screen.dart';
import 'login_screen.dart';

class SplashGateScreen extends StatefulWidget {
  const SplashGateScreen({
    super.key,
    this.loginBuilder,
    this.homeBuilder,
    this.minDisplayDuration = const Duration(milliseconds: 1500),
  });

  final WidgetBuilder? loginBuilder;
  final WidgetBuilder? homeBuilder;
  final Duration minDisplayDuration;

  @override
  State<SplashGateScreen> createState() => _SplashGateScreenState();
}

class _SplashGateScreenState extends State<SplashGateScreen>
    with SingleTickerProviderStateMixin {
  static const Color _bgTeal = Color(0xFF024546);
  static const Color _subtitleTeal = Color(0xFFAED7D7);
  static const Color _progressMint = Color(0xFF9EE7E5);
  static const String _appVersion = 'v1.0.0';

  late final AnimationController _textAnimController;
  late final Animation<double> _textOpacity;
  double _progress = 0.12;
  bool _hasNavigated = false;

  @override
  void initState() {
    super.initState();
    _textAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 350),
    );
    _textOpacity = CurvedAnimation(
      parent: _textAnimController,
      curve: Curves.easeOut,
    );
    _textAnimController.forward();
    _initAppAndNavigate();
  }

  @override
  void dispose() {
    _textAnimController.dispose();
    super.dispose();
  }

  Future<void> _initAppAndNavigate() async {
    final stopwatch = Stopwatch()..start();

    // Etapa 1: restaurar sesión y configuración base del servidor
    try {
      await AppStartup.sessionReady.timeout(const Duration(seconds: 4));
    } catch (_) {}
    if (!mounted) return;
    setState(() => _progress = 0.55);

    // Etapa 2: cargar tema y preferencias visuales
    try {
      await AppStartup.ready.timeout(const Duration(seconds: 4));
    } catch (_) {}
    if (!mounted) return;
    setState(() => _progress = 0.85);

    final user = StorageService.currentUser;
    String? token = StorageService.tokenSync;
    if (token == null || token.isEmpty) {
      try {
        token = await StorageService.getToken().timeout(const Duration(seconds: 3));
      } catch (_) {}
    }
    if (!mounted || _hasNavigated) return;

    // Dejar visible la animación de carga hasta completar el mínimo configurado
    final remaining = widget.minDisplayDuration - stopwatch.elapsed;
    if (remaining > const Duration(milliseconds: 280)) {
      await Future<void>.delayed(
        remaining - const Duration(milliseconds: 280),
      );
    }
    if (!mounted || _hasNavigated) return;

    setState(() => _progress = 1.0);
    await Future<void>.delayed(const Duration(milliseconds: 280));

    if (!mounted || _hasNavigated) return;
    _hasNavigated = true;

    if (user != null || (token != null && token.isNotEmpty)) {
      _navigateTo(
        widget.homeBuilder?.call(context) ?? const HomeScreen(),
      );
    } else {
      _navigateTo(
        widget.loginBuilder?.call(context) ?? const LoginScreen(),
      );
    }
  }

  void _navigateTo(Widget targetScreen) {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (context, animation, secondaryAnimation) => targetScreen,
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(opacity: animation, child: child);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: _bgTeal,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: Scaffold(
        backgroundColor: _bgTeal,
        body: RepaintBoundary(
          child: SafeArea(
            child: Stack(
              children: [
                Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 98,
                          height: 98,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.18),
                              width: 1.2,
                            ),
                          ),
                          alignment: Alignment.center,
                          child: Container(
                            width: 66,
                            height: 66,
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(20),
                            ),
                            alignment: Alignment.center,
                            child: const Icon(
                              Icons.qr_code_2_rounded,
                              size: 36,
                              color: _bgTeal,
                            ),
                          ),
                        ),
                        const SizedBox(height: 22),
                        FadeTransition(
                          opacity: _textOpacity,
                          child: const Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Control Asistencia',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 31,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.5,
                                  height: 1.15,
                                ),
                              ),
                              SizedBox(height: 8),
                              Text(
                                'Control de asistencia y eventos',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: _subtitleTeal,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w400,
                                  letterSpacing: 0.1,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: FadeTransition(
                    opacity: _textOpacity,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(22, 0, 22, 34),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: SizedBox(
                              height: 4,
                              width: double.infinity,
                              child: Stack(
                                children: [
                                  Container(
                                    color: Colors.white.withValues(alpha: 0.16),
                                  ),
                                  TweenAnimationBuilder<double>(
                                    tween: Tween<double>(
                                      begin: 0.12,
                                      end: _progress,
                                    ),
                                    duration: const Duration(milliseconds: 300),
                                    curve: Curves.easeOutCubic,
                                    builder: (context, value, _) {
                                      return FractionallySizedBox(
                                        alignment: Alignment.centerLeft,
                                        widthFactor: value.clamp(0.0, 1.0),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            color: _progressMint,
                                            borderRadius:
                                                BorderRadius.circular(99),
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          const Text(
                            'Iniciando entorno seguro...',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: _subtitleTeal,
                              fontSize: 13,
                              fontWeight: FontWeight.w400,
                            ),
                          ),
                          const SizedBox(height: 18),
                          Text(
                            _appVersion,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: _subtitleTeal.withValues(alpha: 0.85),
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 1.0,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
