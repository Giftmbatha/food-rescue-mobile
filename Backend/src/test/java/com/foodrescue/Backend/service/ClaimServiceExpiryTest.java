package com.foodrescue.Backend.service;

import com.foodrescue.Backend.dto.ClaimRequestDto;
import com.foodrescue.Backend.entity.Donor;
import com.foodrescue.Backend.entity.Listing;
import com.foodrescue.Backend.entity.ListingStatus;
import com.foodrescue.Backend.entity.Ngo;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.repository.ClaimRepository;
import com.foodrescue.Backend.repository.ListingRepository;
import com.foodrescue.Backend.repository.NgoRepository;
import com.foodrescue.Backend.repository.RatingRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.time.LocalDateTime;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class ClaimServiceExpiryTest {

    @Mock
    private ClaimRepository claimRepository;
    @Mock
    private ListingRepository listingRepository;
    @Mock
    private NgoRepository ngoRepository;
    @Mock
    private RatingRepository ratingRepository;
    @Mock
    private CurrentUserService currentUserService;
    @Mock
    private NotificationService notificationService;

    private ClaimService claimService;

    private final UUID ngoId = UUID.randomUUID();

    @BeforeEach
    void setUp() {
        claimService = new ClaimService(
                claimRepository,
                listingRepository,
                ngoRepository,
                ratingRepository,
                currentUserService,
                notificationService);
    }

    private User ngoUser() {
        return User.builder()
                .id(ngoId)
                .email("ngo@example.com")
                .role(User.Role.NGO)
                .fullName("NGO")
                .build();
    }

    private ClaimRequestDto request(UUID listingId) {
        return ClaimRequestDto.builder()
                .listingId(listingId)
                .proposedPickupTime(LocalDateTime.now().plusHours(1))
                .message("Can collect")
                .build();
    }

    @Test
    void createClaimRejectsExpiredListingAndMarksItExpired() {
        User user = ngoUser();
        when(currentUserService.getCurrentUser()).thenReturn(user);
        when(ngoRepository.findById(ngoId))
                .thenReturn(Optional.of(Ngo.builder().id(ngoId).user(user).orgName("Helping Hands").build()));

        UUID listingId = UUID.randomUUID();
        Listing expired = Listing.builder()
                .id(listingId)
                .title("Old bread")
                .status(ListingStatus.AVAILABLE)
                .expiryDate(LocalDateTime.now().minusMinutes(5))
                .allowPartialClaims(false)
                .build();
        when(listingRepository.findById(listingId)).thenReturn(Optional.of(expired));

        assertThatThrownBy(() -> claimService.createClaim(request(listingId)))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("expired");

        assertThat(expired.getStatus()).isEqualTo(ListingStatus.EXPIRED);
        verify(listingRepository).save(expired);
        verify(claimRepository, never()).save(any());
    }

    @Test
    void approveClaimRejectsWhenListingHasExpired() {
        UUID donorUserId = UUID.randomUUID();
        User donorUser = User.builder()
                .id(donorUserId)
                .email("donor@example.com")
                .role(User.Role.DONOR)
                .fullName("Donor")
                .build();
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);

        Donor donor = Donor.builder()
                .id(donorUserId)
                .user(donorUser)
                .orgName("Bakery")
                .build();
        Listing listing = Listing.builder()
                .id(UUID.randomUUID())
                .donor(donor)
                .title("Bread")
                .status(ListingStatus.CLAIMED)
                .expiryDate(LocalDateTime.now().minusMinutes(1))
                .build();

        UUID claimId = UUID.randomUUID();
        com.foodrescue.Backend.entity.Claim claim = com.foodrescue.Backend.entity.Claim.builder()
                .id(claimId)
                .listing(listing)
                .ngo(Ngo.builder().id(ngoId).orgName("Helping Hands").build())
                .status(com.foodrescue.Backend.entity.ClaimStatus.PENDING)
                .proposedPickupTime(LocalDateTime.now().plusHours(1))
                .build();

        when(claimRepository.findById(claimId)).thenReturn(Optional.of(claim));

        assertThatThrownBy(() -> claimService.approveClaim(claimId, "ok"))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("expired");

        assertThat(claim.getStatus()).isEqualTo(com.foodrescue.Backend.entity.ClaimStatus.PENDING);
        verify(claimRepository, never()).save(any());
    }
}
