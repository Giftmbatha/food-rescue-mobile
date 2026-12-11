import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../providers/organization_setup_provider.dart'
    show OrganizationRole;
import '../../widgets/auth_widgets.dart';
import '../../widgets/brand_logo.dart';

/// Welcome screen where the user picks whether they donate or rescue food.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() =>
      _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  OrganizationRole? _role;

  void _continue() {
    final role = _role;

    if (role == null) {
      return;
    }

    context.go(
      '/register?role=${role == OrganizationRole.donor ? 'DONOR' : 'NGO'}',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  24,
                  16,
                  24,
                  24,
                ),
                child: Column(
                  children: [
                    const Center(child: BrandLogo(size: 96)),
                    const SizedBox(height: 24),
                    const Text(
                      'Welcome to Rescue',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.4,
                        color: AppColors.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Join our mission to reduce food waste '
                      'and feed our community.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 14.5,
                        height: 1.5,
                        color: AppColors.muted,
                      ),
                    ),
                    const SizedBox(height: 28),
                    AuthOptionCard(
                      icon: Icons.storefront_outlined,
                      iconColor: AppColors.brandGreen,
                      iconBackground: AppColors.leafSoft,
                      title: 'I am a Donor',
                      subtitle: 'Donate surplus food',
                      selected:
                          _role == OrganizationRole.donor,
                      onTap: () => setState(
                        () => _role = OrganizationRole.donor,
                      ),
                    ),
                    const SizedBox(height: 12),
                    AuthOptionCard(
                      icon: Icons.volunteer_activism_outlined,
                      iconColor: AppColors.amber,
                      iconBackground: const Color(0xFFFCEEDC),
                      title: 'I am an NGO',
                      subtitle: 'Claim food for those in need',
                      selected:
                          _role == OrganizationRole.ngo,
                      onTap: () => setState(
                        () => _role = OrganizationRole.ngo,
                      ),
                    ),
                    const SizedBox(height: 24),
                    const AuthInfoBanner(
                      message:
                          "By choosing a role, we'll tailor your "
                          'experience for the quickest rescue operations.',
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
            _buildBottomBar(context),
          ],
        ),
      ),
    );
  }

  Widget _buildBottomBar(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(
          top: BorderSide(color: AppColors.outline),
        ),
      ),
      padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            TextButton.icon(
              onPressed: () => context.go('/login'),
              icon: const Icon(
                Icons.chevron_left_rounded,
                size: 20,
              ),
              label: const Text('Back'),
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed:
                  _role == null ? null : _continue,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 52),
                padding: const EdgeInsets.symmetric(
                  horizontal: 26,
                ),
              ),
              icon: const Icon(
                Icons.arrow_forward_rounded,
                size: 20,
              ),
              label: const Text('Next'),
            ),
          ],
        ),
      ),
    );
  }
}
