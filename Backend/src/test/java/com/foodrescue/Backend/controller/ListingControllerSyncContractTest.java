package com.foodrescue.Backend.controller;

import com.foodrescue.Backend.dto.ListingRequestDto;
import com.foodrescue.Backend.dto.ListingResponseDto;
import com.foodrescue.Backend.entity.FoodCategory;
import com.foodrescue.Backend.entity.IdempotencyKey;
import com.foodrescue.Backend.entity.ListingStatus;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.exception.GlobalExceptionHandler;
import com.foodrescue.Backend.exception.PreconditionRequiredException;
import com.foodrescue.Backend.exception.StaleWriteException;
import com.foodrescue.Backend.repository.IdempotencyKeyRepository;
import com.foodrescue.Backend.service.ClaimService;
import com.foodrescue.Backend.service.CurrentUserService;
import com.foodrescue.Backend.service.IdempotencyService;
import com.foodrescue.Backend.service.ListingService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;
import org.springframework.transaction.PlatformTransactionManager;
import org.springframework.transaction.TransactionDefinition;
import org.springframework.transaction.TransactionStatus;
import org.springframework.transaction.support.SimpleTransactionStatus;
import tools.jackson.databind.ObjectMapper;
import tools.jackson.databind.json.JsonMapper;

import java.time.LocalDateTime;
import java.util.HashMap;
import java.util.Map;
import java.util.Optional;
import java.util.UUID;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.times;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.put;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@ExtendWith(MockitoExtension.class)
class ListingControllerSyncContractTest {

    @Mock
    private ListingService listingService;
    @Mock
    private ClaimService claimService;
    @Mock
    private CurrentUserService currentUserService;
    @Mock
    private IdempotencyKeyRepository idempotencyKeyRepository;

    private final ObjectMapper objectMapper = JsonMapper.builder().build();
    private final Map<String, IdempotencyKey> idempotencyStore = new HashMap<>();

    private MockMvc mockMvc;
    private UUID donorId;
    private UUID listingId;
    private User donor;
    private ListingResponseDto currentListing;

