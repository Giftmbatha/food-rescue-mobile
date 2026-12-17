package com.foodrescue.Backend.service;

import com.foodrescue.Backend.dto.DonorProfileDto;
import com.foodrescue.Backend.dto.DonorStatsDto;
import com.foodrescue.Backend.entity.ClaimStatus;
import com.foodrescue.Backend.entity.Donor;
import com.foodrescue.Backend.entity.ListingStatus;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.repository.ClaimRepository;
import com.foodrescue.Backend.repository.DonorRepository;
import com.foodrescue.Backend.repository.ListingRepository;
import com.foodrescue.Backend.repository.RatingRepository;
import com.foodrescue.Backend.util.Timestamps;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.util.Optional;
import java.util.UUID;

@Service
@RequiredArgsConstructor
@Slf4j
public class DonorService {

    private final DonorRepository donorRepository;
    private final ListingRepository listingRepository;
    private final ClaimRepository claimRepository;
    private final RatingRepository ratingRepository;
    private final CurrentUserService currentUserService;

    /**
     * Create the current donor's profile.
     *
     * The donor profile uses the User ID as its primary key
     * because the Donor entity uses @MapsId.
     */
    @Transactional
    public DonorProfileDto createProfile(DonorProfileDto dto) {

        User currentUser = currentUserService.getCurrentUser();

        if (currentUser.getRole() != User.Role.DONOR) {
            throw new IllegalStateException(
                    "Only users with DONOR role can create a donor profile"
            );
        }

        if (donorRepository.existsById(currentUser.getId())) {
            throw new IllegalStateException(
                    "Donor profile already exists"
            );
        }

        Donor donor = Donor.builder()
                .user(currentUser)
                .orgName(dto.getOrgName())
                .orgType(dto.getOrgType())
                .address(dto.getAddress())
                .latitude(dto.getLatitude())
                .longitude(dto.getLongitude())
                .contactPerson(dto.getContactPerson())
                .phone(dto.getPhone())
                .ratingAvg(0.0)
                .build();

        Donor saved = donorRepository.saveAndFlush(donor);

        log.info(
                "Donor profile created for user: {}",
                currentUser.getId()
        );

        return mapToProfileDto(saved);
    }
    /**
     * Get donor profile by ID.
     * Public profile — no auth required (used in listing detail).
     */
    @Transactional(readOnly = true)
    public DonorProfileDto getProfile(UUID donorId) {
        Donor donor = donorRepository.findById(donorId)
                .orElseThrow(() -> new IllegalArgumentException("Donor not found: " + donorId));
        return mapToProfileDto(donor);
    }

    /**
     * Get current donor's own profile.
     */
    @Transactional(readOnly = true)
    public DonorProfileDto getMyProfile() {
        return findMyProfile()
                .orElseThrow(() -> new IllegalArgumentException("Donor profile not found"));
    }

    /**
     * The current donor's profile if it has been created, or empty when the
     * user is not a donor or has not finished onboarding. Used by the sync
     * snapshot so an incomplete profile does not fail the whole pull.
     */
    @Transactional(readOnly = true)
    public Optional<DonorProfileDto> findMyProfile() {
        User currentUser = currentUserService.getCurrentUser();
        if (currentUser.getRole() != User.Role.DONOR) {
            return Optional.empty();
        }
        return donorRepository.findById(currentUser.getId())
                .map(this::mapToProfileDto);
    }

    /**
     * Update donor profile.
     * Only the donor themselves can update.
     */
    @Transactional
    public DonorProfileDto updateProfile(UUID donorId, DonorProfileDto dto) {
        User currentUser = currentUserService.getCurrentUser();

        if (currentUser.getRole() != User.Role.DONOR || !currentUser.getId().equals(donorId)) {
            throw new IllegalStateException("You can only update your own profile");
        }

        Donor donor = donorRepository.findById(donorId)
                .orElseThrow(() -> new IllegalArgumentException("Donor not found: " + donorId));

        // Update fields
        donor.setOrgName(dto.getOrgName());
        donor.setOrgType(dto.getOrgType());
        donor.setAddress(dto.getAddress());
        donor.setLatitude(dto.getLatitude());
        donor.setLongitude(dto.getLongitude());
        donor.setContactPerson(dto.getContactPerson());
        donor.setPhone(dto.getPhone());

        Donor saved = donorRepository.saveAndFlush(donor);
        log.info("Donor profile updated: {}", donorId);

        return mapToProfileDto(saved);
    }

    /**
     * Get donor impact statistics.
     * Aggregates across listings and claims.
     */
    @Transactional(readOnly = true)
    public DonorStatsDto getStats(UUID donorId) {
        Donor donor = donorRepository.findById(donorId)
                .orElseThrow(() -> new IllegalArgumentException("Donor not found: " + donorId));

        long totalListings = listingRepository.countByDonorId(donorId);
        long activeListings = listingRepository.countByDonorIdAndStatus(donorId, ListingStatus.AVAILABLE);
        long completedClaims = claimRepository.countByListingDonorIdAndStatus(donorId, ClaimStatus.COMPLETED);

        // Sum of quantity_kg from completed claims
        Double totalKg = listingRepository.sumQuantityKgByDonorIdAndCompletedClaims(donorId);

        return DonorStatsDto.builder()
                .donorId(donorId)
                .orgName(donor.getOrgName())
                .totalListings((int) totalListings)
                .activeListings((int) activeListings)
                .completedClaims((int) completedClaims)
                .totalKgDonated(totalKg != null ? totalKg : 0.0)
                .averageRating(donor.getRatingAvg())
                .ratingCount((int) ratingRepository.countByRateeId(donorId))
                .build();
    }

    private DonorProfileDto mapToProfileDto(Donor donor) {
        return DonorProfileDto.builder()
                .id(donor.getId())
                .userId(donor.getUser().getId())
                .orgName(donor.getOrgName())
                .orgType(donor.getOrgType())
                .address(donor.getAddress())
                .latitude(donor.getLatitude())
                .longitude(donor.getLongitude())
                .contactPerson(donor.getContactPerson())
                .phone(donor.getPhone())
                .ratingAvg(donor.getRatingAvg())
                .updatedAt(Timestamps.toMicros(donor.getUpdatedAt()))
                .build();
    }
}