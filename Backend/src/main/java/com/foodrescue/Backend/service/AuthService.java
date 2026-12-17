package com.foodrescue.Backend.service;

import com.foodrescue.Backend.dto.*;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.exception.InvalidTokenException;
import com.foodrescue.Backend.repository.UserRepository;
import com.foodrescue.Backend.security.JwtService;
import com.foodrescue.Backend.util.Timestamps;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.security.authentication.AuthenticationManager;
import org.springframework.security.authentication.BadCredentialsException;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.core.Authentication;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.UUID;

@Service
@RequiredArgsConstructor
@Slf4j
public class AuthService {

    private final UserRepository userRepository;
    private final PasswordEncoder passwordEncoder;
    private final JwtService jwtService;
    private final AuthenticationManager authenticationManager;
    private final CurrentUserService currentUserService;

    // Register a new user.
    @Transactional
    public UserResponseDto register(UserRegistrationDto dto) {
        if (userRepository.existsByEmail(dto.getEmail())) {
            throw new IllegalArgumentException("Email already registered: " + dto.getEmail());
        }

        if (dto.getRole() == User.Role.ADMIN) {
            throw new IllegalArgumentException("Invalid role for self-registration");
        }

        User user = User.builder()
                .email(dto.getEmail().toLowerCase().trim())
                .password(passwordEncoder.encode(dto.getPassword()))
                .role(dto.getRole())
                .fullName(dto.getFullName().trim())
                .phone(dto.getPhone() != null ? dto.getPhone().trim() : null)
                .isActive(true)
                .build();

        User saved = userRepository.save(user);
        log.info("User registered: {}", saved.getId());

        return mapToUserResponse(saved);
    }

    // Authenticate and issue tokens.
    public AuthResponseDto login(LoginRequestDto dto) {
        // Spring Security validates credentials
        Authentication authentication = authenticationManager.authenticate(
                new UsernamePasswordAuthenticationToken(
                        dto.getEmail().toLowerCase().trim(),
                        dto.getPassword()
                )
        );

        if (!authentication.isAuthenticated()) {
            throw new BadCredentialsException("Invalid credentials");
        }

        User user = userRepository.findByEmail(dto.getEmail().toLowerCase().trim())
                .orElseThrow(() -> new BadCredentialsException("User not found"));

        int tokenVersion = tokenVersionOf(user);
        String accessToken = jwtService.generateAccessToken(
                user.getEmail(), user.getRole().name(), tokenVersion);
        String refreshToken = jwtService.generateRefreshToken(user.getEmail(), tokenVersion);

        log.info("User logged in: {}", user.getEmail());

        return AuthResponseDto.builder()
                .accessToken(accessToken)
                .refreshToken(refreshToken)
                .tokenType("Bearer")
                .expiresIn(900L) // 15 minutes in seconds
                .user(mapToUserResponse(user))
                .build();
    }

    // Refresh access token using valid refresh token.
    public AuthResponseDto refresh(String refreshToken) {
        // Only a refresh token may be exchanged here. An access token is not
        // a valid refresh credential even though it is signed with the same key.
        if (!jwtService.isTokenValid(refreshToken, JwtService.TOKEN_TYPE_REFRESH)) {
            throw new InvalidTokenException("Invalid or expired refresh token");
        }

        String email = jwtService.extractEmail(refreshToken);

        User user = userRepository.findByEmail(email)
                .orElseThrow(() -> new InvalidTokenException("User not found"));

        // A password reset bumps token_version; refresh tokens issued before it
        // must stop working, otherwise the reset would not end the old session.
        if (jwtService.extractTokenVersion(refreshToken) != tokenVersionOf(user)) {
            throw new InvalidTokenException("Session has been revoked");
        }

        // Issue new access token (refresh token remains valid until its own expiry)
        String newAccessToken = jwtService.generateAccessToken(
                user.getEmail(), user.getRole().name(), tokenVersionOf(user));

        log.info("Token refreshed for: {}", email);

        return AuthResponseDto.builder()
                .accessToken(newAccessToken)
                .refreshToken(refreshToken) // Return same refresh token
                .tokenType("Bearer")
                .expiresIn(900L)
                .user(mapToUserResponse(user))
                .build();
    }

    private int tokenVersionOf(User user) {
        return user.getTokenVersion() == null ? 0 : user.getTokenVersion();
    }

    private UserResponseDto mapToUserResponse(User user) {
        return UserResponseDto.builder()
                .id(user.getId())
                .email(user.getEmail())
                .role(user.getRole())
                .fullName(user.getFullName())
                .phone(user.getPhone())
                .isActive(user.getIsActive())
                .createdAt(user.getCreatedAt())
                .updatedAt(Timestamps.toMicros(user.getUpdatedAt()))
                .build();
    }

    @Transactional(readOnly = true)
    public UserResponseDto getUser() {
        User currentUser = currentUserService.getCurrentUser();
        return mapToUserResponse(currentUser);
    }

}