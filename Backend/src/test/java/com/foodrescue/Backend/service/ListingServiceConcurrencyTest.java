package com.foodrescue.Backend.service;

import com.foodrescue.Backend.dto.ListingRequestDto;
import com.foodrescue.Backend.dto.ListingResponseDto;
import com.foodrescue.Backend.entity.Donor;
import com.foodrescue.Backend.entity.FoodCategory;
import com.foodrescue.Backend.entity.Listing;
import com.foodrescue.Backend.entity.ListingStatus;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.exception.PreconditionRequiredException;
import com.foodrescue.Backend.exception.StaleWriteException;
import com.foodrescue.Backend.repository.DonorRepository;
import com.foodrescue.Backend.repository.ListingRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.anyInt;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class ListingServiceConcurrencyTest {

    @Mock
    private ListingRepository listingRepository;
    @Mock
    private DonorRepository donorRepository;
    @Mock
    private CurrentUserService currentUserService;
    @Mock
    private ListingImageService listingImageService;
    @Mock
    private NotificationService notificationService;

    private ListingService listingService;

    private final UUID donorId = UUID.randomUUID();
    private final UUID listingId = UUID.randomUUID();
    private final LocalDateTime originalUpdatedAt = LocalDateTime.of(2026, 12, 17, 10, 0, 0, 123_456_000);

    private User donorUser;
    private Donor donor;
    private Listing listing;

    @BeforeEach
    void setUp() {
        listingService = new ListingService(
                listingRepository,
                donorRepository,
                currentUserService,
                listingImageService,
                notificationService);

        donorUser = User.builder()
                .id(donorId)
                .email("donor@example.com")
                .role(User.Role.DONOR)
                .fullName("Donor")
                .build();

        donor = Donor.builder()
                .id(donorId)
                .user(donorUser)
                .orgName("Corner Bakery")
                .orgType(Donor.OrgType.BAKERY)
                .address("1 Main Road")
                .build();

        listing = Listing.builder()
                .id(listingId)
                .donor(donor)
                .title("Fresh bread")
                .description("Baked today")
                .category(FoodCategory.BAKERY)
                .quantityKg(5.0)
                .expiryDate(LocalDateTime.now().plusDays(2))
                .pickupAddress("1 Main Road")
                .pickupWindow("10:00-12:00")
                .status(ListingStatus.AVAILABLE)
                .allowPartialClaims(false)
                .createdAt(originalUpdatedAt.minusHours(1))
                .updatedAt(originalUpdatedAt)
                .build();
    }

    @Test
    void updateWithCurrentUpdatedAtSucceedsAndExposesNewUpdatedAt() {
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(listingRepository.findById(listingId)).thenReturn(Optional.of(listing));

        LocalDateTime newUpdatedAt = originalUpdatedAt.plusMinutes(1);
        when(listingRepository.saveAndFlush(listing)).thenAnswer(invocation -> {
            listing.setUpdatedAt(newUpdatedAt);
            return listing;
        });
        stubResponseMapping();

        ListingResponseDto response = listingService.updateListing(
                listingId, request(originalUpdatedAt, "Updated bread"));

        assertThat(response.getTitle()).isEqualTo("Updated bread");
        assertThat(response.getUpdatedAt()).isEqualTo(newUpdatedAt);
        assertThat(listing.getUpdatedAt()).isEqualTo(newUpdatedAt);
        verify(listingRepository).saveAndFlush(listing);
    }

    @Test
    void updateWithStaleUpdatedAtReturnsCurrentEntityWithoutSaving() {
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(listingRepository.findById(listingId)).thenReturn(Optional.of(listing));
        stubResponseMapping();

        assertThatThrownBy(() -> listingService.updateListing(
                listingId, request(originalUpdatedAt.minusSeconds(1), "Stale title")))
                .isInstanceOf(StaleWriteException.class)
                .hasMessageContaining("modified");

        StaleWriteException thrown = catchStale(() -> listingService.updateListing(
                listingId, request(originalUpdatedAt.minusSeconds(1), "Stale title")));
        ListingResponseDto current = (ListingResponseDto) thrown.getCurrentEntity();
        assertThat(current.getId()).isEqualTo(listingId);
        assertThat(current.getTitle()).isEqualTo("Fresh bread");
        assertThat(current.getUpdatedAt()).isEqualTo(originalUpdatedAt);
        assertThat(listing.getTitle()).isEqualTo("Fresh bread");
        verify(listingRepository, never()).saveAndFlush(any());
    }

    @Test
    void updateWithoutExpectedUpdatedAtIsRejectedBeforeSaving() {
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(listingRepository.findById(listingId)).thenReturn(Optional.of(listing));

        assertThatThrownBy(() -> listingService.updateListing(
                listingId, request(null, "No version")))
                .isInstanceOf(PreconditionRequiredException.class)
                .hasMessageContaining("expectedUpdatedAt");

        verify(listingRepository, never()).saveAndFlush(any());
    }

    @Test
    void updateAcceptsPostgresMicrosecondRoundingDifference() {
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(listingRepository.findById(listingId)).thenReturn(Optional.of(listing));
        when(listingRepository.saveAndFlush(listing)).thenReturn(listing);
        stubResponseMapping();

        ListingRequestDto dto = request(originalUpdatedAt.plusNanos(700), "Rounded title");
        ListingResponseDto response = listingService.updateListing(listingId, dto);

        assertThat(response.getTitle()).isEqualTo("Rounded title");
        verify(listingRepository).saveAndFlush(listing);
    }

    @Test
    void deleteWithStaleUpdatedAtReturnsCurrentEntityWithoutSaving() {
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(listingRepository.findById(listingId)).thenReturn(Optional.of(listing));
        stubResponseMapping();

        StaleWriteException thrown = catchStale(
                () -> listingService.deleteListing(listingId, originalUpdatedAt.minusSeconds(1)));

        ListingResponseDto current = (ListingResponseDto) thrown.getCurrentEntity();
        assertThat(current.getId()).isEqualTo(listingId);
        assertThat(current.getStatus()).isEqualTo(ListingStatus.AVAILABLE);
        assertThat(listing.getStatus()).isEqualTo(ListingStatus.AVAILABLE);
        verify(listingRepository, never()).saveAndFlush(any());
    }

    @Test
    void deleteWithoutExpectedUpdatedAtIsRejectedBeforeSaving() {
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(listingRepository.findById(listingId)).thenReturn(Optional.of(listing));

        assertThatThrownBy(() -> listingService.deleteListing(listingId, null))
                .isInstanceOf(PreconditionRequiredException.class)
                .hasMessageContaining("expectedUpdatedAt");

        verify(listingRepository, never()).saveAndFlush(any());
    }

    @Test
    void deleteWithCurrentUpdatedAtSoftDeletesListing() {
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(listingRepository.findById(listingId)).thenReturn(Optional.of(listing));
        when(listingRepository.saveAndFlush(listing)).thenReturn(listing);

        listingService.deleteListing(listingId, originalUpdatedAt);

        assertThat(listing.getStatus()).isEqualTo(ListingStatus.EXPIRED);
        verify(listingRepository).saveAndFlush(listing);
    }

    @Test
    void createListingResponseExposesUpdatedAt() {
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(donorRepository.findById(donorId)).thenReturn(Optional.of(donor));
        LocalDateTime createdUpdatedAt = originalUpdatedAt.plusMinutes(5);
        when(listingRepository.saveAndFlush(any(Listing.class))).thenAnswer(invocation -> {
            Listing saved = invocation.getArgument(0);
            saved.setId(listingId);
            saved.setCreatedAt(createdUpdatedAt);
            saved.setUpdatedAt(createdUpdatedAt);
            return saved;
        });
        stubResponseMapping();

        ListingResponseDto response = listingService.createListing(request(null, "New bread"));

        assertThat(response.getId()).isEqualTo(listingId);
        assertThat(response.getUpdatedAt()).isEqualTo(createdUpdatedAt);
        verify(listingImageService).attachImages(any(Listing.class), any(), any());
    }

    private StaleWriteException catchStale(Runnable action) {
        try {
            action.run();
            throw new AssertionError("Expected StaleWriteException");
        } catch (StaleWriteException ex) {
            return ex;
        }
    }

    private void stubResponseMapping() {
        when(listingImageService.getImagesWithUrls(any(Listing.class), anyInt()))
                .thenReturn(List.of());
        when(listingRepository.countClaimsByListingId(listingId)).thenReturn(0);
    }

    private ListingRequestDto request(LocalDateTime expectedUpdatedAt, String title) {
        return ListingRequestDto.builder()
                .title(title)
                .description("Baked today")
                .category(FoodCategory.BAKERY)
                .quantityKg(5.0)
                .expiryDate(LocalDateTime.now().plusDays(2))
                .pickupAddress("1 Main Road")
                .pickupWindow("10:00-12:00")
                .allowPartialClaims(false)
                .expectedUpdatedAt(expectedUpdatedAt)
                .build();
    }
}
