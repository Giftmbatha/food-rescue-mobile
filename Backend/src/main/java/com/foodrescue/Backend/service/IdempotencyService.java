package com.foodrescue.Backend.service;

import com.foodrescue.Backend.entity.IdempotencyKey;
import com.foodrescue.Backend.exception.IdempotencyKeyReusedException;
import com.foodrescue.Backend.exception.InvalidIdempotencyKeyException;
import com.foodrescue.Backend.repository.IdempotencyKeyRepository;
import lombok.extern.slf4j.Slf4j;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.annotation.Transactional;
import org.springframework.transaction.support.TransactionTemplate;
import tools.jackson.databind.ObjectMapper;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.Duration;
import java.time.LocalDateTime;
import java.util.HexFormat;
import java.util.UUID;
import java.util.function.Supplier;

/**
 * Executes a write at most once per {@code (user, Idempotency-Key)} pair.
 *
 * The business mutation and the idempotency record are committed in one
 * transaction. A duplicate request replays the stored JSON response; a
 * concurrent duplicate loses on the unique constraint, rolls back its own
 * writes, and then replays the winner's stored response.
 *
 * Calls without a key run unchanged so older clients keep working.
 */
@Service
@Slf4j
public class IdempotencyService {

    public static final String HEADER = "Idempotency-Key";

    private static final int MAX_KEY_LENGTH = 255;
    private static final Duration KEY_TTL = Duration.ofDays(7);

    private final IdempotencyKeyRepository idempotencyKeyRepository;
    private final CurrentUserService currentUserService;
    private final ObjectMapper objectMapper;
    private final TransactionTemplate transactionTemplate;

    public IdempotencyService(
            IdempotencyKeyRepository idempotencyKeyRepository,
            CurrentUserService currentUserService,
            ObjectMapper objectMapper,
            PlatformTransactionManager transactionManager) {
        this.idempotencyKeyRepository = idempotencyKeyRepository;
        this.currentUserService = currentUserService;
        this.objectMapper = objectMapper;
        this.transactionTemplate = new TransactionTemplate(transactionManager);
    }

    /**
     * Run {@code action} once for the current user and idempotency key.
     *
     * @param rawKey         value of the {@code Idempotency-Key} header, may be null/blank
     * @param operation      stable operation name including method and path
     * @param payload        request body (or equivalent) used to detect key reuse
     * @param responseStatus HTTP status returned by the endpoint, stored for audit
     * @param responseType   type used to deserialize the stored response on replay
     * @param action         business write to execute on the first attempt
     */
    public <T> T execute(
            String rawKey,
            String operation,
            Object payload,
            int responseStatus,
            Class<T> responseType,
            Supplier<T> action) {

        String key = normalizeKey(rawKey);
        if (key == null) {
            return action.get();
        }

        UUID userId = currentUserService.getCurrentUser().getId();
        String fingerprint = fingerprint(operation, payload);

        try {
            return transactionTemplate.execute(status -> {
                IdempotencyKey existing = idempotencyKeyRepository
                        .findByUserIdAndIdempotencyKey(userId, key)
                        .orElse(null);

                if (existing != null) {
                    return replay(existing, fingerprint, responseType);
                }

                T result = action.get();
                String responseBody = serializeResponse(result);

                LocalDateTime now = LocalDateTime.now();
                IdempotencyKey record = IdempotencyKey.builder()
                        .userId(userId)
                        .idempotencyKey(key)
                        .requestFingerprint(fingerprint)
                        .responseStatus(responseStatus)
                        .responseBody(responseBody)
                        .expiresAt(now.plus(KEY_TTL))
                        .build();

                // Flush so a duplicate concurrent request hits the unique
                // constraint before this transaction commits.
                idempotencyKeyRepository.saveAndFlush(record);
                return result;
            });
        } catch (DataIntegrityViolationException ex) {
            // Another request with the same key committed first. Look it up
            // outside the rolled-back transaction and replay its response.
            IdempotencyKey existing = idempotencyKeyRepository
                    .findByUserIdAndIdempotencyKey(userId, key)
                    .orElseThrow(() -> ex);
            return replay(existing, fingerprint, responseType);
        }
    }

    /**
     * Variant for endpoints that return HTTP 204 / no body.
     */
    public void executeVoid(
            String rawKey,
            String operation,
            Object payload,
            int responseStatus,
            Runnable action) {
        execute(rawKey, operation, payload, responseStatus, Void.class, () -> {
            action.run();
            return null;
        });
    }

    /**
     * Remove expired idempotency records. Runs hourly; keys only need to live
     * slightly longer than the client's retry window.
     */
    @Scheduled(
            fixedDelayString = "${app.idempotency.cleanup-interval-ms:3600000}",
            initialDelayString = "${app.idempotency.cleanup-initial-delay-ms:3600000}")
    @Transactional
    public void purgeExpired() {
        int removed = idempotencyKeyRepository.deleteExpired(LocalDateTime.now());
        if (removed > 0) {
            log.info("Removed {} expired idempotency keys", removed);
        }
    }

    private String normalizeKey(String rawKey) {
        if (rawKey == null) {
            return null;
        }
        String key = rawKey.trim();
        if (key.isEmpty()) {
            return null;
        }
        if (key.length() > MAX_KEY_LENGTH) {
            throw new InvalidIdempotencyKeyException(
                    "Idempotency-Key must not exceed " + MAX_KEY_LENGTH + " characters");
        }
        return key;
    }

    private String fingerprint(String operation, Object payload) {
        String payloadJson;
        try {
            payloadJson = payload == null ? "" : objectMapper.writeValueAsString(payload);
        } catch (Exception ex) {
            throw new RuntimeException("Could not serialize idempotent request payload", ex);
        }

        String canonical = operation + "\n" + payloadJson;
        try {
            MessageDigest digest = MessageDigest.getInstance("SHA-256");
            return HexFormat.of().formatHex(digest.digest(canonical.getBytes(StandardCharsets.UTF_8)));
        } catch (NoSuchAlgorithmException ex) {
            throw new IllegalStateException("SHA-256 is not available", ex);
        }
    }

    private String serializeResponse(Object result) {
        if (result == null) {
            return null;
        }
        try {
            return objectMapper.writeValueAsString(result);
        } catch (Exception ex) {
            throw new RuntimeException("Could not serialize idempotent response", ex);
        }
    }

    private <T> T replay(IdempotencyKey existing, String fingerprint, Class<T> responseType) {
        if (!existing.getRequestFingerprint().equals(fingerprint)) {
            throw new IdempotencyKeyReusedException(
                    "Idempotency-Key was already used for a different request");
        }

        String body = existing.getResponseBody();
        if (body == null || responseType == null || responseType == Void.class) {
            return null;
        }

        try {
            return objectMapper.readValue(body, responseType);
        } catch (Exception ex) {
            throw new RuntimeException("Could not deserialize stored idempotent response", ex);
        }
    }
}
