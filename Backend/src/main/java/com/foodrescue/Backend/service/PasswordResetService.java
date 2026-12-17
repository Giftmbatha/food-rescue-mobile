package com.foodrescue.Backend.service;

import com.foodrescue.Backend.entity.PasswordResetCode;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.event.PasswordResetCodeIssuedEvent;
import com.foodrescue.Backend.exception.InvalidResetCodeException;
import com.foodrescue.Backend.repository.PasswordResetCodeRepository;
import com.foodrescue.Backend.repository.UserRepository;
import lombok.extern.slf4j.Slf4j;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.ApplicationEventPublisher;
import org.springframework.security.crypto.password.PasswordEncoder;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.security.SecureRandom;
import java.time.LocalDateTime;
import java.util.List;
import java.util.Locale;
import java.util.Optional;
import java.util.UUID;

/**
 * Forgot-password flow: issue a 6-digit code by email, then exchange it for a
 * new password.
 *
 * Security rules:
 * - Requesting a code never reveals whether the email is registered.
 * - Only the BCrypt hash of the code is stored.
 * - Codes expire, are single-use, and lock out after maxAttempts wrong tries.
 * - A successful reset bumps the user's token_version, which invalidates every
 *   access and refresh token issued before the reset.
 */
@Service
@Slf4j
public class PasswordResetService {

    private static final int CODE_BOUND = 1_000_000;
    private static final int MAX_IP_LENGTH = 64;

    private final UserRepository userRepository;
    private final PasswordResetCodeRepository resetCodeRepository;
    private final PasswordEncoder passwordEncoder;
    private final ApplicationEventPublisher eventPublisher;
    private final int codeTtlMinutes;
    private final int maxAttempts;
    private final SecureRandom secureRandom = new SecureRandom();

    public PasswordResetService(
            UserRepository userRepository,
            PasswordResetCodeRepository resetCodeRepository,
            PasswordEncoder passwordEncoder,
            ApplicationEventPublisher eventPublisher,
            @Value("${app.password-reset.code-ttl-minutes:15}") int codeTtlMinutes,
            @Value("${app.password-reset.max-attempts:5}") int maxAttempts) {
        this.userRepository = userRepository;
        this.resetCodeRepository = resetCodeRepository;
        this.passwordEncoder = passwordEncoder;
        this.eventPublisher = eventPublisher;
        this.codeTtlMinutes = codeTtlMinutes;
        this.maxAttempts = maxAttempts;
    }

    /**
     * Issue a fresh reset code. Unknown or inactive accounts are silently
     * ignored so the response is identical either way.
     */
    @Transactional
    public void requestCode(String rawEmail, String clientIp) {
        String email = normalize(rawEmail);
        Optional<User> maybeUser = userRepository.findByEmail(email);

        if (maybeUser.isEmpty() || !Boolean.TRUE.equals(maybeUser.get().getIsActive())) {
            log.info("Password reset requested for an unknown or inactive account");
            return;
        }

        User user = maybeUser.get();
        LocalDateTime now = LocalDateTime.now();
        invalidateActiveCodes(user.getId(), now);

        String code = generateCode();
        PasswordResetCode resetCode = PasswordResetCode.builder()
                .userId(user.getId())
                .codeHash(passwordEncoder.encode(code))
                .expiresAt(now.plusMinutes(codeTtlMinutes))
                .attempts(0)
                .requestedIp(truncate(clientIp, MAX_IP_LENGTH))
                .build();
        resetCodeRepository.save(resetCode);

        // The email is sent asynchronously after the transaction commits so a
        // slow or failing provider cannot hold the DB connection or make the
        // response measurably slower for registered addresses.
        eventPublisher.publishEvent(new PasswordResetCodeIssuedEvent(
                user.getId(), user.getEmail(), user.getFullName(), code, codeTtlMinutes));

        log.info("Password reset code issued for user {}", user.getId());
    }

    /**
     * Verify a code and set the new password.
     *
     * noRollbackFor is intentional: a wrong code increments the attempt
     * counter and that increment must be committed even though the call fails.
     */
    @Transactional(noRollbackFor = InvalidResetCodeException.class)
    public void confirmReset(String rawEmail, String code, String newPassword) {
        String email = normalize(rawEmail);
        User user = userRepository.findByEmail(email)
                .orElseThrow(InvalidResetCodeException::new);

        if (!Boolean.TRUE.equals(user.getIsActive())) {
            throw new InvalidResetCodeException();
        }

        List<PasswordResetCode> activeCodes =
                resetCodeRepository.findActiveForUpdate(user.getId());
        if (activeCodes.isEmpty()) {
            throw new InvalidResetCodeException();
        }

        PasswordResetCode resetCode = activeCodes.get(0);
        LocalDateTime now = LocalDateTime.now();

        if (resetCode.getConsumedAt() != null || resetCode.getExpiresAt().isBefore(now)) {
            throw new InvalidResetCodeException();
        }

        int attempts = resetCode.getAttempts() == null ? 0 : resetCode.getAttempts();
        if (attempts >= maxAttempts) {
            throw new InvalidResetCodeException();
        }

        String candidate = code == null ? "" : code.trim();
        boolean matches = candidate.length() == 6
                && candidate.chars().allMatch(Character::isDigit)
                && passwordEncoder.matches(candidate, resetCode.getCodeHash());

        if (!matches) {
            attempts++;
            resetCode.setAttempts(attempts);
            if (attempts >= maxAttempts) {
                resetCode.setConsumedAt(now);
            }
            resetCodeRepository.save(resetCode);
            log.warn("Wrong password reset code for user {} (attempt {}/{})",
                    user.getId(), attempts, maxAttempts);
            throw new InvalidResetCodeException();
        }

        user.setPassword(passwordEncoder.encode(newPassword));
        user.setTokenVersion(tokenVersionOf(user) + 1);
        userRepository.save(user);

        activeCodes.forEach(c -> c.setConsumedAt(now));
        resetCodeRepository.saveAll(activeCodes);

        log.info("Password reset for user {}; previous sessions revoked", user.getId());
    }

    private void invalidateActiveCodes(UUID userId, LocalDateTime now) {
        List<PasswordResetCode> active = resetCodeRepository.findByUserIdAndConsumedAtIsNull(userId);
        for (PasswordResetCode existing : active) {
            existing.setConsumedAt(now);
        }
        if (!active.isEmpty()) {
            resetCodeRepository.saveAll(active);
        }
    }

    private String generateCode() {
        return String.format("%06d", secureRandom.nextInt(CODE_BOUND));
    }

    private static int tokenVersionOf(User user) {
        return user.getTokenVersion() == null ? 0 : user.getTokenVersion();
    }

    private static String normalize(String email) {
        return email == null ? "" : email.trim().toLowerCase(Locale.ROOT);
    }

    private static String truncate(String value, int maxLength) {
        if (value == null) {
            return null;
        }
        return value.length() <= maxLength ? value : value.substring(0, maxLength);
    }
}
