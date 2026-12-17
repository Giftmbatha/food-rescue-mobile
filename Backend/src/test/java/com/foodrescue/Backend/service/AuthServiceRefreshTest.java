package com.foodrescue.Backend.service;

import com.foodrescue.Backend.dto.AuthResponseDto;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.exception.InvalidTokenException;
import com.foodrescue.Backend.repository.UserRepository;
import com.foodrescue.Backend.security.JwtService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.authentication.AuthenticationManager;
import org.springframework.security.crypto.password.PasswordEncoder;

import java.util.Base64;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class AuthServiceRefreshTest {

    @Mock
    private UserRepository userRepository;

    @Mock
    private PasswordEncoder passwordEncoder;

    @Mock
    private AuthenticationManager authenticationManager;

    @Mock
    private CurrentUserService currentUserService;

    private JwtService jwtService;
    private AuthService authService;

    @BeforeEach
    void setUp() {
        String secret = Base64.getEncoder().encodeToString(
                "test-secret-key-at-least-32-bytes-long!!".getBytes()
        );
        jwtService = new JwtService(secret, 900_000L, 604_800_000L);
        authService = new AuthService(
                userRepository,
                passwordEncoder,
                jwtService,
                authenticationManager,
                currentUserService
        );
    }

    @Test
    void refreshRejectsAnAccessToken() {
        String accessToken = jwtService.generateAccessToken("donor@example.com", "DONOR", 0);

        assertThatThrownBy(() -> authService.refresh(accessToken))
                .isInstanceOf(InvalidTokenException.class);
    }

    @Test
    void refreshRejectsGarbage() {
        assertThatThrownBy(() -> authService.refresh("not-a-token"))
                .isInstanceOf(InvalidTokenException.class);
    }

    @Test
    void refreshRejectsTokenIssuedBeforeAPasswordReset() {
        User user = userWithTokenVersion(1);
        when(userRepository.findByEmail(user.getEmail())).thenReturn(Optional.of(user));

        String staleRefresh = jwtService.generateRefreshToken("donor@example.com", 0);

        assertThatThrownBy(() -> authService.refresh(staleRefresh))
                .isInstanceOf(InvalidTokenException.class);
    }

    @Test
    void refreshAcceptsTokenAtCurrentVersion() {
        User user = userWithTokenVersion(2);
        when(userRepository.findByEmail(user.getEmail())).thenReturn(Optional.of(user));

        String refresh = jwtService.generateRefreshToken("donor@example.com", 2);

        AuthResponseDto response = authService.refresh(refresh);

        assertThat(jwtService.extractTokenVersion(response.getAccessToken())).isEqualTo(2);
        assertThat(jwtService.extractTokenVersion(response.getRefreshToken())).isEqualTo(2);
    }

    private static User userWithTokenVersion(int tokenVersion) {
        return User.builder()
                .id(UUID.randomUUID())
                .email("donor@example.com")
                .password("hash")
                .role(User.Role.DONOR)
                .fullName("Donor")
                .isActive(true)
                .tokenVersion(tokenVersion)
                .build();
    }
}
