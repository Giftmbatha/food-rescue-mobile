package com.foodrescue.Backend.service;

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

import static org.assertj.core.api.Assertions.assertThatThrownBy;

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
        String accessToken = jwtService.generateAccessToken("donor@example.com", "DONOR");

        assertThatThrownBy(() -> authService.refresh(accessToken))
                .isInstanceOf(InvalidTokenException.class);
    }

    @Test
    void refreshRejectsGarbage() {
        assertThatThrownBy(() -> authService.refresh("not-a-token"))
                .isInstanceOf(InvalidTokenException.class);
    }
}
