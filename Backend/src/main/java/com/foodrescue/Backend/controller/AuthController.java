package com.foodrescue.Backend.controller;

import com.foodrescue.Backend.dto.*;
import com.foodrescue.Backend.security.AuthRateLimiter;
import com.foodrescue.Backend.service.AuthService;
import com.foodrescue.Backend.service.PasswordResetService;
import jakarta.servlet.http.HttpServletRequest;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.Locale;

// Authentication controller handling registration, login, and token refresh.
@RestController
@RequestMapping("/api/v1/auth")
@RequiredArgsConstructor
@Slf4j
public class AuthController {

    private final AuthService authService;
    private final AuthRateLimiter rateLimiter;
    private final PasswordResetService passwordResetService;

    // Register a new user account.
    @PostMapping("/register")
    public ResponseEntity<ApiResponse<UserResponseDto>> register(
            @Valid @RequestBody UserRegistrationDto registrationDto,
            HttpServletRequest request) {

        rateLimiter.checkAllowed(
                "register:" + clientIp(request) + ":"
                        + registrationDto.getEmail().toLowerCase(Locale.ROOT));

        log.info("Registration request for email: {}", registrationDto.getEmail());

        UserResponseDto createdUser = authService.register(registrationDto);

        return ResponseEntity
                .status(HttpStatus.CREATED)
                .body(ApiResponse.created(createdUser));
    }

    // Authenticate user and issue JWT tokens.
    @PostMapping("/login")
    public ResponseEntity<ApiResponse<AuthResponseDto>> login(
            @Valid @RequestBody LoginRequestDto loginDto,
            HttpServletRequest request) {

        rateLimiter.checkAllowed(
                "login:" + clientIp(request) + ":"
                        + loginDto.getEmail().toLowerCase(Locale.ROOT));

        log.info("Login attempt for email: {}", loginDto.getEmail());

        AuthResponseDto authResponse = authService.login(loginDto);

        return ResponseEntity.ok(ApiResponse.success(authResponse));
    }

    private String clientIp(HttpServletRequest request) {
        String remote = request.getRemoteAddr();
        return remote == null ? "unknown" : remote;
    }

    // Get current donor's profile.
    @GetMapping("/me")
    public ResponseEntity<UserResponseDto> getUserProfile() {
        return ResponseEntity.ok(authService.getUser());
    }

    /**
     * Refresh access token using refresh token.
     *
     * POST /api/v1/auth/refresh
     *
     * Body: { "refreshToken": "..." }
     */
    @PostMapping("/refresh")
    public ResponseEntity<ApiResponse<AuthResponseDto>> refresh(
            @RequestBody RefreshTokenRequestDto requestDto) {

        log.info("Token refresh request");

        AuthResponseDto authResponse = authService.refresh(requestDto.getRefreshToken());

        return ResponseEntity.ok(ApiResponse.success(authResponse));
    }

    /**
     * Request a 6-digit password reset code by email.
     *
     * Always answers 202 with the same message, whether or not the address is
     * registered, so the endpoint cannot be used to discover accounts.
     */
    @PostMapping("/password-reset/request")
    public ResponseEntity<ApiResponse<Void>> requestPasswordReset(
            @Valid @RequestBody PasswordResetRequestDto requestDto,
            HttpServletRequest request) {

        String normalizedEmail = requestDto.getEmail().toLowerCase(Locale.ROOT);
        rateLimiter.checkAllowed(
                "password-reset-request:" + clientIp(request) + ":" + normalizedEmail);
        // Per-account cap across IPs, on top of the per-IP+email limit above.
        rateLimiter.checkAllowed("password-reset-account:" + normalizedEmail);

        passwordResetService.requestCode(requestDto.getEmail(), clientIp(request));

        ApiResponse<Void> response = ApiResponse.<Void>builder()
                .status(HttpStatus.ACCEPTED.value())
                .statusText("success")
                .message("If that email is registered, a reset code is on its way.")
                .build();

        return ResponseEntity.accepted().body(response);
    }

    /**
     * Exchange a reset code for a new password.
     *
     * On success every existing session for the account is invalidated.
     */
    @PostMapping("/password-reset/confirm")
    public ResponseEntity<Void> confirmPasswordReset(
            @Valid @RequestBody PasswordResetConfirmDto confirmDto,
            HttpServletRequest request) {

        rateLimiter.checkAllowed(
                "password-reset-confirm:" + clientIp(request) + ":"
                        + confirmDto.getEmail().toLowerCase(Locale.ROOT));

        passwordResetService.confirmReset(
                confirmDto.getEmail(), confirmDto.getCode(), confirmDto.getNewPassword());

        return ResponseEntity.noContent().build();
    }

    // Health check endpoint.
    @GetMapping("/health")
    public ResponseEntity<ApiResponse<String>> health() {
        return ResponseEntity.ok(ApiResponse.success("Auth service is healthy"));
    }
}