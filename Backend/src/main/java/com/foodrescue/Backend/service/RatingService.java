package com.foodrescue.Backend.service;

import com.foodrescue.Backend.dto.RatingRequestDto;
import com.foodrescue.Backend.dto.RatingResponseDto;
import com.foodrescue.Backend.entity.Claim;
import com.foodrescue.Backend.entity.ClaimStatus;
import com.foodrescue.Backend.entity.Rating;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.repository.ClaimRepository;
import com.foodrescue.Backend.repository.DonorRepository;
import com.foodrescue.Backend.repository.NgoRepository;
import com.foodrescue.Backend.repository.RatingRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.UUID;

@Service
@RequiredArgsConstructor
@Slf4j
public class RatingService {

    private final RatingRepository ratingRepository;
    private final ClaimRepository claimRepository;
    private final DonorRepository donorRepository;
    private final NgoRepository ngoRepository;
    private final CurrentUserService currentUserService;

    /**
     * Rate the other party of a completed claim.
     *
     * A claim is the proof of a real handover, so ratings are only allowed
     * between its two participants. Each person can rate a claim once.
     */
    @Transactional
    public RatingResponseDto rateClaim(RatingRequestDto dto) {
        User rater = currentUserService.getCurrentUser();

        Claim claim = claimRepository.findById(dto.getClaimId())
                .orElseThrow(() -> new IllegalArgumentException(
                        "Claim not found: " + dto.getClaimId()));

        if (claim.getStatus() != ClaimStatus.COMPLETED) {
            throw new IllegalStateException("Only completed claims can be rated");
        }

        UUID donorId = claim.getListing().getDonor().getId();
        UUID ngoId = claim.getNgo().getId();

        User ratee;
        if (rater.getId().equals(donorId)) {
            ratee = claim.getNgo().getUser();
        } else if (rater.getId().equals(ngoId)) {
            ratee = claim.getListing().getDonor().getUser();
        } else {
            throw new IllegalStateException("Only claim participants can rate each other");
        }

        if (ratingRepository.existsByClaimIdAndRaterId(claim.getId(), rater.getId())) {
            throw new IllegalArgumentException("You have already rated this claim");
        }

        Rating rating = Rating.builder()
                .claim(claim)
                .rater(rater)
                .ratee(ratee)
                .score(dto.getScore())
                .comment(normalizeComment(dto.getComment()))
                .build();

        Rating saved = ratingRepository.save(rating);

        refreshRateeAverage(ratee);

        log.info("Claim {} rated {} by user {}", claim.getId(), dto.getScore(), rater.getId());

        return mapToResponseDto(saved);
    }

    /**
     * Ratings received by a user, newest first.
     *
     * Donor and NGO profile ids share the user id, so this doubles as the
     * public reputation feed for either profile type.
     */
    @Transactional(readOnly = true)
    public Page<RatingResponseDto> getRatingsForUser(UUID userId, Pageable pageable) {
        return ratingRepository.findByRateeId(userId, pageable)
                .map(this::mapToResponseDto);
    }

    /**
     * Keep the denormalised ratingAvg on the receiving profile in sync.
     *
     * The average is recomputed from the ratings table so it cannot drift if
     * a score is ever corrected, and rounded to two decimals for display.
     */
    private void refreshRateeAverage(User ratee) {
        Double average = ratingRepository.averageScoreByRateeId(ratee.getId());
        double rounded = average == null ? 0.0 : Math.round(average * 100.0) / 100.0;

        if (ratee.getRole() == User.Role.DONOR) {
            donorRepository.findById(ratee.getId()).ifPresent(donor -> {
                donor.setRatingAvg(rounded);
                donorRepository.save(donor);
            });
        } else if (ratee.getRole() == User.Role.NGO) {
            ngoRepository.findById(ratee.getId()).ifPresent(ngo -> {
                ngo.setRatingAvg(rounded);
                ngoRepository.save(ngo);
            });
        }
    }

    private String normalizeComment(String comment) {
        if (comment == null) {
            return null;
        }

        String trimmed = comment.trim();
        return trimmed.isEmpty() ? null : trimmed;
    }

    private RatingResponseDto mapToResponseDto(Rating rating) {
        return RatingResponseDto.builder()
                .id(rating.getId())
                .claimId(rating.getClaim().getId())
                .raterId(rating.getRater().getId())
                .rateeId(rating.getRatee().getId())
                .score(rating.getScore())
                .comment(rating.getComment())
                .createdAt(rating.getCreatedAt())
                .build();
    }
}
