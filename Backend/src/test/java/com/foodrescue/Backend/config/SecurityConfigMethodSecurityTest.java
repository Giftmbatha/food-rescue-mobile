package com.foodrescue.Backend.config;

import org.junit.jupiter.api.AfterEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;
import org.springframework.security.access.AccessDeniedException;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.security.authentication.UsernamePasswordAuthenticationToken;
import org.springframework.security.config.annotation.method.configuration.EnableMethodSecurity;
import org.springframework.security.core.authority.SimpleGrantedAuthority;
import org.springframework.security.core.context.SecurityContextHolder;
import org.springframework.test.context.junit.jupiter.SpringJUnitConfig;

import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;

/**
 * Guards the fix for @PreAuthorize being silently ignored: method security
 * only works when @EnableMethodSecurity is present on a configuration class.
 */
@SpringJUnitConfig(SecurityConfigMethodSecurityTest.TestConfig.class)
class SecurityConfigMethodSecurityTest {

    @Configuration
    @EnableMethodSecurity
    static class TestConfig {
        @Bean
        Guarded guarded() {
            return new Guarded();
        }
    }

    static class Guarded {
        @PreAuthorize("hasRole('DONOR')")
        public void donorOnly() {
        }
    }

    @Autowired
    private Guarded guarded;

    @AfterEach
    void clearContext() {
        SecurityContextHolder.clearContext();
    }

    @Test
    void preAuthorizeIsEnforcedWhenMethodSecurityIsEnabled() {
        authenticateAs("ROLE_NGO");
        assertThatThrownBy(() -> guarded.donorOnly())
                .isInstanceOf(AccessDeniedException.class);

        authenticateAs("ROLE_DONOR");
        assertThatCode(() -> guarded.donorOnly()).doesNotThrowAnyException();
    }

    @Test
    void securityConfigTurnsOnMethodSecurity() {
        assertThat(SecurityConfig.class.isAnnotationPresent(EnableMethodSecurity.class)).isTrue();
    }

    private static void authenticateAs(String role) {
        SecurityContextHolder.getContext().setAuthentication(
                new UsernamePasswordAuthenticationToken(
                        "user@example.com",
                        null,
                        List.of(new SimpleGrantedAuthority(role))
                )
        );
    }
}
