package com.foodrescue.Backend.service;

import com.foodrescue.Backend.dto.RatingRequestDto;
import com.foodrescue.Backend.dto.RatingResponseDto;
import com.foodrescue.Backend.entity.Claim;
import com.foodrescue.Backend.entity.ClaimStatus;
import com.foodrescue.Backend.entity.Donor;
import com.foodrescue.Backend.entity.Listing;
import com.foodrescue.Backend.entity.Ngo;
import com.foodrescue.Backend.entity.Rating;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.repository.ClaimRepository;
import com.foodrescue.Backend.repository.DonorRepository;
import com.foodrescue.Backend.repository.NgoRepository;
import com.foodrescue.Backend.repository.RatingRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.PageRequest;

import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.assertj.core.api.Assertions.assertThatThrownBy;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class RatingServiceTest {

    @Mock
    private RatingRepository ratingRepository;
    @Mock
    private ClaimRepository claimRepository;
    @Mock
    private DonorRepository donorRepository;
    @Mock
    private NgoRepository ngoRepository;
    @Mock
    private CurrentUserService currentUserService;

    private RatingService ratingService;

    private final UUID donorId = UUID.randomUUID();
    private final UUID ngoId = UUID.randomUUID();
    private final UUID claimId = UUID.randomUUID();

    private User donorUser;
    private User ngoUser;
    private Donor donor;
    private Ngo ngo;
    private Claim claim;

    @BeforeEach
    void setUp() {
        ratingService = new RatingService(
                ratingRepository,
                claimRepository,
                donorRepository,
                ngoRepository,
                currentUserService);

        donorUser = user(donorId, User.Role.DONOR, "donor@example.com");
        ngoUser = user(ngoId, User.Role.NGO, "ngo@example.com");

        donor = Donor.builder()
                .id(donorId)
                .user(donorUser)
                .orgName("Corner Bakery")
                .build();

        ngo = Ngo.builder()
                .id(ngoId)
                .user(ngoUser)
                .orgName("Helping Hands")
                .build();

        Listing listing = Listing.builder()
                .id(UUID.randomUUID())
                .donor(donor)
                .title("Fresh bread")
                .build();

        claim = Claim.builder()
                .id(claimId)
                .listing(listing)
                .ngo(ngo)
                .status(ClaimStatus.COMPLETED)
                .build();
    }

    private User user(UUID id, User.Role role, String email) {
        return User.builder()
                .id(id)
                .email(email)
                .role(role)
                .fullName(role.name())
                .build();
    }

    private RatingRequestDto request(int score, String comment) {
        return RatingRequestDto.builder()
                .claimId(claimId)
                .score(score)
                .comment(comment)
                .build();
    }

    private void stubSaveAssignsId() {
        when(ratingRepository.save(any(Rating.class))).thenAnswer(invocation -> {
            Rating saved = invocation.getArgument(0);
            saved.setId(UUID.randomUUID());
            return saved;
        });
    }

    @Test
    void donorRatingNgoStoresRatingAndUpdatesNgoAverage() {
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(claimRepository.findById(claimId)).thenReturn(Optional.of(claim));
        when(ratingRepository.existsByClaimIdAndRaterId(claimId, donorId)).thenReturn(false);
        stubSaveAssignsId();
        when(ratingRepository.averageScoreByRateeId(ngoId)).thenReturn(5.0);
        when(ngoRepository.findById(ngoId)).thenReturn(Optional.of(ngo));

        RatingResponseDto response = ratingService.rateClaim(request(5, "  Smooth pickup  "));

        assertThat(response.getClaimId()).isEqualTo(claimId);
        assertThat(response.getRaterId()).isEqualTo(donorId);
        assertThat(response.getRateeId()).isEqualTo(ngoId);
        assertThat(response.getScore()).isEqualTo(5);
        assertThat(response.getComment()).isEqualTo("Smooth pickup");

        assertThat(ngo.getRatingAvg()).isEqualTo(5.0);
        verify(ngoRepository).save(ngo);
    }

    @Test
    void ngoRatingDonorUpdatesDonorAverage() {
        when(currentUserService.getCurrentUser()).thenReturn(ngoUser);
        when(claimRepository.findById(claimId)).thenReturn(Optional.of(claim));
        when(ratingRepository.existsByClaimIdAndRaterId(claimId, ngoId)).thenReturn(false);
        stubSaveAssignsId();
        when(ratingRepository.averageScoreByRateeId(donorId)).thenReturn(4.0);
        when(donorRepository.findById(donorId)).thenReturn(Optional.of(donor));

        RatingResponseDto response = ratingService.rateClaim(request(4, null));

        assertThat(response.getRateeId()).isEqualTo(donorId);
        assertThat(donor.getRatingAvg()).isEqualTo(4.0);
        verify(donorRepository).save(donor);
    }

    @Test
    void blankCommentIsStoredAsNull() {
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(claimRepository.findById(claimId)).thenReturn(Optional.of(claim));
        when(ratingRepository.existsByClaimIdAndRaterId(claimId, donorId)).thenReturn(false);
        stubSaveAssignsId();
        when(ratingRepository.averageScoreByRateeId(ngoId)).thenReturn(5.0);
        when(ngoRepository.findById(ngoId)).thenReturn(Optional.of(ngo));

        RatingResponseDto response = ratingService.rateClaim(request(5, "   "));

        assertThat(response.getComment()).isNull();
    }

    @Test
    void rejectsClaimThatIsNotCompleted() {
        claim.setStatus(ClaimStatus.APPROVED);
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(claimRepository.findById(claimId)).thenReturn(Optional.of(claim));

        assertThatThrownBy(() -> ratingService.rateClaim(request(5, null)))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("completed");

        verify(ratingRepository, never()).save(any());
    }

    @Test
    void rejectsOutsiderOfTheClaim() {
        User outsider = user(UUID.randomUUID(), User.Role.NGO, "outsider@example.com");
        when(currentUserService.getCurrentUser()).thenReturn(outsider);
        when(claimRepository.findById(claimId)).thenReturn(Optional.of(claim));

        assertThatThrownBy(() -> ratingService.rateClaim(request(5, null)))
                .isInstanceOf(IllegalStateException.class)
                .hasMessageContaining("participants");

        verify(ratingRepository, never()).save(any());
    }

    @Test
    void rejectsSecondRatingForTheSameClaim() {
        when(currentUserService.getCurrentUser()).thenReturn(donorUser);
        when(claimRepository.findById(claimId)).thenReturn(Optional.of(claim));
        when(ratingRepository.existsByClaimIdAndRaterId(claimId, donorId)).thenReturn(true);

        assertThatThrownBy(() -> ratingService.rateClaim(request(3, null)))
                .isInstanceOf(IllegalArgumentException.class)
                .hasMessageContaining("already rated");

        verify(ratingRepository, never()).save(any());
    }

    @Test
    void listsRatingsReceivedByAUser() {
        Rating rating = Rating.builder()
                .id(UUID.randomUUID())
                .claim(claim)
                .rater(donorUser)
                .ratee(ngoUser)
                .score(5)
                .comment("Great")
                .build();

        PageRequest pageable = PageRequest.of(0, 20);
        when(ratingRepository.findByRateeId(ngoId, pageable))
                .thenReturn(new PageImpl<>(List.of(rating), pageable, 1));

        Page<RatingResponseDto> result = ratingService.getRatingsForUser(ngoId, pageable);

        assertThat(result.getContent()).hasSize(1);
        assertThat(result.getContent().getFirst().getScore()).isEqualTo(5);
    }
}