    @BeforeEach
    void setUp() {
        donorId = UUID.randomUUID();
        listingId = UUID.randomUUID();
        donor = User.builder()
                .id(donorId)
                .email("donor@example.com")
                .role(User.Role.DONOR)
                .fullName("Donor")
                .isActive(true)
                .build();
        currentListing = ListingResponseDto.builder()
                .id(listingId)
                .title("Fresh bread")
                .category(FoodCategory.BAKERY)
                .quantityKg(5.0)
                .status(ListingStatus.AVAILABLE)
                .updatedAt(LocalDateTime.of(2026, 12, 17, 10, 15, 30, 123_456_000))
                .build();

        IdempotencyService idempotencyService = new IdempotencyService(
                idempotencyKeyRepository,
                currentUserService,
                objectMapper,
                new NoOpTransactionManager());

        mockMvc = MockMvcBuilders
                .standaloneSetup(new ListingController(
                        listingService, currentUserService, claimService, idempotencyService))
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    @Test
    void staleListingUpdateReturns409WithCurrentListing() throws Exception {
        when(listingService.updateListing(eq(listingId), any(ListingRequestDto.class)))
                .thenThrow(new StaleWriteException("Listing was modified", currentListing));

        mockMvc.perform(put("/api/v1/listings/{id}", listingId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(updateRequest("Updated title", "2026-12-17T10:00:00.000000")))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.status").value(409))
                .andExpect(jsonPath("$.error.code").value("STALE_WRITE"))
                .andExpect(jsonPath("$.data.id").value(listingId.toString()))
                .andExpect(jsonPath("$.data.title").value("Fresh bread"))
                .andExpect(jsonPath("$.data.status").value("AVAILABLE"))
                .andExpect(jsonPath("$.data.updatedAt").exists());
    }

    @Test
    void listingUpdateWithoutExpectedUpdatedAtReturns428() throws Exception {
        when(listingService.updateListing(eq(listingId), any(ListingRequestDto.class)))
                .thenThrow(new PreconditionRequiredException("expectedUpdatedAt is required"));

        mockMvc.perform(put("/api/v1/listings/{id}", listingId)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(updateRequest("Updated title", null)))
                .andExpect(status().isPreconditionRequired())
                .andExpect(jsonPath("$.status").value(428))
                .andExpect(jsonPath("$.error.code").value("PRECONDITION_REQUIRED"));
    }

    @Test
    void listingUpdateReplaysStoredResponseForSameIdempotencyKey() throws Exception {
        stubIdempotencyStore();
        when(currentUserService.getCurrentUser()).thenReturn(donor);
        when(listingService.updateListing(eq(listingId), any(ListingRequestDto.class)))
                .thenReturn(currentListing);

        String body = updateRequest("Updated title", "2026-12-17T10:15:30.123456");

        mockMvc.perform(put("/api/v1/listings/{id}", listingId)
                        .header("Idempotency-Key", "listing-update-1")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.id").value(listingId.toString()))
                .andExpect(jsonPath("$.updatedAt").exists());

        mockMvc.perform(put("/api/v1/listings/{id}", listingId)
                        .header("Idempotency-Key", "listing-update-1")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.id").value(listingId.toString()))
                .andExpect(jsonPath("$.title").value("Fresh bread"));

        verify(listingService, times(1)).updateListing(eq(listingId), any(ListingRequestDto.class));
    }

    @Test
    void listingUpdateWithSameIdempotencyKeyAndDifferentPayloadReturns409() throws Exception {
        stubIdempotencyStore();
        when(currentUserService.getCurrentUser()).thenReturn(donor);
        when(listingService.updateListing(eq(listingId), any(ListingRequestDto.class)))
                .thenReturn(currentListing);

        mockMvc.perform(put("/api/v1/listings/{id}", listingId)
                        .header("Idempotency-Key", "listing-update-2")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(updateRequest("First title", "2026-12-17T10:15:30.123456")))
                .andExpect(status().isOk());

        mockMvc.perform(put("/api/v1/listings/{id}", listingId)
                        .header("Idempotency-Key", "listing-update-2")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(updateRequest("Different title", "2026-12-17T10:15:30.123456")))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.error.code").value("IDEMPOTENCY_KEY_REUSED"));

        verify(listingService, times(1)).updateListing(eq(listingId), any(ListingRequestDto.class));
    }

    @Test
    void listingCreateReplaysStoredCreatedResponse() throws Exception {
        stubIdempotencyStore();
        when(currentUserService.getCurrentUser()).thenReturn(donor);
        when(listingService.createListing(any(ListingRequestDto.class))).thenReturn(currentListing);

        String body = updateRequest("Fresh bread", null);

        mockMvc.perform(post("/api/v1/listings")
                        .header("Idempotency-Key", "listing-create-1")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.id").value(listingId.toString()));

        mockMvc.perform(post("/api/v1/listings")
                        .header("Idempotency-Key", "listing-create-1")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(body))
                .andExpect(status().isCreated())
                .andExpect(jsonPath("$.id").value(listingId.toString()));

        verify(listingService, times(1)).createListing(any(ListingRequestDto.class));
        verify(idempotencyKeyRepository, times(1)).saveAndFlush(any(IdempotencyKey.class));
    }

    @Test
    void invalidOverlongIdempotencyKeyReturns400() throws Exception {
        mockMvc.perform(put("/api/v1/listings/{id}", listingId)
                        .header("Idempotency-Key", "x".repeat(256))
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(updateRequest("Updated title", "2026-12-17T10:15:30.123456")))
                .andExpect(status().isBadRequest())
                .andExpect(jsonPath("$.error.code").value("INVALID_IDEMPOTENCY_KEY"));

        verify(listingService, never()).updateListing(any(), any());
    }

    @Test
    void staleListingDeleteReturns409WithCurrentListing() throws Exception {
        org.mockito.Mockito.doThrow(new StaleWriteException("Listing was modified", currentListing))
                .when(listingService)
                .deleteListing(eq(listingId), any(LocalDateTime.class));

        mockMvc.perform(delete("/api/v1/listings/{id}", listingId)
                        .param("expectedUpdatedAt", "2026-12-17T10:00:00.000000"))
                .andExpect(status().isConflict())
                .andExpect(jsonPath("$.error.code").value("STALE_WRITE"))
                .andExpect(jsonPath("$.data.id").value(listingId.toString()))
                .andExpect(jsonPath("$.data.updatedAt").exists());
    }

    @Test
    void listingDeleteWithoutExpectedUpdatedAtReturns428() throws Exception {
        org.mockito.Mockito.doThrow(new PreconditionRequiredException("expectedUpdatedAt is required"))
                .when(listingService)
                .deleteListing(eq(listingId), isNull());

        mockMvc.perform(delete("/api/v1/listings/{id}", listingId))
                .andExpect(status().isPreconditionRequired())
                .andExpect(jsonPath("$.error.code").value("PRECONDITION_REQUIRED"));
    }

    @Test
    void listingDeleteWithIdempotencyKeyRunsOnceAndReplays204() throws Exception {
        stubIdempotencyStore();
        when(currentUserService.getCurrentUser()).thenReturn(donor);
        LocalDateTime expectedUpdatedAt = LocalDateTime.of(2026, 12, 17, 10, 15, 30, 123_456_000);
        String expectedParam = "2026-12-17T10:15:30.123456";

        mockMvc.perform(delete("/api/v1/listings/{id}", listingId)
                        .header("Idempotency-Key", "listing-delete-1")
                        .param("expectedUpdatedAt", expectedParam))
                .andExpect(status().isNoContent());

        mockMvc.perform(delete("/api/v1/listings/{id}", listingId)
                        .header("Idempotency-Key", "listing-delete-1")
                        .param("expectedUpdatedAt", expectedParam))
                .andExpect(status().isNoContent());

        verify(listingService, times(1)).deleteListing(listingId, expectedUpdatedAt);
    }

    private void stubIdempotencyStore() {
        when(idempotencyKeyRepository.findByUserIdAndIdempotencyKey(any(UUID.class), anyString()))
                .thenAnswer(invocation -> Optional.ofNullable(
                        idempotencyStore.get(invocation.getArgument(0) + ":" + invocation.getArgument(1))));
        when(idempotencyKeyRepository.saveAndFlush(any(IdempotencyKey.class)))
                .thenAnswer(invocation -> {
                    IdempotencyKey key = invocation.getArgument(0);
                    idempotencyStore.put(key.getUserId() + ":" + key.getIdempotencyKey(), key);
                    return key;
                });
    }

    private String updateRequest(String title, String expectedUpdatedAt) {
        String expiry = LocalDateTime.now().plusDays(5).withNano(0).toString();
        String expected = expectedUpdatedAt == null
                ? ""
                : ",\"expectedUpdatedAt\":\"" + expectedUpdatedAt + "\"";
        return "{\"title\":\"" + title + "\","
                + "\"description\":\"Baked today\","
                + "\"category\":\"BAKERY\","
                + "\"quantityKg\":5.0,"
                + "\"expiryDate\":\"" + expiry + "\","
                + "\"pickupAddress\":\"1 Main Road\","
                + "\"pickupWindow\":\"10:00-12:00\","
                + "\"allowPartialClaims\":false"
                + expected
                + "}";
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
