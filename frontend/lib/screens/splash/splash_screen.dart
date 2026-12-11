import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_colors.dart';
import '../../providers/auth_provider.dart';

/// Animated launch screen shown above the router until the entrance
/// animation finishes and the saved session has been restored.
///
/// Keeping it above the navigator (instead of using a route) means the
/// router can restore the session underneath without the user ever seeing
/// the login screen flash first.
class SplashScreen extends ConsumerStatefulWidget {
  const SplashScreen({super.key});

  @override
  ConsumerState<SplashScreen> createState() =>
      _SplashScreenState();
}

class _SplashScreenState extends ConsumerState<SplashScreen>
    with TickerProviderStateMixin {
  static const Duration _entranceDuration =
      Duration(milliseconds: 2200);

  late final AnimationController _entrance;
  late final AnimationController _glow;

  late final Animation<double> _logoFade;
  late final Animation<double> _logoScale;
  late final Animation<double> _wordmarkFade;
  late final Animation<Offset> _wordmarkSlide;
  late final Animation<double> _headlineFade;
  late final Animation<Offset> _headlineSlide;
  late final Animation<double> _bodyFade;
  late final Animation<double> _footerFade;

  bool _entranceDone = false;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();

    _entrance = AnimationController(
      vsync: this,
      duration: _entranceDuration,
    );

    _glow = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1600),
    )..repeat(reverse: true);

    _logoFade = CurvedAnimation(
      parent: _entrance,
      curve: const Interval(0, 0.24, curve: Curves.easeOut),
    );

    _logoScale = Tween<double>(begin: 0.72, end: 1).animate(
      CurvedAnimation(
        parent: _entrance,
        curve: const Interval(
          0,
          0.42,
          curve: Curves.easeOutBack,
        ),
      ),
    );

    _wordmarkFade = CurvedAnimation(
      parent: _entrance,
      curve: const Interval(
        0.16,
        0.46,
        curve: Curves.easeOut,
      ),
    );

    _wordmarkSlide = Tween<Offset>(
      begin: const Offset(0, 0.35),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _entrance,
        curve: const Interval(
          0.16,
          0.5,
          curve: Curves.easeOutCubic,
        ),
      ),
    );

    _headlineFade = CurvedAnimation(
      parent: _entrance,
      curve: const Interval(
        0.3,
        0.62,
        curve: Curves.easeOut,
      ),
    );

    _headlineSlide = Tween<Offset>(
      begin: const Offset(0, 0.16),
      end: Offset.zero,
    ).animate(
      CurvedAnimation(
        parent: _entrance,
        curve: const Interval(
          0.3,
          0.66,
          curve: Curves.easeOutCubic,
        ),
      ),
    );

    _bodyFade = CurvedAnimation(
      parent: _entrance,
      curve: const Interval(
        0.46,
        0.76,
        curve: Curves.easeOut,
      ),
    );

    _footerFade = CurvedAnimation(
      parent: _entrance,
      curve: const Interval(
        0.64,
        0.94,
        curve: Curves.easeOut,
      ),
    );

    _entrance.addStatusListener(_handleEntranceStatus);
    _entrance.forward();
  }

  @override
  void dispose() {
    _entrance
      ..removeStatusListener(_handleEntranceStatus)
      ..dispose();
    _glow.dispose();
    super.dispose();
  }

  void _handleEntranceStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed ||
        _entranceDone ||
        !mounted) {
      return;
    }

    setState(() => _entranceDone = true);
  }

  /// Tap anywhere (or the arrow) to skip the entrance animation.
  void _skipEntrance() {
    if (_entrance.isCompleted) {
      return;
    }

    _entrance.animateTo(
      1,
      duration: const Duration(milliseconds: 400),
      curve: Curves.easeOutCubic,
    );
  }

  void _handleFadeEnd() {
    if (!mounted || _hidden || !_entranceDone) {
      return;
    }

    _glow.stop();
    setState(() => _hidden = true);
  }

  @override
  Widget build(BuildContext context) {
    final auth = ref.watch(authProvider);

    // Hold the splash while the saved session is being checked so the user
    // never sees the login screen flash before being redirected.
    final reveal = _entranceDone && !auth.isLoading;

    return IgnorePointer(
      ignoring: reveal,
      child: ExcludeSemantics(
        excluding: reveal,
        child: AnimatedOpacity(
          opacity: reveal ? 0 : 1,
          duration: const Duration(milliseconds: 420),
          curve: Curves.easeOutCubic,
          onEnd: _handleFadeEnd,
          child: _hidden
              ? const SizedBox.shrink()
              : _buildSplash(context),
        ),
      ),
    );
  }

  Widget _buildSplash(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: AppColors.brandGreen,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _skipEntrance,
        child: Scaffold(
          backgroundColor: AppColors.brandGreen,
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final short = constraints.maxHeight < 680;
                final headlineSize =
                    constraints.maxWidth < 360 ? 27.0 : 31.0;

                return Padding(
                  padding: EdgeInsets.fromLTRB(
                    32,
                    short ? 16 : 28,
                    32,
                    short ? 16 : 24,
                  ),
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.start,
                    children: [
                      const Spacer(flex: 4),
                      Center(child: _buildLogo()),
                      const SizedBox(height: 22),
                      Center(
                        child: FadeTransition(
                          opacity: _wordmarkFade,
                          child: SlideTransition(
                            position: _wordmarkSlide,
                            child: const Text(
                              'Food Rescue',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 28,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.4,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const Spacer(flex: 4),
                      FadeTransition(
                        opacity: _headlineFade,
                        child: SlideTransition(
                          position: _headlineSlide,
                          child: _buildHeadline(headlineSize),
                        ),
                      ),
                      const SizedBox(height: 18),
                      FadeTransition(
                        opacity: _bodyFade,
                        child: const Text(
                          'Join our mission to reduce food waste '
                          'and feed our community.',
                          style: TextStyle(
                            color: Color(0xFFD6E6DA),
                            fontSize: 14.5,
                            height: 1.55,
                          ),
                        ),
                      ),
                      const Spacer(flex: 2),
                      FadeTransition(
                        opacity: _footerFade,
                        child: _buildFooter(),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLogo() {
    return Semantics(
      image: true,
      label: 'Food Rescue logo',
      child: FadeTransition(
        opacity: _logoFade,
        child: ScaleTransition(
          scale: _logoScale,
          child: AnimatedBuilder(
            animation: _glow,
            builder: (context, child) {
              final pulse = _glow.value;

              return Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(34),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.leaf.withValues(
                        alpha: 0.16 + 0.14 * pulse,
                      ),
                      blurRadius: 46 + 22 * pulse,
                      spreadRadius: 4,
                    ),
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.22),
                      blurRadius: 24,
                      offset: const Offset(0, 14),
                    ),
                  ],
                ),
                child: child,
              );
            },
            child: ClipRRect(
              borderRadius: BorderRadius.circular(30),
              child: Image.asset(
                'assets/images/food-rescue-logo.PNG',
                width: 128,
                height: 128,
                fit: BoxFit.cover,
                filterQuality: FilterQuality.high,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeadline(double fontSize) {
    final base = TextStyle(
      fontSize: fontSize,
      height: 1.22,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.6,
      color: Colors.white,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Rescue food,', style: base),
        Text('feed communities,', style: base),
        Text(
          'reduce waste.',
          style: base.copyWith(color: AppColors.leafAccent),
        ),
      ],
    );
  }

  Widget _buildFooter() {
    return Row(
      children: [
        const _Dot(active: true),
        const SizedBox(width: 8),
        const _Dot(),
        const SizedBox(width: 8),
        const _Dot(),
        const Spacer(),
        Semantics(
          button: true,
          label: 'Continue',
          child: AnimatedBuilder(
            animation: _glow,
            builder: (context, child) {
              return Transform.scale(
                scale: 1 + 0.03 * _glow.value,
                child: child,
              );
            },
            child: Material(
              color: AppColors.leaf,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: _skipEntrance,
                child: const SizedBox(
                  width: 56,
                  height: 56,
                  child: Icon(
                    Icons.arrow_forward_rounded,
                    color: AppColors.brandGreen,
                    size: 26,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Dot extends StatelessWidget {
  const _Dot({this.active = false});

  final bool active;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      width: active ? 9 : 6,
      height: active ? 9 : 6,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: active
            ? Colors.white
            : Colors.white.withValues(alpha: 0.42),
      ),
    );
  }
}
