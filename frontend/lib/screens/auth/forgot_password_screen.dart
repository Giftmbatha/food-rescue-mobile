import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../core/errors/app_exception.dart';
import '../../core/theme/app_colors.dart';
import '../../repositories/auth_repository.dart';
import '../../services/api_service.dart';
import '../../widgets/auth_widgets.dart';
import '../../widgets/brand_logo.dart';

/// Two-step password reset: request a 6-digit code by email, then exchange it
/// for a new password.
///
/// Pops with the account email on success so the login screen can prefill it.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({
    super.key,
    this.initialEmail,
    this.repository,
  });

  final String? initialEmail;

  /// Injected by tests; production uses the default API-backed repository.
  final AuthRepository? repository;

  @override
  State<ForgotPasswordScreen> createState() =>
      _ForgotPasswordScreenState();
}

enum _ResetStep { email, code }

class _ForgotPasswordScreenState
    extends State<ForgotPasswordScreen> {
  static const String _networkMessage =
      'Could not reach the server. Check your connection and try again.';

  final _emailFormKey = GlobalKey<FormState>();
  final _codeFormKey = GlobalKey<FormState>();

  late final TextEditingController _email;
  final _code = TextEditingController();
  final _newPassword = TextEditingController();
  final _confirmPassword = TextEditingController();

  late final AuthRepository _repository;

  _ResetStep _step = _ResetStep.email;
  bool _submitting = false;
  bool _obscureNew = true;
  bool _obscureConfirm = true;
  String? _error;
  String? _codeError;

  @override
  void initState() {
    super.initState();
    _email = TextEditingController(
      text: widget.initialEmail?.trim() ?? '',
    );
    _repository = widget.repository ?? AuthRepository(ApiService());
  }

  @override
  void dispose() {
    _email.dispose();
    _code.dispose();
    _newPassword.dispose();
    _confirmPassword.dispose();
    super.dispose();
  }

  void _handleBack() {
    if (_step == _ResetStep.code) {
      setState(() {
        _step = _ResetStep.email;
        _error = null;
        _codeError = null;
      });
      return;
    }

    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/login');
    }
  }

  Future<void> _requestCode() async {
    FocusScope.of(context).unfocus();

    if (_submitting ||
        !(_emailFormKey.currentState?.validate() ?? false)) {
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await _repository.requestPasswordReset(_email.text);

      if (!mounted) {
        return;
      }

      setState(() {
        _submitting = false;
        _step = _ResetStep.code;
        _code.clear();
        _newPassword.clear();
        _confirmPassword.clear();
        _codeError = null;
      });
    } on ApiException catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _submitting = false;
        _error = _messageFor(e);
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _submitting = false;
        _error = _networkMessage;
      });
    }
  }

  Future<void> _resendCode() async {
    if (_submitting) {
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await _repository.requestPasswordReset(_email.text);

      if (!mounted) {
        return;
      }

      setState(() => _submitting = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'If that email is registered, a new code is on its way.',
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _submitting = false;
        _error = _messageFor(e);
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _submitting = false;
        _error = _networkMessage;
      });
    }
  }

  Future<void> _confirmReset() async {
    FocusScope.of(context).unfocus();

    if (_submitting) {
      return;
    }

    final passwordFormValid =
        _codeFormKey.currentState?.validate() ?? false;
    final code = _code.text.trim();
    final codeValid = code.length == 6;

    setState(() {
      _codeError =
          codeValid ? null : 'Enter the 6-digit code from your email';
    });

    if (!passwordFormValid || !codeValid) {
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });

    try {
      await _repository.confirmPasswordReset(
        email: _email.text,
        code: code,
        newPassword: _newPassword.text,
      );

      if (!mounted) {
        return;
      }

      final email = _email.text.trim();
      if (context.canPop()) {
        context.pop(email);
      } else {
        context.go('/login');
      }
    } on ApiException catch (e) {
      if (!mounted) {
        return;
      }
      setState(() {
        _submitting = false;
        _error = _messageFor(e);
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() {
        _submitting = false;
        _error = _networkMessage;
      });
    }
  }

  String _messageFor(ApiException e) {
    if (e.statusCode == 429) {
      return 'Too many attempts. Please wait a few minutes and try again.';
    }

    if (e.statusCode == null) {
      return _networkMessage;
    }

    final message = e.message.trim();
    if (message.isNotEmpty && message != 'Request failed.') {
      return message;
    }

    return e.statusCode == 400
        ? 'That code is invalid or has expired.'
        : 'Something went wrong. Please try again.';
  }

  @override
  Widget build(BuildContext context) {
    final isEmailStep = _step == _ResetStep.email;

    return Scaffold(
      backgroundColor: AppColors.surface,
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                child: IconButton(
                  key: const ValueKey('reset-back'),
                  tooltip: 'Back',
                  icon: const Icon(Icons.arrow_back_rounded),
                  onPressed: _submitting ? null : _handleBack,
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 420),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Center(child: BrandLogo(size: 72)),
                        const SizedBox(height: 20),
                        Text(
                          isEmailStep
                              ? 'Forgot password?'
                              : 'Check your email',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.4,
                            color: AppColors.ink,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Text(
                          isEmailStep
                              ? 'Enter the email on your account and we will '
                                  'send you a 6-digit reset code.'
                              : 'Enter the 6-digit code sent to '
                                  '${_email.text.trim()} and choose a new '
                                  'password.',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 14.5,
                            height: 1.4,
                            color: AppColors.muted,
                          ),
                        ),
                        const SizedBox(height: 24),
                        if (isEmailStep)
                          _buildEmailStep()
                        else
                          _buildCodeStep(),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmailStep() {
    return Form(
      key: _emailFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AuthFieldLabel('Email'),
          TextFormField(
            key: const ValueKey('reset-email'),
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _requestCode(),
            decoration: const InputDecoration(
              hintText: 'name@example.com',
            ),
            validator: _validateEmail,
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            _ErrorBanner(message: _error!),
          ],
          const SizedBox(height: 22),
          SizedBox(
            height: 52,
            child: FilledButton(
              key: const ValueKey('reset-send-code'),
              onPressed: _submitting ? null : _requestCode,
              child: _submitting
                  ? const _ButtonProgress()
                  : const Text('Send code'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCodeStep() {
    return Form(
      key: _codeFormKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AuthInfoBanner(
            title: 'Code sent',
            message:
                'If that email is registered, a reset code is on its way. '
                'It expires in 15 minutes.',
            icon: Icons.mark_email_read_outlined,
            tone: AuthBannerTone.neutral,
          ),
          const SizedBox(height: 22),
          const AuthFieldLabel('6-digit code'),
          _CodeInputField(
            key: const ValueKey('reset-code'),
            controller: _code,
            enabled: !_submitting,
            hasError: _codeError != null,
            onChanged: (_) {
              if (_codeError != null) {
                setState(() => _codeError = null);
              } else {
                setState(() {});
              }
            },
          ),
          if (_codeError != null) ...[
            const SizedBox(height: 8),
            Text(
              _codeError!,
              style: const TextStyle(
                fontSize: 12,
                color: AppColors.danger,
              ),
            ),
          ],
          const SizedBox(height: 20),
          const AuthFieldLabel('New password'),
          TextFormField(
            key: const ValueKey('reset-password'),
            controller: _newPassword,
            obscureText: _obscureNew,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              hintText: 'At least 8 characters',
              suffixIcon: IconButton(
                tooltip: _obscureNew ? 'Show password' : 'Hide password',
                onPressed: () => setState(
                  () => _obscureNew = !_obscureNew,
                ),
                icon: Icon(
                  _obscureNew
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
            ),
            validator: (value) {
              final password = value ?? '';
              if (password.isEmpty) {
                return 'Enter a new password';
              }
              if (password.length < 8) {
                return 'Use at least 8 characters';
              }
              if (password.length > 100) {
                return 'Password must not exceed 100 characters';
              }
              return null;
            },
          ),
          const SizedBox(height: 18),
          const AuthFieldLabel('Confirm new password'),
          TextFormField(
            key: const ValueKey('reset-confirm'),
            controller: _confirmPassword,
            obscureText: _obscureConfirm,
            autofillHints: const [AutofillHints.newPassword],
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _confirmReset(),
            decoration: InputDecoration(
              hintText: 'Re-enter your new password',
              suffixIcon: IconButton(
                tooltip:
                    _obscureConfirm ? 'Show password' : 'Hide password',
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
                return 'Re-enter your new password';
              }
              if (value != _newPassword.text) {
                return 'Passwords do not match';
              }
              return null;
            },
          ),
          if (_error != null) ...[
            const SizedBox(height: 16),
            _ErrorBanner(message: _error!),
          ],
          const SizedBox(height: 22),
          SizedBox(
            height: 52,
            child: FilledButton(
              key: const ValueKey('reset-submit'),
              onPressed: _submitting ? null : _confirmReset,
              child: _submitting
                  ? const _ButtonProgress()
                  : const Text('Reset password'),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.center,
            children: [
              TextButton(
                key: const ValueKey('reset-change-email'),
                onPressed: _submitting
                    ? null
                    : () => setState(() {
                          _step = _ResetStep.email;
                          _error = null;
                          _codeError = null;
                        }),
                child: const Text('Use a different email'),
              ),
              TextButton(
                key: const ValueKey('reset-resend'),
                onPressed: _submitting ? null : _resendCode,
                child: const Text('Resend code'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String? _validateEmail(String? value) {
    final email = value?.trim() ?? '';

    if (email.isEmpty) {
      return 'Enter your email address';
    }

    final valid = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(email);

    return valid ? null : 'Enter a valid email address';
  }
}

class _ButtonProgress extends StatelessWidget {
  const _ButtonProgress();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: 22,
      height: 22,
      child: CircularProgressIndicator(
        strokeWidth: 2.4,
        color: Colors.white,
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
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

/// Six digit boxes backed by a single real text field, so typing, pasting a
/// code from the mail app, and keyboard autofill all work naturally.
class _CodeInputField extends StatefulWidget {
  const _CodeInputField({
    super.key,
    required this.controller,
    required this.onChanged,
    this.enabled = true,
    this.hasError = false,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final bool hasError;

  @override
  State<_CodeInputField> createState() => _CodeInputFieldState();
}

class _CodeInputFieldState extends State<_CodeInputField> {
  final FocusNode _focusNode = FocusNode();
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    _focusNode.dispose();
    super.dispose();
  }

  void _onFocusChanged() {
    setState(() => _focused = _focusNode.hasFocus);
  }

  @override
  Widget build(BuildContext context) {
    final text = widget.controller.text;

    return Stack(
      children: [
        Row(
          children: List.generate(6, (index) {
            final digit = index < text.length ? text[index] : '';
            final active = _focused && index == text.length.clamp(0, 5);

            return Expanded(
              child: Padding(
                padding: EdgeInsets.only(right: index == 5 ? 0 : 8),
                child: Container(
                  height: 56,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active ? AppColors.mint : AppColors.mist,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: widget.hasError
                          ? AppColors.danger
                          : active
                              ? AppColors.brandGreen
                              : AppColors.outline,
                      width: active ? 2 : 1,
                    ),
                  ),
                  child: Text(
                    digit,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                      color: AppColors.ink,
                    ),
                  ),
                ),
              ),
            );
          }),
        ),
        // The real input sits transparently on top so the boxes stay purely
        // visual while the field handles keyboard, paste, and autofill.
        Positioned.fill(
          child: Opacity(
            opacity: 0.01,
            child: TextField(
              controller: widget.controller,
              focusNode: _focusNode,
              enabled: widget.enabled,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.next,
              maxLength: 6,
              showCursor: false,
              autofillHints: const [AutofillHints.oneTimeCode],
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(6),
              ],
              decoration: const InputDecoration(
                counterText: '',
                border: InputBorder.none,
                contentPadding: EdgeInsets.zero,
              ),
              onChanged: widget.onChanged,
            ),
          ),
        ),
      ],
    );
  }
}
