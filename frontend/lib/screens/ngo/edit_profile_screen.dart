import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_colors.dart';
import '../../models/ngo_model.dart';
import '../../providers/location_provider.dart';
import '../../providers/ngo_provider.dart';
import '../../widgets/ngo_ui.dart';

/// Lets an NGO keep its organisation, contact and service-area details current.
class NgoEditProfileScreen extends ConsumerStatefulWidget {
  const NgoEditProfileScreen({super.key});

  @override
  ConsumerState<NgoEditProfileScreen> createState() =>
      _NgoEditProfileScreenState();
}

class _NgoEditProfileScreenState extends ConsumerState<NgoEditProfileScreen> {
  final _formKey = GlobalKey<FormState>();

  final _orgNameController = TextEditingController();
  final _regNumberController = TextEditingController();
  final _contactController = TextEditingController();
  final _phoneController = TextEditingController();
  final _addressController = TextEditingController();
  final _serviceAreaController = TextEditingController();

  NgoModel? _profile;

  double? _latitude;
  double? _longitude;

  bool _loading = true;
  bool _saving = false;
  bool _locating = false;
  String? _loadError;

  @override
  void initState() {
    super.initState();

    final profile = ref.read(ngoProvider).profile;

    if (profile == null) {
      Future.microtask(_loadProfile);
    } else {
      _applyProfile(profile, notify: false);
    }
  }

  Future<void> _loadProfile() async {
    try {
      await ref.read(ngoProvider.notifier).loadProfile();
    } catch (_) {
      // The notifier stores the message in its state.
    }

    if (!mounted) {
      return;
    }

    final profile = ref.read(ngoProvider).profile;

    if (profile == null) {
      setState(() {
        _loading = false;
        _loadError = ref.read(ngoProvider).error ??
            'We could not load your organisation profile.';
      });

      return;
    }

    _applyProfile(profile);
  }

  void _applyProfile(NgoModel profile, {bool notify = true}) {
    void apply() {
      _profile = profile;
      _orgNameController.text = profile.orgName;
      _regNumberController.text = profile.regNumber;
      _contactController.text = profile.contactPerson ?? '';
      _phoneController.text = profile.phone ?? '';
      _addressController.text = profile.address;
      _serviceAreaController.text = profile.serviceArea ?? '';
      _latitude = profile.latitude;
      _longitude = profile.longitude;
      _loading = false;
    }

    if (notify) {
      setState(apply);
    } else {
      apply();
    }
  }

  @override
  void dispose() {
    _orgNameController.dispose();
    _regNumberController.dispose();
    _contactController.dispose();
    _phoneController.dispose();
    _addressController.dispose();
    _serviceAreaController.dispose();

    super.dispose();
  }

