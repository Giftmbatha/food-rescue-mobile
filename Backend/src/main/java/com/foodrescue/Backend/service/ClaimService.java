package com.foodrescue.Backend.service;


import com.foodrescue.Backend.dto.ClaimRequestDto;
import com.foodrescue.Backend.dto.ClaimResponseDto;
import com.foodrescue.Backend.repository.ClaimRepository;
import com.foodrescue.Backend.repository.ListingRepository;
import com.foodrescue.Backend.repository.NgoRepository;
import com.foodrescue.Backend.repository.RatingRepository;
import com.foodrescue.Backend.util.Timestamps;
import com.foodrescue.Backend.entity.*;
import org.springframework.transaction.annotation.Transactional;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Service;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Map;
import java.util.UUID;
import java.util.stream.Collectors;

@Service
@RequiredArgsConstructor
@Slf4j
public class ClaimService {

    private final ClaimRepository claimRepository;
    private final ListingRepository listingRepository;
    private final NgoRepository ngoRepository;
    private final RatingRepository ratingRepository;
    private final CurrentUserService currentUserService;
    private final NotificationService notificationService;

    // NGO creates a claim on available listing
    @Transactional
    public ClaimResponseDto createClaim(ClaimRequestDto dto) {
        User currentUser = currentUserService.getCurrentUser();

        // validate if user is an NGO
        if (currentUser.getRole() != User.Role.NGO) {
            throw new IllegalStateException("Only NGOs can create claims");
        }

        Ngo ngo = ngoRepository.findById(currentUser.getId()).orElseThrow(() -> new IllegalArgumentException("NGO profile not found"));

        // Validate if listing exists and is AVAILABLE
        Listing listing = listingRepository.findById(dto.getListingId())
                .orElseThrow(() -> new IllegalArgumentException("Listing not found:" + dto.getListingId()));

        if (isPastExpiry(listing)) {
            // Hide it immediately even if the scheduled sweep has not run yet.
            if (listing.getStatus() == ListingStatus.AVAILABLE || listing.getStatus() == ListingStatus.CLAIMED) {
                listing.setStatus(ListingStatus.EXPIRED);
                listingRepository.save(listing);
            }
            throw new IllegalStateException("Listing has expired");
        }

        if (listing.getStatus() != ListingStatus.AVAILABLE) {
            throw new IllegalStateException("Listing is not available for claiming");
        }

        // Validate if NGO already has pending claim on this listing
        Long existingClaims = claimRepository.countByListingIdAndStatus(
                listing.getId(), ClaimStatus.PENDING);
        if (existingClaims > 0 && !listing.getAllowPartialClaims()) {
            throw new IllegalStateException("This listing already has a pending claim");
        }

        Claim claim = Claim.builder()
                .listing(listing)
                .ngo(ngo)
                .status(ClaimStatus.PENDING)
                .proposedPickupTime(dto.getProposedPickupTime())
                .message(dto.getMessage())
                .donorNotified(false)
                .build();
        Claim saved = claimRepository.saveAndFlush(claim);

        // Update listing status if not allowing partial claims
        if (!listing.getAllowPartialClaims()) {
            listing.setStatus(ListingStatus.CLAIMED);
            listingRepository.save(listing);
        }

        // Notify donor that NGO claimed their listing
        notificationService.createNotification(
                listing.getDonor().getUser(),  // Assuming Donor has getUser()
                NotificationType.CLAIM_RECEIVED,
                "New claim on your listing",
                ngo.getOrgName() + " wants to pick up: " + listing.getTitle(),
                Map.of(
                        "claimId", saved.getId().toString(),
                        "listingId", listing.getId().toString(),
                        "screen", "claim_detail"
                )
        );

        log.info("Claim created: {} on listing {}", saved.getId(), listing.getId());
        return mapToResponseDto(saved, currentUser);

    }

    // NGO approves a pending claim
    @Transactional
    public ClaimResponseDto approveClaim(UUID claimId, String donorResponse) {
        User currentUser = currentUserService.getCurrentUser();

        if (currentUser.getRole() != User.Role.DONOR) {
            throw new IllegalStateException("Only donors can approve claims");
        }

        Claim claim = claimRepository.findById(claimId)
                .orElseThrow(() -> new IllegalArgumentException("Claim not found: " + claimId));

        // Validate if this claim is for donor's listing
        if (!claim.getListing().getDonor().getId().equals(currentUser.getId())) {
            throw new IllegalStateException("You can only approve claims for your own listings");
        }

        if (isPastExpiry(claim.getListing())) {
            throw new IllegalStateException("Listing has expired");
        }

        claim.approve(donorResponse);
        Claim saved = claimRepository.saveAndFlush(claim);

        // Notify NGO that donor approved
        notificationService.createNotification(
                claim.getNgo().getUser(),
                NotificationType.CLAIM_APPROVED,
                "Claim approved!",
                claim.getListing().getDonor().getOrgName() + " approved your pickup request",
                Map.of(
                        "claimId", saved.getId().toString(),
                        "listingId", claim.getListing().getId().toString(),
                        "screen", "claim_detail"
                )
        );

        log.info("Claim approved: {}", claimId);

        return mapToResponseDto(saved, currentUser);
    }

