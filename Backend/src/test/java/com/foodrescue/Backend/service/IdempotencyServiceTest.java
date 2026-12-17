package com.foodrescue.Backend.service;

import com.foodrescue.Backend.dto.ListingResponseDto;
import com.foodrescue.Backend.dto.RatingRequestDto;
import com.foodrescue.Backend.entity.IdempotencyKey;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.exception.IdempotencyKeyReusedException;
import com.foodrescue.Backend.exception.InvalidIdempotencyKeyException;
import com.foodrescue.Backend.repository.IdempotencyKeyRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.TransactionStatus;
import org.springframework.transaction.support.SimpleTransactionStatus;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.time.LocalDateTime;
import java.util.HexFormat;
import java.util.Optional;
import java.util.UUID;
import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class IdempotencyServiceTest {

    @Mock
    private IdempotencyKeyRepository repository;

    @Mock
    private CurrentUserService currentUserService;

    private final ObjectMapper objectMapper = JsonMapper.builder().build();
    private final UUID userId = UUID.randomUUID();
    private IdempotencyService service;

    @BeforeEach
    void setUp() {
        service = new IdempotencyService(
                repository,
                currentUserService,
                objectMapper,
                new NoOpTransactionManager());
    }

    @Test
    void runsActionWithoutKeyAndStoresNothing() {
        ListingResponseDto response = service.execute(
                null,
                "POST /listings",
                request(5),
                201,
                ListingResponseDto.class,
                () -> response("Fresh bread", LocalDateTime.of(2026, 12, 17, 10, 0)));

        assertThat(response.getTitle()).isEqualTo("Fresh bread");
        verifyNoInteractions(repository, currentUserService);
    }

    @Test
    void blankKeyIsTreatedAsAbsent() {
        ListingResponseDto response = service.execute(
                "   ",
                "POST /listings",
                request(5),
                201,
                ListingResponseDto.class,
                () -> response("Fresh bread", LocalDateTime.of(2026, 12, 17, 10, 0)));

        assertThat(response.getTitle()).isEqualTo("Fresh bread");
        verifyNoInteractions(repository, currentUserService);
    }

    @Test
    void firstCallRunsActionAndStoresSerializedResponse() throws Exception {
        when(currentUserService.getCurrentUser()).thenReturn(user());
        when(repository.findByUserIdAndIdempotencyKey(userId, "key-1")).thenReturn(Optional.empty());
        RatingRequestDto payload = request(5);
        LocalDateTime updatedAt = LocalDateTime.of(2026, 12, 17, 10, 15, 30, 123_456_000);

        ListingResponseDto result = service.execute(
                " key-1 ",
                "POST /listings",
                payload,
                201,
                ListingResponseDto.class,
                () -> response("Fresh bread", updatedAt));

        assertThat(result.getTitle()).isEqualTo("Fresh bread");
        assertThat(result.getUpdatedAt()).isEqualTo(updatedAt);

        ArgumentCaptor<IdempotencyKey> saved = ArgumentCaptor.forClass(IdempotencyKey.class);
        verify(repository).saveAndFlush(saved.capture());

        IdempotencyKey record = saved.getValue();
        assertThat(record.getUserId()).isEqualTo(userId);
        assertThat(record.getIdempotencyKey()).isEqualTo("key-1");
        assertThat(record.getRequestFingerprint())
                .isEqualTo(fingerprint("POST /listings", payload));
        assertThat(record.getResponseStatus()).isEqualTo(201);
        assertThat(record.getResponseBody()).contains("\"title\":\"Fresh bread\"");
        assertThat(record.getExpiresAt()).isAfter(LocalDateTime.now().plusDays(6));
    }

    @Test
    void replaysStoredResponseWithoutRunningActionAgain() throws Exception {
        when(currentUserService.getCurrentUser()).thenReturn(user());
        RatingRequestDto payload = request(4);
        ListingResponseDto original = response("Stored bread", LocalDateTime.of(2026, 12, 17, 10, 0));
        IdempotencyKey existing = storedRecord("key-1", "POST /listings", payload, 201, original);

        when(repository.findByUserIdAndIdempotencyKey(userId, "key-1"))
                .thenReturn(Optional.of(existing));

        AtomicInteger runs = new AtomicInteger();
        ListingResponseDto replay = service.execute(
                "key-1",
                "POST /listings",
                payload,
                201,
                ListingResponseDto.class,
                () -> {
                    runs.incrementAndGet();
                    return response("Should not run", LocalDateTime.now());
                });

        assertThat(runs).hasValue(0);
        assertThat(replay.getId()).isEqualTo(original.getId());
        assertThat(replay.getTitle()).isEqualTo("Stored bread");
        assertThat(replay.getUpdatedAt()).isEqualTo(original.getUpdatedAt());
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void rejectsKeyReusedForDifferentPayload() throws Exception {
        when(currentUserService.getCurrentUser()).thenReturn(user());
        IdempotencyKey existing = storedRecord(
                "key-1",
                "POST /listings",
                request(4),
                201,
                response("Stored bread", LocalDateTime.of(2026, 12, 17, 10, 0)));
        when(repository.findByUserIdAndIdempotencyKey(userId, "key-1"))
                .thenReturn(Optional.of(existing));

        AtomicInteger runs = new AtomicInteger();
        assertThatThrownBy(() -> service.execute(
                "key-1",
                "POST /listings",
                request(5),
                201,
                ListingResponseDto.class,
                () -> {
                    runs.incrementAndGet();
                    return response("Should not run", LocalDateTime.now());
                }))
                .isInstanceOf(IdempotencyKeyReusedException.class)
                .hasMessageContaining("different request");

        assertThat(runs).hasValue(0);
        verify(repository, never()).saveAndFlush(any());
    }

    @Test
    void rejectsKeyReusedForDifferentOperation() throws Exception {
        when(currentUserService.getCurrentUser()).thenReturn(user());
        RatingRequestDto payload = request(4);
        IdempotencyKey existing = storedRecord(
                "key-1",
                "POST /listings",
                payload,
                201,
                response("Stored bread", LocalDateTime.of(2026, 12, 17, 10, 0)));
        when(repository.findByUserIdAndIdempotencyKey(userId, "key-1"))
                .thenReturn(Optional.of(existing));

        assertThatThrownBy(() -> service.execute(
                "key-1",
                "POST /claims",
                payload,
                201,
                ListingResponseDto.class,
                () -> response("Should not run", LocalDateTime.now())))
                .isInstanceOf(IdempotencyKeyReusedException.class);
    }

    @Test
    void concurrentDuplicateReplaysWinnerAfterUniqueConstraintLoses() throws Exception {
        when(currentUserService.getCurrentUser()).thenReturn(user());
        RatingRequestDto payload = request(5);
        ListingResponseDto winner = response("Winner", LocalDateTime.of(2026, 12, 17, 10, 0));
        IdempotencyKey existing = storedRecord("key-race", "POST /listings", payload, 201, winner);

        when(repository.findByUserIdAndIdempotencyKey(userId, "key-race"))
                .thenReturn(Optional.empty(), Optional.of(existing));
        when(repository.saveAndFlush(any(IdempotencyKey.class)))
                .thenThrow(new DataIntegrityViolationException("duplicate idempotency key"));

        ListingResponseDto replay = service.execute(
                "key-race",
                "POST /listings",
                payload,
                201,
                ListingResponseDto.class,
                () -> response("Loser", LocalDateTime.now()));

        assertThat(replay.getTitle()).isEqualTo("Winner");
        verify(repository).saveAndFlush(any(IdempotencyKey.class));
    }

    @Test
    void rethrowsBusinessConstraintViolationWhenNoWinningRecordExists() throws Exception {
        when(currentUserService.getCurrentUser()).thenReturn(user());
        RatingRequestDto payload = request(5);
        when(repository.findByUserIdAndIdempotencyKey(userId, "key-dup"))
                .thenReturn(Optional.empty());
        DataIntegrityViolationException original =
                new DataIntegrityViolationException("some other constraint");
        when(repository.saveAndFlush(any(IdempotencyKey.class))).thenThrow(original);

        assertThatThrownBy(() -> service.execute(
                "key-dup",
                "POST /listings",
                payload,
                201,
                ListingResponseDto.class,
                () -> response("Anything", LocalDateTime.now())))
                .isSameAs(original);
    }

    @Test
    void voidExecutionStoresNoBodyAndReplaysWithoutRerunning() throws Exception {
        when(currentUserService.getCurrentUser()).thenReturn(user());
        when(repository.findByUserIdAndIdempotencyKey(userId, "key-delete"))
                .thenReturn(Optional.empty());
        AtomicInteger runs = new AtomicInteger();

        service.executeVoid("key-delete", "DELETE /listings/1", null, 204,
                () -> runs.incrementAndGet());

        ArgumentCaptor<IdempotencyKey> saved = ArgumentCaptor.forClass(IdempotencyKey.class);
        verify(repository).saveAndFlush(saved.capture());
        assertThat(saved.getValue().getResponseBody()).isNull();
        assertThat(saved.getValue().getResponseStatus()).isEqualTo(204);
        assertThat(runs).hasValue(1);

        when(repository.findByUserIdAndIdempotencyKey(userId, "key-delete"))
                .thenReturn(Optional.of(saved.getValue()));
        service.executeVoid("key-delete", "DELETE /listings/1", null, 204,
                () -> runs.incrementAndGet());

        assertThat(runs).hasValue(1);
    }

    @Test
    void rejectsOverlongKeyBeforeTouchingPersistence() {
        String key = "x".repeat(256);

        assertThatThrownBy(() -> service.execute(
                key,
                "POST /listings",
                request(5),
                201,
                ListingResponseDto.class,
                () -> response("Should not run", LocalDateTime.now())))
                .isInstanceOf(InvalidIdempotencyKeyException.class)
                .hasMessageContaining("255");

        verifyNoInteractions(repository, currentUserService);
    }

    @Test
    void purgeExpiredDelegatesCutoffToRepository() {
        when(repository.deleteExpired(any(LocalDateTime.class))).thenReturn(3);

        service.purgeExpired();

        verify(repository).deleteExpired(any(LocalDateTime.class));
    }

    private User user() {
        return User.builder().id(userId).email("donor@example.com").build();
    }

    private RatingRequestDto request(int score) {
        return RatingRequestDto.builder()
                .claimId(UUID.randomUUID())
                .score(score)
                .comment("  Great pickup  ")
                .build();
    }

    private ListingResponseDto response(String title, LocalDateTime updatedAt) {
        return ListingResponseDto.builder()
                .id(UUID.randomUUID())
                .title(title)
                .status(com.foodrescue.Backend.entity.ListingStatus.AVAILABLE)
                .updatedAt(updatedAt)
                .build();
    }

    private IdempotencyKey storedRecord(
            String key,
            String operation,
            Object payload,
            int status,
            Object response) throws Exception {
        return IdempotencyKey.builder()
                .id(UUID.randomUUID())
                .userId(userId)
                .idempotencyKey(key)
                .requestFingerprint(fingerprint(operation, payload))
                .responseStatus(status)
                .responseBody(objectMapper.writeValueAsString(response))
                .expiresAt(LocalDateTime.now().plusDays(7))
                .build();
    }

    private String fingerprint(String operation, Object payload) throws Exception {
        String payloadJson = objectMapper.writeValueAsString(payload);
        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        return HexFormat.of().formatHex(digest.digest(
                (operation + "\n" + payloadJson).getBytes(StandardCharsets.UTF_8)));
    }

    private static final class NoOpTransactionManager implements PlatformTransactionManager {
        @Override
        public TransactionStatus getTransaction(TransactionDefinition definition) {
            return new SimpleTransactionStatus();
        }

        @Override
        public void commit(TransactionStatus status) {
        }

        @Override
        public void rollback(TransactionStatus status) {
        }
    }
}
