import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../providers/organization_setup_provider.dart'
    show OrganizationRole;
import '../../providers/registration_provider.dart';
import '../../widgets/auth_widgets.dart';

/// Four-step registration shared by donors and NGOs.
///
/// Step 4 creates the account and the organisation profile together. Phone
/// verification (OTP) is intentionally skipped for now.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({
    super.key,
    required this.role,
  });

  final OrganizationRole role;

  @override
  ConsumerState<RegisterScreen> createState() =>
      _RegisterScreenState();
}

class _RegisterScreenState
    extends ConsumerState<RegisterScreen> {
  static const int _totalSteps = 4;

  static const Map<String, String> _donorTypes = {
    'SUPERMARKET': 'Supermarket',
    'RESTAURANT': 'Restaurant',
    'BAKERY': 'Bakery',
    'HOTEL': 'Hotel',
    'CATERING': 'Catering',
    'FARM': 'Farm',
    'SUPPLIER': 'Supplier / Distributor',
    'OTHER': 'Other',
  };

  final _formKey = GlobalKey<FormState>();

  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirmPassword = TextEditingController();
  final _fullName = TextEditingController();
  final _phone = TextEditingController();
  final _orgName = TextEditingController();
  final _registrationNumber = TextEditingController();
  final _mission = TextEditingController();
  final _street = TextEditingController();
  final _unit = TextEditingController();
  final _city = TextEditingController();

  int _step = 0;
  bool _submitting = false;
  bool _completed = false;
  bool _accountCreated = false;
  bool _acceptedTerms = false;
  bool _showTermsError = false;
  bool _obscurePassword = true;
  bool _obscureConfirm = true;
  bool _locating = false;

  String? _orgType;
  String _ngoRole = 'coordinator';
  String? _error;
  double? _latitude;
  double? _longitude;

  bool get _isDonor =>
      widget.role == OrganizationRole.donor;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _confirmPassword.dispose();
    _fullName.dispose();
    _phone.dispose();
    _orgName.dispose();
    _registrationNumber.dispose();
    _mission.dispose();
    _street.dispose();
    _unit.dispose();
    _city.dispose();
    super.dispose();
  }

  String get _title {
    switch (_step) {
      case 1:
        return _isDonor
            ? 'Tell us about your business'
            : 'Tell us about yourself';
      case 2:
        return _isDonor
            ? 'Where should NGOs pick up?'
            : 'Your organization';
      case 3:
        return 'Review and finish';
      default:
        return 'Create your account';
    }
  }

  String get _stepLabel {
    switch (_step) {
      case 1:
        return _isDonor
            ? 'Step 2 of 4: Business details'
            : 'Step 2 of 4: Your personal contact info';
      case 2:
        return _isDonor
            ? 'Step 3 of 4: Default pickup location'
            : 'Step 3 of 4: Verify your NGO status';
      case 3:
        return 'Step 4 of 4: Confirm your details';
      default:
        return 'Step 1 of 4: Secure your access';
    }
  }

  String get _address {
    final parts = <String>[
      if (_street.text.trim().isNotEmpty)
        _street.text.trim(),
      if (_unit.text.trim().isNotEmpty)
        _unit.text.trim(),
      if (_city.text.trim().isNotEmpty)
        _city.text.trim(),
    ];

    return parts.join(', ');
  }

  String get _firstName {
    final name = _fullName.text.trim();

    if (name.isEmpty) {
      return 'there';
    }

    return name.split(RegExp(r'\s+')).first;
  }

  void _next() {
    if (_submitting) {
      return;
    }

    if (_step == 0 && !_acceptedTerms) {
      _formKey.currentState?.validate();

      setState(() => _showTermsError = true);
      return;
    }

    if (!(_formKey.currentState?.validate() ?? false)) {
      return;
    }

    if (_step == _totalSteps - 1) {
      _submit();
      return;
    }

    setState(() {
      _step += 1;
      _showTermsError = false;
      _error = null;
    });
  }

  void _back() {
    if (_step == 0) {
      context.go('/onboarding');
      return;
    }

    setState(() {
      _step -= 1;
      _error = null;
    });
  }

  Future<void> _useCurrentLocation() async {
    if (_locating) {
      return;
    }

    setState(() => _locating = true);

    final result = await ref
        .read(locationServiceProvider)
        .getCurrentLocation();

    if (!mounted) {
      return;
    }

    if (!result.hasPosition) {
      setState(() => _locating = false);

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message)),
      );
      return;
    }

    setState(() {
      _locating = false;
      _latitude = result.latitude;
      _longitude = result.longitude;
    });
  }

  Map<String, dynamic> _profilePayload() {
    if (_isDonor) {
      return {
        'orgName': _orgName.text.trim(),
        'orgType': _orgType ?? 'OTHER',
        'address': _address,
        'contactPerson': _fullName.text.trim(),
        'phone': _phone.text.trim(),
        'latitude': _latitude,
        'longitude': _longitude,
      };
    }

    return {
      'orgName': _orgName.text.trim(),
      'registrationNumber':
          _registrationNumber.text.trim(),
      'address': _address,
      'contactPerson': _fullName.text.trim(),
      'serviceArea': _mission.text.trim(),
      'phone': _phone.text.trim(),
      'latitude': _latitude,
      'longitude': _longitude,
    };
  }

  Future<void> _submit() async {
    if (_submitting) {
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      if (!_accountCreated) {
        final registered = await ref
            .read(authProvider.notifier)
            .register(
              fullName: _fullName.text.trim(),
              email: _email.text.trim(),
              password: _password.text,
              role: _isDonor ? 'DONOR' : 'NGO',
              phone: _phone.text.trim(),
            );

        if (!registered) {
          if (!mounted) {
            return;
          }

          setState(() {
            _submitting = false;
            _error =
                ref.read(authProvider).value?.error ??
                    'The account could not be created.';
          });
          return;
        }

        _accountCreated = true;
      }

      // Keep the registration screen visible while the organisation profile
      // is saved, even though the auth state becomes authenticated.
      ref
          .read(registrationCompletedProvider.notifier)
          .markComplete();

      final profileSaved = await ref
          .read(authProvider.notifier)
          .completeOrganizationProfile(
            payload: _profilePayload(),
          );

      if (!profileSaved) {
        ref
            .read(registrationCompletedProvider.notifier)
            .reset();

        if (!mounted) {
          return;
        }

        setState(() {
          _submitting = false;
          _error = ref.read(authProvider).value?.error ??
              'Your organisation details could not be saved.';
        });
        return;
      }

      if (!mounted) {
        return;
      }

      setState(() {
        _submitting = false;
        _completed = true;
      });
    } catch (error) {
      ref.read(registrationCompletedProvider.notifier).reset();

      if (!mounted) {
        return;
      }

      setState(() {
        _submitting = false;
        _error = error.toString();
      });
    }
  }

  void _leaveRegistration(String location) {
    ref.read(registrationCompletedProvider.notifier).reset();
    context.go(location);
  }

  @override
  Widget build(BuildContext context) {
    if (_completed) {
      return PopScope(
        canPop: false,
        child: _buildSuccess(),
      );
    }

    return Scaffold(
      backgroundColor: AppColors.surface,
      appBar: AppBar(
        backgroundColor: AppColors.surface,
        leading: IconButton(
          tooltip: 'Back',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: _back,
        ),
        title: const Text(
          'Food Rescue',
          style: TextStyle(
            color: AppColors.brandGreen,
            fontWeight: FontWeight.w700,
            fontSize: 18,
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: SafeArea(
              top: false,
              child: Form(
                key: _formKey,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(
                    24,
                    8,
                    24,
                    24,
                  ),
                  child: Column(
                    crossAxisAlignment:
                        CrossAxisAlignment.stretch,
                    children: [
                      AuthStepProgress(
                        step: _step + 1,
                        totalSteps: _totalSteps,
                      ),
                      const SizedBox(height: 22),
                      Text(
                        _title,
                        style: const TextStyle(
                          fontSize: 27,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.5,
                          color: AppColors.ink,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _stepLabel,
                        style: const TextStyle(
                          fontSize: 14,
                          color: AppColors.muted,
                        ),
                      ),
                      const SizedBox(height: 24),
                      ..._buildStep(),
                    ],
                  ),
                ),
              ),
            ),
          ),
          _buildBottomBar(),
        ],
      ),
    );
  }

  List<Widget> _buildStep() {
    switch (_step) {
      case 0:
        return _buildAccountStep();
      case 1:
        return _isDonor
            ? _buildDonorBusinessStep()
            : _buildNgoProfileStep();
      case 2:
        return _isDonor
            ? _buildDonorLocationStep()
            : _buildNgoOrganisationStep();
      default:
        return _buildReviewStep();
    }
  }

  List<Widget> _buildAccountStep() {
    return [
      const AuthFieldLabel('Email Address'),
      TextFormField(
        key: const ValueKey('reg-email'),
        controller: _email,
        keyboardType: TextInputType.emailAddress,
        autofillHints: const [AutofillHints.email],
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          hintText: 'name@organization.org',
        ),
        validator: _validateEmail,
      ),
      const SizedBox(height: 18),
      const AuthFieldLabel('Password'),
      TextFormField(
        key: const ValueKey('reg-password'),
        controller: _password,
        obscureText: _obscurePassword,
        autofillHints: const [AutofillHints.newPassword],
        textInputAction: TextInputAction.next,
        decoration: InputDecoration(
          hintText: '••••••••',
          suffixIcon: IconButton(
            tooltip: _obscurePassword
                ? 'Show password'
                : 'Hide password',
            onPressed: () => setState(
              () => _obscurePassword = !_obscurePassword,
            ),
            icon: Icon(
              _obscurePassword
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
          ),
        ),
        validator: _validatePassword,
      ),
      const SizedBox(height: 6),
      const Text(
        'Must be at least 8 characters with a symbol.',
        style: TextStyle(
          fontSize: 12,
          color: AppColors.muted,
        ),
      ),
      const SizedBox(height: 18),
      const AuthFieldLabel('Confirm Password'),
      TextFormField(
        key: const ValueKey('reg-confirm'),
        controller: _confirmPassword,
        obscureText: _obscureConfirm,
        textInputAction: TextInputAction.done,
        decoration: InputDecoration(
          hintText: '••••••••',
          suffixIcon: IconButton(
            tooltip: _obscureConfirm
                ? 'Show password'
                : 'Hide password',
            onPressed: () => setState(
              () => _obscureConfirm = !_obscureConfirm,
            ),
            icon: Icon(
              _obscureConfirm
                  ? Icons.visibility_outlined
                  : Icons.visibility_off_outlined,
            ),
          ),
        ),
        validator: (value) {
          if (value == null || value.isEmpty) {
            return 'Confirm your password';
          }

          if (value != _password.text) {
            return 'Passwords do not match';
          }

          return null;
        },
      ),
      const SizedBox(height: 16),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Checkbox(
            key: const ValueKey('reg-terms'),
            value: _acceptedTerms,
            materialTapTargetSize:
                MaterialTapTargetSize.shrinkWrap,
            visualDensity: VisualDensity.compact,
            onChanged: (value) {
              setState(() {
                _acceptedTerms = value ?? false;

                if (_acceptedTerms) {
                  _showTermsError = false;
                }
              });
            },
          ),
          const SizedBox(width: 4),
          Expanded(
            child: GestureDetector(
              onTap: () {
                setState(() {
                  _acceptedTerms = !_acceptedTerms;

                  if (_acceptedTerms) {
                    _showTermsError = false;
                  }
                });
              },
              child: const Padding(
                padding: EdgeInsets.only(top: 10),
                child: Text.rich(
                  TextSpan(
                    text: 'I agree to the ',
                    children: [
                      TextSpan(
                        text: 'Terms of Service',
                        style: TextStyle(
                          color: AppColors.brandGreen,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextSpan(text: ' and '),
                      TextSpan(
                        text: 'Privacy Policy',
                        style: TextStyle(
                          color: AppColors.brandGreen,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      TextSpan(text: '.'),
                    ],
                  ),
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.45,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      if (_showTermsError && !_acceptedTerms)
        const Padding(
          padding: EdgeInsets.only(top: 4, left: 4),
          child: Text(
            'Please accept the terms to continue.',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.danger,
            ),
          ),
        ),
      const SizedBox(height: 12),
      Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text(
            'Already have an account? ',
            style: TextStyle(
              fontSize: 13.5,
              color: AppColors.muted,
            ),
          ),
          TextButton(
            onPressed: () => context.go('/login'),
            style: TextButton.styleFrom(
              padding: EdgeInsets.zero,
              minimumSize: const Size(0, 34),
              tapTargetSize:
                  MaterialTapTargetSize.shrinkWrap,
            ),
            child: const Text(
              'Log in',
              style: TextStyle(fontSize: 13.5),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _buildDonorBusinessStep() {
    return [
      const AuthFieldLabel('Business Name'),
      TextFormField(
        key: const ValueKey('reg-org-name'),
        controller: _orgName,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          hintText: 'Enter your official business name',
        ),
        validator: (value) =>
            _required(value, 'Enter your business name'),
      ),
      const SizedBox(height: 18),
      const AuthFieldLabel('Business Type'),
      DropdownButtonFormField<String>(
        key: const ValueKey('reg-org-type'),
        initialValue: _orgType,
        isExpanded: true,
        decoration: const InputDecoration(
          hintText: 'Select business type',
        ),
        items: _donorTypes.entries
            .map(
              (entry) => DropdownMenuItem<String>(
                value: entry.key,
                child: Text(entry.value),
              ),
            )
            .toList(),
        onChanged: (value) {
          setState(() => _orgType = value);
        },
        validator: (value) => value == null
            ? 'Select a business type'
            : null,
      ),
      const SizedBox(height: 18),
      const AuthFieldLabel('Contact Person'),
      TextFormField(
        key: const ValueKey('reg-full-name'),
        controller: _fullName,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.name],
        decoration: const InputDecoration(
          hintText: 'Enter your full name',
        ),
        validator: (value) =>
            _required(value, 'Enter the contact person'),
      ),
      const SizedBox(height: 18),
      const AuthFieldLabel('Phone Number'),
      TextFormField(
        key: const ValueKey('reg-phone'),
        controller: _phone,
        keyboardType: TextInputType.phone,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.telephoneNumber],
        decoration: const InputDecoration(
          hintText: '+27 82 000 0000',
        ),
        validator: _validatePhone,
      ),
      const SizedBox(height: 24),
      const AuthInfoBanner(
        tone: AuthBannerTone.green,
        icon: Icons.verified_user_outlined,
        title: 'Build Community Trust',
        message:
            'Verified donors build trust with NGOs, leading to '
            'faster pickups and more consistent logistics for '
            'food donations.',
      ),
    ];
  }

  List<Widget> _buildNgoProfileStep() {
    return [
      const AuthFieldLabel('Full Name'),
      TextFormField(
        key: const ValueKey('reg-full-name'),
        controller: _fullName,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.name],
        decoration: const InputDecoration(
          hintText: 'Enter your full name',
        ),
        validator: (value) =>
            _required(value, 'Enter your full name'),
      ),
      const SizedBox(height: 18),
      const AuthFieldLabel('Phone Number'),
      TextFormField(
        key: const ValueKey('reg-phone'),
        controller: _phone,
        keyboardType: TextInputType.phone,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.telephoneNumber],
        decoration: const InputDecoration(
          hintText: '+27 82 000 0000',
        ),
        validator: _validatePhone,
      ),
      const SizedBox(height: 22),
      const AuthFieldLabel('Your Organization Role'),
      AuthOptionCard(
        icon: Icons.groups_outlined,
        iconColor: AppColors.brandGreen,
        iconBackground: AppColors.leafSoft,
        title: 'NGO Coordinator',
        subtitle:
            'Primary point of contact for pickups and logistics.',
        selected: _ngoRole == 'coordinator',
        showChevron: false,
        onTap: () =>
            setState(() => _ngoRole = 'coordinator'),
      ),
      const SizedBox(height: 10),
      AuthOptionCard(
        icon: Icons.volunteer_activism_outlined,
        iconColor: AppColors.amber,
        iconBackground: const Color(0xFFFCEEDC),
        title: 'Field Volunteer',
        subtitle:
            'General help with food transport and sorting.',
        selected: _ngoRole == 'volunteer',
        showChevron: false,
        onTap: () =>
            setState(() => _ngoRole = 'volunteer'),
      ),
      const SizedBox(height: 24),
      const AuthInfoBanner(
        tone: AuthBannerTone.green,
        icon: Icons.verified_user_outlined,
        title: 'Verified Profile',
        message:
            'Providing a real name and phone number helps build '
            'trust with food donors in our network.',
      ),
    ];
  }

  List<Widget> _buildDonorLocationStep() {
    return [
      AuthLocationBanner(
        onUseCurrentLocation: _useCurrentLocation,
        locating: _locating,
        latitude: _latitude,
        longitude: _longitude,
      ),
      const SizedBox(height: 22),
      const AuthFieldLabel('Street Address'),
      TextFormField(
        key: const ValueKey('reg-street'),
        controller: _street,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.streetAddressLine1],
        decoration: const InputDecoration(
          hintText: 'e.g. 123 Fresh Garden Way',
        ),
        validator: (value) =>
            _required(value, 'Enter the pickup street address'),
      ),
      const SizedBox(height: 18),
      const AuthFieldLabel('Unit / Suite (Optional)'),
      TextFormField(
        key: const ValueKey('reg-unit'),
        controller: _unit,
        textCapitalization: TextCapitalization.characters,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          hintText: 'Suite 4B',
        ),
      ),
      const SizedBox(height: 18),
      const AuthFieldLabel('City'),
      TextFormField(
        key: const ValueKey('reg-city'),
        controller: _city,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.addressCity],
        decoration: const InputDecoration(
          hintText: 'City',
        ),
        validator: (value) =>
            _required(value, 'Enter the city'),
      ),
      const SizedBox(height: 22),
      const AuthInfoBanner(
        message:
            'NGOs will see this as the primary pickup point for '
            'donations.',
      ),
    ];
  }

  List<Widget> _buildNgoOrganisationStep() {
    return [
      const AuthFieldLabel('NGO Name'),
      TextFormField(
        key: const ValueKey('reg-org-name'),
        controller: _orgName,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          hintText: 'Official legal name',
        ),
        validator: (value) =>
            _required(value, 'Enter your NGO name'),
      ),
      const SizedBox(height: 18),
      const AuthFieldLabel('Registration Number (NPO/PBO)'),
      TextFormField(
        key: const ValueKey('reg-reg-number'),
        controller: _registrationNumber,
        textCapitalization: TextCapitalization.characters,
        textInputAction: TextInputAction.next,
        decoration: const InputDecoration(
          hintText: 'e.g. 123-456 NPO',
        ),
        validator: (value) => _required(
          value,
          'Enter your registration number',
        ),
      ),
      const SizedBox(height: 18),
      const AuthFieldLabel('Organization Mission'),
      TextFormField(
        key: const ValueKey('reg-mission'),
        controller: _mission,
        maxLines: 4,
        maxLength: 500,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          hintText:
              'Briefly describe your goals and impact...',
          alignLabelWithHint: true,
        ),
        validator: (value) =>
            _required(value, 'Describe your organisation mission'),
      ),
      const SizedBox(height: 8),
      AuthLocationBanner(
        onUseCurrentLocation: _useCurrentLocation,
        locating: _locating,
        latitude: _latitude,
        longitude: _longitude,
      ),
      const SizedBox(height: 22),
      const AuthFieldLabel('Street Address'),
      TextFormField(
        key: const ValueKey('reg-street'),
        controller: _street,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.next,
        autofillHints: const [AutofillHints.streetAddressLine1],
        decoration: const InputDecoration(
          hintText: 'e.g. 123 Community Road',
        ),
        validator: (value) =>
            _required(value, 'Enter the organisation address'),
      ),
      const SizedBox(height: 18),
      const AuthFieldLabel('City'),
      TextFormField(
        key: const ValueKey('reg-city'),
        controller: _city,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        autofillHints: const [AutofillHints.addressCity],
        decoration: const InputDecoration(
          hintText: 'City',
        ),
        validator: (value) =>
            _required(value, 'Enter the city'),
      ),
      const SizedBox(height: 22),
      const AuthInfoBanner(
        message:
            'Providing accurate registration details helps us '
            'prioritise your account for emergency food pickups.',
      ),
    ];
  }

  List<Widget> _buildReviewStep() {
    final orgTypeLabel = _orgType == null
        ? 'Not selected'
        : _donorTypes[_orgType] ?? _orgType!;

    return [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: AppColors.mint,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppColors.outline),
        ),
        child: Column(
          children: [
            _ReviewRow(
              icon: Icons.mail_outline_rounded,
              label: 'Account',
              value: _email.text.trim(),
            ),
            const Divider(height: 24),
            _ReviewRow(
              icon: Icons.person_outline_rounded,
              label: 'Role',
              value: _isDonor
                  ? 'Food donor'
                  : 'NGO / Food rescue partner',
            ),
            const Divider(height: 24),
            _ReviewRow(
              icon: Icons.badge_outlined,
              label: 'Contact',
              value: _fullName.text.trim(),
            ),
            const Divider(height: 24),
            _ReviewRow(
              icon: Icons.phone_outlined,
              label: 'Phone',
              value: _phone.text.trim(),
            ),
            const Divider(height: 24),
            _ReviewRow(
              icon: Icons.business_outlined,
              label: 'Organization',
              value: _orgName.text.trim(),
            ),
            const Divider(height: 24),
            _ReviewRow(
              icon: Icons.category_outlined,
              label: _isDonor
                  ? 'Business type'
                  : 'Registration number',
              value: _isDonor
                  ? orgTypeLabel
                  : _registrationNumber.text.trim(),
            ),
            const Divider(height: 24),
            _ReviewRow(
              icon: Icons.location_on_outlined,
              label: _isDonor
                  ? 'Pickup address'
                  : 'Organisation address',
              value: _address,
            ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      const AuthInfoBanner(
        icon: Icons.lock_outline_rounded,
        title: 'No phone verification needed',
        message:
            'Phone verification is turned off for now. Your email '
            'secures the account and your phone is used for '
            'pickup coordination.',
      ),
      if (_error != null) ...[
        const SizedBox(height: 16),
        _RegistrationError(message: _error!),
      ],
      const SizedBox(height: 8),
    ];
  }

  Widget _buildBottomBar() {
    final isReview = _step == _totalSteps - 1;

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
              onPressed: _submitting ? null : _back,
              icon: const Icon(
                Icons.chevron_left_rounded,
                size: 20,
              ),
              label: const Text('Back'),
            ),
            const Spacer(),
            FilledButton.icon(
              key: const ValueKey('reg-next'),
              onPressed: _submitting ? null : _next,
              style: FilledButton.styleFrom(
                minimumSize: const Size(0, 52),
                padding: const EdgeInsets.symmetric(
                  horizontal: 26,
                ),
              ),
              icon: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.2,
                        color: Colors.white,
                      ),
                    )
                  : Icon(
                      isReview
                          ? Icons.check_rounded
                          : Icons.arrow_forward_rounded,
                      size: 20,
                    ),
              label: Text(
                isReview
                    ? (_submitting
                        ? 'Creating...'
                        : 'Create account')
                    : 'Next',
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSuccess() {
    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 40, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: AppColors.brandGreen,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.brandGreen.withValues(
                          alpha: 0.25,
                        ),
                        blurRadius: 28,
                        offset: const Offset(0, 12),
                      ),
                    ],
                  ),
                  child: const Icon(
                    Icons.check_rounded,
                    color: Colors.white,
                    size: 52,
                  ),
                ),
              ),
              const SizedBox(height: 28),
              Text(
                "You're all set, $_firstName!",
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 27,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  color: AppColors.ink,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _isDonor
                    ? 'Your donor profile is ready. Start by sharing '
                        'your first surplus food.'
                    : 'Your NGO profile is ready. Start browsing '
                        'surplus food available near you.',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 14.5,
                  height: 1.5,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 28),
              AuthInfoBanner(
                tone: AuthBannerTone.amber,
                icon: Icons.lightbulb_outline_rounded,
                title: 'Did you know?',
                message: _isDonor
                    ? 'Even small donations like 2kg of bread make a '
                        'difference. Every gram counts towards fighting '
                        'food waste in your community.'
                    : 'NGOs that respond quickly to nearby claims '
                        'complete more pickups and help more families '
                        'every week.',
              ),
              const SizedBox(height: 28),
              SizedBox(
                height: 52,
                child: FilledButton.icon(
                  onPressed: () => _leaveRegistration(
                    _isDonor
                        ? '/donor/create-listing'
                        : '/ngo/discover',
                  ),
                  icon: Icon(
                    _isDonor
                        ? Icons.add_rounded
                        : Icons.explore_outlined,
                  ),
                  label: Text(
                    _isDonor
                        ? 'Create My First Listing'
                        : 'Go to Discover',
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 52,
                child: OutlinedButton.icon(
                  onPressed: () => _leaveRegistration(
                    _isDonor ? '/donor/home' : '/ngo/claims',
                  ),
                  icon: Icon(
                    _isDonor
                        ? Icons.grid_view_rounded
                        : Icons.receipt_long_outlined,
                  ),
                  label: Text(
                    _isDonor
                        ? 'Go to Dashboard'
                        : 'View my claims',
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: List.generate(4, (index) {
                      return Container(
                        width: 8,
                        height: 8,
                        margin: const EdgeInsets.only(right: 6),
                        decoration: const BoxDecoration(
                          color: AppColors.brandGreen,
                          shape: BoxShape.circle,
                        ),
                      );
                    }),
                  ),
                  TextButton(
                    onPressed: () => _leaveRegistration(
                      _isDonor ? '/donor/home' : '/ngo/discover',
                    ),
                    child: const Text('Finish'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';

    if (email.isEmpty) {
      return 'Enter your email address';
    }

    final valid = RegExp(
      r'^[^@\s]+@[^@\s]+\.[^@\s]+$',
    ).hasMatch(email);

    return valid ? null : 'Enter a valid email address';
  }

  String? _validatePassword(String? value) {
    final password = value ?? '';

    if (password.length < 8) {
      return 'Use at least 8 characters';
    }

    if (!RegExp(r'[^A-Za-z0-9\s]').hasMatch(password)) {
      return 'Include at least one symbol';
    }

    return null;
  }

  String? _validatePhone(String? value) {
    final digits =
        (value ?? '').replaceAll(RegExp(r'[^0-9]'), '');

    if (digits.length < 7) {
      return 'Enter a valid phone number';
    }

    return null;
  }

  String? _required(String? value, String message) {
    if (value == null || value.trim().isEmpty) {
      return message;
    }

    return null;
  }
}

class _ReviewRow extends StatelessWidget {
  const _ReviewRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: AppColors.brandGreen),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: AppColors.muted,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                value.isEmpty ? 'Not provided' : value,
                style: const TextStyle(
                  fontSize: 14,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                  color: AppColors.ink,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RegistrationError extends StatelessWidget {
  const _RegistrationError({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFFCEBEA),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.error_outline_rounded,
            size: 20,
            color: AppColors.danger,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                fontSize: 13,
                height: 1.4,
                color: AppColors.danger,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