    // Donor rejects pending claim.
    @Transactional
    public ClaimResponseDto rejectClaim(UUID claimId, String donorResponse) {
        User currentUser = currentUserService.getCurrentUser();

        if (currentUser.getRole() != User.Role.DONOR) {
            throw new IllegalStateException("Only Donors can reject claims");
        }

        Claim claim = claimRepository.findById(claimId)
                .orElseThrow(() -> new IllegalArgumentException("Claim not found: " + claimId));

        if (!claim.getListing().getDonor().getId().equals(currentUser.getId())) {
            throw new IllegalStateException("You can only reject claims for your own listings");
        }

        claim.reject(donorResponse);

        // Revert listing to AVAILABLE if no other pending claims
        Listing listing = claim.getListing();
        Long pendingCount = claimRepository.countByListingIdAndStatus(listing.getId(), ClaimStatus.PENDING);
        if (pendingCount == 0) {
            listing.setStatus(ListingStatus.AVAILABLE);
            listingRepository.save(listing);
        }

        Claim saved = claimRepository.saveAndFlush(claim);

        notificationService.createNotification(
                claim.getNgo().getUser(),
                NotificationType.CLAIM_REJECTED,
                "Claim declined",
                "Your request for " + claim.getListing().getTitle() + " was declined",
                Map.of(
                        "claimId", saved.getId().toString(),
                        "listingId", claim.getListing().getId().toString(),
                        "screen", "listings"
                )
        );

        log.info("Claim rejected: {}", claimId);

        return mapToResponseDto(saved, currentUser);
    }

    // Mark claim as completed (pickup done)
    @Transactional
    public ClaimResponseDto completeClaim(UUID claimId) {
        User currentUser = currentUserService.getCurrentUser();

        Claim claim = claimRepository.findById(claimId)
                .orElseThrow(() -> new IllegalArgumentException("Claim not found: " + claimId));

        // Either donor or NGO can mark complete
        boolean isDonor = currentUser.getRole() == User.Role.DONOR
                && claim.getListing().getDonor().getId().equals(currentUser.getId());
        boolean isNgo = currentUser.getRole() == User.Role.NGO
                && claim.getNgo().getId().equals(currentUser.getId());

        if (!isDonor && !isNgo) {
            throw new IllegalStateException("Only involved parties can complete a claim");
        }

        claim.complete();
        Claim saved = claimRepository.saveAndFlush(claim);

        // Update listing status
        Listing listing = claim.getListing();
        listing.setStatus(ListingStatus.COMPLETED);
        listingRepository.save(listing);

        // Notify both parties? Or just NGO? Let's notify NGO.
        notificationService.createNotification(
                claim.getNgo().getUser(),
                NotificationType.SYSTEM_MESSAGE, // Or create CLAIM_COMPLETED type
                "Pickup completed",
                "Thank you for rescuing food!",
                Map.of(
                        "claimId", saved.getId().toString(),
                        "screen", "impact_stats"
                )
        );

        log.info("Claim completed: {}", claimId);

        return mapToResponseDto(saved, currentUser);
    }

    // Get claims for current user (NGO sees their claims, dono sees claims on their listings
    @Transactional(readOnly = true)
    public Page<ClaimResponseDto> getMyClaims(Pageable pageable) {
        User currentUser = currentUserService.getCurrentUser();

        Page<Claim> claims;
        if (currentUser.getRole() == User.Role.NGO) {
            claims = claimRepository.findByNgoId(currentUser.getId(), pageable);
        } else {
            claims = claimRepository.findByListingDonorId(currentUser.getId(), pageable);
        }

        // Load this viewer's ratings for the whole page in one query instead of
        // one exists-check per completed claim.
        List<UUID> completedIds = claims.stream()
                .filter(claim -> claim.getStatus() == ClaimStatus.COMPLETED)
                .map(Claim::getId)
                .toList();

        Map<UUID, Rating> ratingsByClaimId = completedIds.isEmpty()
                ? Map.of()
                : ratingRepository
                        .findByRaterIdAndClaimIdIn(currentUser.getId(), completedIds)
                        .stream()
                        .collect(Collectors.toMap(
                                rating -> rating.getClaim().getId(),
                                rating -> rating
                        ));

        return claims.map(claim -> mapToResponseDto(
                claim,
                currentUser,
                ratingsByClaimId.get(claim.getId())
        ));
    }

