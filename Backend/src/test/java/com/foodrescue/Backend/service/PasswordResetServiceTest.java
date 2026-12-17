package com.foodrescue.Backend.service;

import com.foodrescue.Backend.entity.PasswordResetCode;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.exception.InvalidResetCodeException;
import com.foodrescue.Backend.repository.PasswordResetCodeRepository;
import com.foodrescue.Backend.repository.UserRepository;
import com.foodrescue.Backend.service.email.EmailSender;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.security.crypto.bcrypt.BCryptPasswordEncoder;
import org.springframework.security.crypto.password.PasswordEncoder;

import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatCode;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.ArgumentMatchers.anyList;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.doThrow;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class PasswordResetServiceTest {

    private static final String EMAIL = "donor@example.com";
    private static final int TTL_MINUTES = 15;
    private static final int MAX_ATTEMPTS = 5;

    @Mock
    private UserRepository userRepository;

    @Mock
    private PasswordResetCodeRepository resetCodeRepository;

    @Mock
    private EmailSender emailSender;

    private PasswordEncoder passwordEncoder;
    private PasswordResetService service;

    @BeforeEach
    void setUp() {
        // Low strength keeps the real hashing/matching path fast in tests.
        passwordEncoder = new BCryptPasswordEncoder(4);
        service = new PasswordResetService(
                userRepository,
                resetCodeRepository,
                passwordEncoder,
                emailSender,
                TTL_MINUTES,
                MAX_ATTEMPTS
        );
    }

    // ---------- requestCode ----------

    @Test
    void requestForUnknownEmailSendsNothing() {
        when(userRepository.findByEmail("nobody@example.com")).thenReturn(Optional.empty());

        assertThatCode(() -> service.requestCode("nobody@example.com", "10.0.0.1"))
                .doesNotThrowAnyException();

        verifyNoInteractions(resetCodeRepository, emailSender);
    }

    @Test
    void requestForInactiveAccountSendsNothing() {
        User user = user(0, false);
        when(userRepository.findByEmail(EMAIL)).thenReturn(Optional.of(user));

        service.requestCode(EMAIL, "10.0.0.1");

        verifyNoInteractions(resetCodeRepository, emailSender);
    }

    @Test
    void requestStoresOnlyAHashAndEmailsTheCode() {
        User user = user(0, true);
        when(userRepository.findByEmail(EMAIL)).thenReturn(Optional.of(user));
        when(resetCodeRepository.findByUserIdAndConsumedAtIsNull(user.getId())).thenReturn(List.of());
        when(resetCodeRepository.save(any(PasswordResetCode.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));

        service.requestCode("  Donor@Example.com ", "10.0.0.1");

        ArgumentCaptor<PasswordResetCode> savedCaptor = ArgumentCaptor.forClass(PasswordResetCode.class);
        verify(resetCodeRepository).save(savedCaptor.capture());
        PasswordResetCode saved = savedCaptor.getValue();

        ArgumentCaptor<String> codeCaptor = ArgumentCaptor.forClass(String.class);
        verify(emailSender).sendPasswordResetCode(
                eq(EMAIL), eq("Donor"), codeCaptor.capture(), eq(TTL_MINUTES));
        String emailedCode = codeCaptor.getValue();

        assertThat(emailedCode).matches("\\d{6}");
        assertThat(saved.getCodeHash()).isNotEqualTo(emailedCode);
        assertThat(passwordEncoder.matches(emailedCode, saved.getCodeHash())).isTrue();
        assertThat(saved.getAttempts()).isZero();
        assertThat(saved.getExpiresAt()).isAfter(LocalDateTime.now().plusMinutes(TTL_MINUTES - 1));
        assertThat(saved.getRequestedIp()).isEqualTo("10.0.0.1");
        assertThat(saved.getConsumedAt()).isNull();
    }

    @Test
    void requestInvalidatesEarlierUnusedCodes() {
        User user = user(0, true);
        PasswordResetCode earlier = activeCode(user, "111111");
        when(userRepository.findByEmail(EMAIL)).thenReturn(Optional.of(user));
        when(resetCodeRepository.findByUserIdAndConsumedAtIsNull(user.getId()))
                .thenReturn(new ArrayList<>(List.of(earlier)));
        when(resetCodeRepository.save(any(PasswordResetCode.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));

        service.requestCode(EMAIL, "10.0.0.1");

        assertThat(earlier.getConsumedAt()).isNotNull();
        verify(resetCodeRepository).saveAll(List.of(earlier));
    }

    @Test
    void requestStillSucceedsWhenEmailDeliveryFails() {
        User user = user(0, true);
        when(userRepository.findByEmail(EMAIL)).thenReturn(Optional.of(user));
        when(resetCodeRepository.findByUserIdAndConsumedAtIsNull(user.getId())).thenReturn(List.of());
        when(resetCodeRepository.save(any(PasswordResetCode.class)))
                .thenAnswer(invocation -> invocation.getArgument(0));
        doThrow(new RuntimeException("Resend unavailable"))
                .when(emailSender).sendPasswordResetCode(anyString(), anyString(), anyString(), anyInt());

        assertThatCode(() -> service.requestCode(EMAIL, "10.0.0.1"))
                .doesNotThrowAnyException();
    }

    // ---------- confirmReset ----------

    @Test
    void confirmWithCorrectCodeUpdatesPasswordAndRevokesSessions() {
        User user = user(1, true);
        PasswordResetCode code = activeCode(user, "482913");
        stubConfirmLookup(user, code);

        service.confirmReset(EMAIL, "482913", "new-password-123");

        assertThat(passwordEncoder.matches("new-password-123", user.getPassword())).isTrue();
        assertThat(user.getTokenVersion()).isEqualTo(2);
        assertThat(code.getConsumedAt()).isNotNull();
        verify(userRepository).save(user);
        verify(resetCodeRepository).saveAll(List.of(code));
    }

    @Test
    void confirmRejectsWrongCodeAndCountsTheAttempt() {
        User user = user(0, true);
        PasswordResetCode code = activeCode(user, "482913");
        stubConfirmLookup(user, code);

        assertThatThrownBy(() -> service.confirmReset(EMAIL, "000000", "new-password-123"))
                .isInstanceOf(InvalidResetCodeException.class)
                .hasMessage(InvalidResetCodeException.MESSAGE);

        assertThat(code.getAttempts()).isEqualTo(1);
        assertThat(code.getConsumedAt()).isNull();
        assertThat(user.getTokenVersion()).isZero();
        verify(resetCodeRepository).save(code);
        verify(userRepository, never()).save(any());
    }

    @Test
    void confirmLocksTheCodeAfterMaxWrongAttempts() {
        User user = user(0, true);
        PasswordResetCode code = activeCode(user, "482913");
        code.setAttempts(MAX_ATTEMPTS - 1);
        stubConfirmLookup(user, code);

        assertThatThrownBy(() -> service.confirmReset(EMAIL, "000000", "new-password-123"))
                .isInstanceOf(InvalidResetCodeException.class);

        assertThat(code.getAttempts()).isEqualTo(MAX_ATTEMPTS);
        assertThat(code.getConsumedAt()).isNotNull();

        // Further tries with the correct code are refused once locked.
        when(resetCodeRepository.findActiveForUpdate(user.getId())).thenReturn(List.of());
        assertThatThrownBy(() -> service.confirmReset(EMAIL, "482913", "new-password-123"))
                .isInstanceOf(InvalidResetCodeException.class);
        verify(userRepository, never()).save(any());
    }

    @Test
    void confirmRejectsExpiredCode() {
        User user = user(0, true);
        PasswordResetCode code = activeCode(user, "482913");
        code.setExpiresAt(LocalDateTime.now().minusMinutes(1));
        stubConfirmLookup(user, code);

        assertThatThrownBy(() -> service.confirmReset(EMAIL, "482913", "new-password-123"))
                .isInstanceOf(InvalidResetCodeException.class);

        assertThat(user.getTokenVersion()).isZero();
        verify(userRepository, never()).save(any());
    }

    @Test
    void confirmRejectsAlreadyLockedCodeEvenWithCorrectCode() {
        User user = user(0, true);
        PasswordResetCode code = activeCode(user, "482913");
        code.setAttempts(MAX_ATTEMPTS);
        stubConfirmLookup(user, code);

        assertThatThrownBy(() -> service.confirmReset(EMAIL, "482913", "new-password-123"))
                .isInstanceOf(InvalidResetCodeException.class);

        verify(userRepository, never()).save(any());
    }

    @Test
    void confirmRejectsWhenThereIsNoActiveCode() {
        User user = user(0, true);
        when(userRepository.findByEmail(EMAIL)).thenReturn(Optional.of(user));
        when(resetCodeRepository.findActiveForUpdate(user.getId())).thenReturn(List.of());

        assertThatThrownBy(() -> service.confirmReset(EMAIL, "482913", "new-password-123"))
                .isInstanceOf(InvalidResetCodeException.class);

        verify(userRepository, never()).save(any());
    }

    @Test
    void confirmRejectsUnknownEmailWithSameMessage() {
        when(userRepository.findByEmail("nobody@example.com")).thenReturn(Optional.empty());

        assertThatThrownBy(() -> service.confirmReset("nobody@example.com", "482913", "new-password-123"))
                .isInstanceOf(InvalidResetCodeException.class)
                .hasMessage(InvalidResetCodeException.MESSAGE);

        verifyNoInteractions(resetCodeRepository);
    }

    @Test
    void confirmRejectsNonNumericCodeWithoutTouchingHash() {
        User user = user(0, true);
        PasswordResetCode code = activeCode(user, "482913");
        stubConfirmLookup(user, code);

        assertThatThrownBy(() -> service.confirmReset(EMAIL, "abcdef", "new-password-123"))
                .isInstanceOf(InvalidResetCodeException.class);

        assertThat(code.getAttempts()).isEqualTo(1);
    }

    // ---------- helpers ----------

    private void stubConfirmLookup(User user, PasswordResetCode code) {
        when(userRepository.findByEmail(EMAIL)).thenReturn(Optional.of(user));
        when(resetCodeRepository.findActiveForUpdate(user.getId())).thenReturn(new ArrayList<>(List.of(code)));
    }

    private User user(int tokenVersion, boolean active) {
        return User.builder()
                .id(UUID.randomUUID())
                .email(EMAIL)
                .password(passwordEncoder.encode("old-password-123"))
                .role(User.Role.DONOR)
                .fullName("Donor")
                .isActive(active)
                .tokenVersion(tokenVersion)
                .build();
    }

    private PasswordResetCode activeCode(User user, String rawCode) {
        return PasswordResetCode.builder()
                .id(UUID.randomUUID())
                .userId(user.getId())
                .codeHash(passwordEncoder.encode(rawCode))
                .expiresAt(LocalDateTime.now().plusMinutes(TTL_MINUTES))
                .attempts(0)
                .build();
    }
}