  Future<void> _pinLocation() async {
    setState(() {
      _locating = true;
    });

    final result = await ref
        .read(locationServiceProvider)
        .getCurrentLocation();

    if (!mounted) {
      return;
    }

    setState(() {
      _locating = false;
    });

    if (!result.hasPosition) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(result.message)),
      );

      return;
    }

    setState(() {
      _latitude = result.latitude;
      _longitude = result.longitude;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Organisation location updated.'),
      ),
    );
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final profile = _profile;

    if (profile?.id == null) {
      return;
    }

    setState(() {
      _saving = true;
    });

    try {
      await ref.read(ngoProvider.notifier).updateProfile(
            id: profile!.id!,
            orgName: _orgNameController.text.trim(),
            regNumber: _regNumberController.text.trim(),
            address: _addressController.text.trim(),
            phone: _optional(_phoneController.text),
            contactPerson: _optional(_contactController.text),
            serviceArea: _optional(_serviceAreaController.text),
            latitude: _latitude,
            longitude: _longitude,
          );

      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Organisation profile updated.'),
        ),
      );

      context.pop(true);
    } catch (error) {
      if (!mounted) {
        return;
      }

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            error
                .toString()
                .replaceFirst('Exception: ', '')
                .replaceFirst('ApiException: ', ''),
          ),
        ),
      );
    } finally {
      if (mounted) {
        setState(() {
          _saving = false;
        });
      }
    }
  }

  String? _optional(String value) {
    final trimmed = value.trim();

    return trimmed.isEmpty ? null : trimmed;
  }

  InputDecoration _decoration(
    String label, {
    String? hint,
    IconData? icon,
    bool alignLabelWithHint = false,
  }) {
    return InputDecoration(
      labelText: label,
      hintText: hint,
      prefixIcon: icon == null ? null : Icon(icon),
      alignLabelWithHint: alignLabelWithHint,
      filled: true,
      fillColor: AppColors.mint,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.outline),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: AppColors.brandGreen,
          width: 1.6,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.mint,
      appBar: AppBar(
        backgroundColor: AppColors.mint,
        surfaceTintColor: Colors.transparent,
        title: const Text('Edit profile'),
      ),
      body: SafeArea(
        top: false,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _loadError != null
                ? ListView(
                    padding: const EdgeInsets.fromLTRB(20, 24, 20, 24),
                    children: [
                      NgoEmptyState(
                        icon: Icons.cloud_off_outlined,
                        title: 'Unable to load profile',
                        message: _loadError!,
                        iconColor: AppColors.danger,
                        iconBackground: AppColors.dangerSoft,
                        action: FilledButton.icon(
                          onPressed: () {
                            setState(() {
                              _loading = true;
                              _loadError = null;
                            });

                            _loadProfile();
                          },
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Try again'),
                        ),
                      ),
                    ],
                  )
                : Form(
                    key: _formKey,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
                      children: [
                        const Text(
                          'Keep these details current so donors and partners '
                          'can reach the right person at your organisation.',
                          style: TextStyle(
                            fontSize: 13.5,
                            height: 1.5,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 18),
                        NgoSectionCard(
                          title: 'Organisation',
                          children: [
                            TextFormField(
                              controller: _orgNameController,
                              textInputAction: TextInputAction.next,
                              maxLength: 100,
                              decoration: _decoration(
                                'Organisation name',
                                icon: Icons.business_outlined,
                              ),
                              validator: (value) {
                                if (value == null ||
                                    value.trim().length < 2) {
                                  return 'Enter the organisation name.';
                                }

                                return null;
                              },
                            ),
                            const SizedBox(height: 6),
                            TextFormField(
                              controller: _regNumberController,
                              textInputAction: TextInputAction.next,
                              maxLength: 50,
                              decoration: _decoration(
                                'Registration number',
                                icon: Icons.badge_outlined,
                              ),
                              validator: (value) {
                                if (value == null ||
                                    value.trim().isEmpty) {
                                  return 'Enter the registration number.';
                                }

                                return null;
                              },
                            ),
                            const SizedBox(height: 6),
                            TextFormField(
                              controller: _addressController,
                              maxLines: 3,
                              maxLength: 200,
                              decoration: _decoration(
                                'Address',
                                icon: Icons.location_on_outlined,
                                alignLabelWithHint: true,
                              ),
                              validator: (value) {
                                if (value == null ||
                                    value.trim().length < 5) {
                                  return 'Enter a valid address.';
                                }

                                return null;
                              },
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        NgoSectionCard(
                          title: 'Contact',
                          children: [
                            TextFormField(
                              controller: _contactController,
                              textInputAction: TextInputAction.next,
                              maxLength: 100,
                              decoration: _decoration(
                                'Contact person',
                                icon: Icons.person_outline_rounded,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextFormField(
                              controller: _phoneController,
                              keyboardType: TextInputType.phone,
                              textInputAction: TextInputAction.next,
                              maxLength: 20,
                              decoration: _decoration(
                                'Phone',
                                hint: 'e.g. +27 11 555 0199',
                                icon: Icons.phone_outlined,
                              ),
                            ),
                            const SizedBox(height: 6),
                            TextFormField(
                              controller: _serviceAreaController,
                              maxLines: 3,
                              maxLength: 500,
                              decoration: _decoration(
                                'Service area',
                                hint: 'Suburbs or regions you collect from',
                                icon: Icons.map_outlined,
                                alignLabelWithHint: true,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        NgoSectionCard(
                          title: 'Location',
                          children: [
                            Text(
                              _latitude != null && _longitude != null
                                  ? 'Pinned at '
                                      '${_latitude!.toStringAsFixed(5)}, '
                                      '${_longitude!.toStringAsFixed(5)}'
                                  : 'Pin your organisation so nearby donors '
                                      'can find you on the map.',
                              style: const TextStyle(
                                fontSize: 12.5,
                                height: 1.45,
                                color: AppColors.muted,
                              ),
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 48,
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed:
                                    _locating ? null : _pinLocation,
                                icon: _locating
                                    ? const SizedBox(
                                        width: 16,
                                        height: 16,
                                        child:
                                            CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.my_location_rounded,
                                        size: 18,
                                      ),
                                label: Text(
                                  _latitude == null
                                      ? 'Pin current location'
                                      : 'Update pinned location',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),
                        SizedBox(
                          height: 52,
                          child: FilledButton.icon(
                            onPressed: _saving ? null : _save,
                            icon: _saving
                                ? const SizedBox(
                                    width: 20,
                                    height: 20,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : const Icon(
                                    Icons.check_rounded,
                                    size: 19,
                                  ),
                            label: Text(
                              _saving ? 'Saving...' : 'Save changes',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }
}