    // NGO cancels their own pending claim
    @Transactional
    public ClaimResponseDto cancelClaim(UUID claimId) {
        User currentUser = currentUserService.getCurrentUser();

        if (currentUser.getRole() != User.Role.NGO) {
            throw new IllegalStateException("Only NGOs can cancel claims");
        }

        Claim claim = claimRepository.findById(claimId)
                .orElseThrow(() -> new IllegalArgumentException("Claim not found: " + claimId));

        if (!claim.getNgo().getId().equals(currentUser.getId())) {
            throw new IllegalStateException("You can only cancel your own claims");
        }

        // Delegate state transition to entity (encapsulation)
        claim.cancel();

        Claim saved = claimRepository.saveAndFlush(claim);

        // Check if listing should revert to AVAILABLE
        Listing listing = claim.getListing();
        Long pendingCount = claimRepository.countByListingIdAndStatus(
                listing.getId(), ClaimStatus.PENDING);

        if (pendingCount == 0 && listing.getStatus() == ListingStatus.CLAIMED) {
            listing.setStatus(ListingStatus.AVAILABLE);
            listingRepository.save(listing);
            log.info("Listing {} reverted to AVAILABLE after claim cancellation", listing.getId());
        }

        log.info("Claim cancelled: {}", claimId);

        return mapToResponseDto(saved, currentUser);
    }

    /**
     * Get a single claim by ID with authorization check.
     *
     * Why service-layer auth? Controllers should be thin. Security rules
     * belong in the domain layer where they're tested and reusable.
     */
    @Transactional(readOnly = true)
    public ClaimResponseDto getClaimById(UUID claimId) {
        User currentUser = currentUserService.getCurrentUser();

        Claim claim = claimRepository.findById(claimId)
                .orElseThrow(() -> new IllegalArgumentException("Claim not found: " + claimId));

        boolean authorized = switch (currentUser.getRole()) {
            case NGO -> claim.getNgo().getId().equals(currentUser.getId());
            case DONOR -> claim.getListing().getDonor().getId().equals(currentUser.getId());
            case ADMIN -> true;
        };

        if (!authorized) {
            throw new IllegalStateException("You do not have access to this claim");
        }

        Rating myRating = claim.getStatus() == ClaimStatus.COMPLETED
                ? ratingRepository.findByClaimIdAndRaterId(claim.getId(), currentUser.getId())
                        .orElse(null)
                : null;

        return mapToResponseDto(claim, currentUser, myRating);
    }

    private boolean isPastExpiry(Listing listing) {
        return listing.getExpiryDate() != null
                && !listing.getExpiryDate().isAfter(LocalDateTime.now());
    }

    /**
     * Map a claim for a viewer, resolving their rating lazily.
     *
     * Single-claim responses (create, approve, complete, detail) use this.
     * Paginated responses pass the rating they already loaded.
     */
    private ClaimResponseDto mapToResponseDto(Claim claim, User viewer) {
        Rating myRating = claim.getStatus() == ClaimStatus.COMPLETED
                ? ratingRepository.findByClaimIdAndRaterId(claim.getId(), viewer.getId())
                        .orElse(null)
                : null;

        return mapToResponseDto(claim, viewer, myRating);
    }

    private ClaimResponseDto mapToResponseDto(
            Claim claim,
            User viewer,
            Rating myRating) {

        var listing = claim.getListing();
        var ngo = claim.getNgo();
        var donor = listing.getDonor();

        boolean isParticipant = switch (viewer.getRole()) {
            case DONOR -> donor.getId().equals(viewer.getId());
            case NGO -> ngo.getId().equals(viewer.getId());
            case ADMIN -> false;
        };

        boolean canRate = isParticipant
                && claim.getStatus() == ClaimStatus.COMPLETED
                && myRating == null;

        return ClaimResponseDto.builder()
                // Claim
                .id(claim.getId())
                .listingId(listing.getId())
                .status(claim.getStatus())
                .proposedPickupTime(claim.getProposedPickupTime())
                .message(claim.getMessage())
                .donorResponse(claim.getDonorResponse())
                .completedAt(claim.getCompletedAt())
                .createdAt(claim.getCreatedAt())
                .updatedAt(Timestamps.toMicros(claim.getUpdatedAt()))

                // NGO
                .ngoId(ngo.getId())
                .ngoOrgName(ngo.getOrgName())

                // Donor
                .donorId(donor.getId())
                .donorOrgName(donor.getOrgName())
                .donorOrgType(
                        donor.getOrgType() != null
                                ? donor.getOrgType().name()
                                : null
                )

                // Listing
                .listingTitle(listing.getTitle())
                .category(
                        listing.getCategory() != null
                                ? listing.getCategory().name()
                                : null
                )
                .quantityKg(listing.getQuantityKg())
                .expiryDate(listing.getExpiryDate().toLocalDate())
                .pickupAddress(listing.getPickupAddress())
                .pickupLatitude(listing.getPickupLatitude())
                .pickupLongitude(listing.getPickupLongitude())
                .pickupWindow(listing.getPickupWindow())
                .pickupNotes(listing.getPickupNotes())
                .allowPartialClaims(listing.getAllowPartialClaims())

                // Rating
                .canRate(canRate)
                .myRatingScore(myRating != null ? myRating.getScore() : null)
                .myRatingComment(myRating != null ? myRating.getComment() : null)

                .build();
    }
}
