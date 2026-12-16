package com.foodrescue.Backend.service;

import com.foodrescue.Backend.dto.ClaimResponseDto;
import com.foodrescue.Backend.entity.Claim;
import com.foodrescue.Backend.entity.ClaimStatus;
import com.foodrescue.Backend.entity.Donor;
import com.foodrescue.Backend.entity.Listing;
import com.foodrescue.Backend.entity.Ngo;
import com.foodrescue.Backend.entity.Rating;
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
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class ClaimServiceRatingTest {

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

    private final UUID donorId = UUID.randomUUID();
    private final UUID ngoId = UUID.randomUUID();
    private final UUID claimId = UUID.randomUUID();

    private User donorUser;
    private Claim claim;

    @BeforeEach
    void setUp() {
        claimService = new ClaimService(
                claimRepository,
                listingRepository,
                ngoRepository,
                ratingRepository,
                currentUserService,
                notificationService);

        donorUser = User.builder()
                .id(donorId)
                .email("donor@example.com")
                .role(User.Role.DONOR)
                .fullName("Donor")
                .build();

        Donor donor = Donor.builder()
                .id(donorId)
                .user(donorUser)
                .orgName("Corner Bakery")
                .build();

        Ngo ngo = Ngo.builder()
                .id(ngoId)
                .user(User.builder()
                        .id(ngoId)
                        .email("ngo@example.com")
                        .role(User.Role.NGO)
                        .fullName("NGO")
                        .build())
                .orgName("Helping Hands")
                .build();

        Listing listing = Listing.builder()
                .id(UUID.randomUUID())
                .donor(donor)
                .title("Fresh bread")
                .expiryDate(LocalDateTime.now().plusDays(1))
                .build();

        claim = Claim.builder()
                .id(claimId)
                .listing(listing)
                .ngo(ngo)
                .status(ClaimStatus.COMPLETED)
                .proposedPickupTime(LocalDateTime.now())
                .build();
    }

    @Test
    void completedClaimCanBeRatedOnceByEachParticipant() {
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(claimRepository.findById(claimId)).thenReturn(Optional.of(claim));
        when(ratingRepository.findByClaimIdAndRaterId(claimId, donorId))
                .thenReturn(Optional.empty());

        ClaimResponseDto response = claimService.getClaimById(claimId);

        assertThat(response.getCanRate()).isTrue();
        assertThat(response.getMyRatingScore()).isNull();
    }

    @Test
    void existingRatingDisablesFurtherRatingAndExposesScore() {
        Rating rating = Rating.builder()
                .id(UUID.randomUUID())
                .claim(claim)
                .rater(donorUser)
                .score(4)
                .comment("Good")
                .build();

        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(claimRepository.findById(claimId)).thenReturn(Optional.of(claim));
        when(ratingRepository.findByClaimIdAndRaterId(claimId, donorId))
                .thenReturn(Optional.of(rating));

        ClaimResponseDto response = claimService.getClaimById(claimId);

        assertThat(response.getCanRate()).isFalse();
        assertThat(response.getMyRatingScore()).isEqualTo(4);
        assertThat(response.getMyRatingComment()).isEqualTo("Good");
    }

    @Test
    void pendingClaimCannotBeRated() {
        claim.setStatus(ClaimStatus.PENDING);

        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(claimRepository.findById(claimId)).thenReturn(Optional.of(claim));

        ClaimResponseDto response = claimService.getClaimById(claimId);

        assertThat(response.getCanRate()).isFalse();
        assertThat(response.getMyRatingScore()).isNull();
    }
}
