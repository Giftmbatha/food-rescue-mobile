package com.foodrescue.Backend.service;

import com.foodrescue.Backend.dto.ListingRequestDto;
import com.foodrescue.Backend.dto.ListingResponseDto;
import com.foodrescue.Backend.entity.Donor;
import com.foodrescue.Backend.entity.Listing;
import com.foodrescue.Backend.entity.ListingStatus;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.repository.DonorRepository;
import com.foodrescue.Backend.repository.ListingRepository;
import com.foodrescue.Backend.entity.FoodCategory;
import com.foodrescue.Backend.exception.PreconditionRequiredException;
import com.foodrescue.Backend.exception.StaleWriteException;
import com.foodrescue.Backend.service.storage.ImageObjectKeys;
import com.foodrescue.Backend.util.Timestamps;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.List;
import java.util.UUID;

// Service for food listing operations.
@Service
@RequiredArgsConstructor
@Slf4j
public class ListingService {

    private final ListingRepository listingRepository;
    private final DonorRepository donorRepository;
    private final CurrentUserService currentUserService;
    private final ListingImageService listingImageService;
    private final NotificationService notificationService;

    /**
     * Create a new food listing.
     *
     * Validates donor exists, maps DTO to entity, persists.
     *
     * param donorId the authenticated donor creating the listing
     * param dto listing data from client
     * return created listing as response DTO
     */
    @Transactional
    public ListingResponseDto createListing(ListingRequestDto dto) {
        User currentUser = currentUserService.getCurrentUser();

        if (currentUser.getRole() != User.Role.DONOR) {
            throw new IllegalStateException("Only donors can create listings");
        }

        Donor donor = donorRepository.findById(currentUser.getId())
                .orElseThrow(() -> new IllegalArgumentException("Donor profile not found: "));

        // Refuse object keys uploaded by another user.
        requireOwnedImageKeys(dto.getImageObjectKeys(), currentUser.getId());

        Listing listing = Listing.builder()
                .donor(donor)
                .title(dto.getTitle().trim())
                .description(dto.getDescription() != null ? dto.getDescription().trim() : null)
                .category(dto.getCategory())
                .quantityKg(dto.getQuantityKg())
                .expiryDate(dto.getExpiryDate())
                .pickupAddress(dto.getPickupAddress().trim())
                .pickupLatitude(dto.getPickupLatitude())
                .pickupLongitude(dto.getPickupLongitude())
                .pickupWindow(dto.getPickupWindow().trim())
                .pickupNotes(dto.getPickupNotes() != null ? dto.getPickupNotes().trim() : null)
                .allowPartialClaims(dto.getAllowPartialClaims())
                .status(ListingStatus.AVAILABLE)
                .build();

        Listing saved = listingRepository.saveAndFlush(listing);

        // Attach images if provided
        listingImageService.attachImages(saved, dto.getImageObjectKeys(), dto.getImageCaptions());

        // Notify nearby NGOs
        //notificationService.notifyNearbyNgos(saved);
        log.info("Listing created: {}, by donor {}", saved.getId(), saved.getTitle());

        return mapToResponseDto(saved, 15); // 15 min URL expiry
    }

    // Get single listing by ID.
    @Transactional(readOnly = true)
    public ListingResponseDto getListingById(UUID id) {
        Listing listing = listingRepository.findById(id)
                .orElseThrow(() -> new IllegalArgumentException("Listing not found: " + id));
        return mapToResponseDto(listing, 15);
    }

    // Get all listings that belong to the authenticated donor.
    @Transactional(readOnly = true)
    public Page<ListingResponseDto> getMyListings(Pageable pageable) {
        User currentUser = currentUserService.getCurrentUser();

        if (currentUser.getRole() != User.Role.DONOR) {
            throw new IllegalStateException("Only donors have their own listings");
        }

        return listingRepository.findByDonorId(currentUser.getId(), pageable)
                .map(l -> mapToResponseDto(l, 15));
    }

    // Get all available, non-expired listings
    @Transactional(readOnly = true)
    public Page<ListingResponseDto> getActiveListings(Pageable pageable) {
        return listingRepository
                .findByStatusAndExpiryDateAfter(ListingStatus.AVAILABLE, LocalDateTime.now(), pageable)
                .map(l -> mapToResponseDto(l, 15));
    }

    // Search listings with optional category filter.
    // AVAILABLE searches hide food whose expiry date has passed.
    @Transactional(readOnly = true)
    public Page<ListingResponseDto> searchListings(ListingStatus status, FoodCategory category, Pageable pageable) {
        Page<Listing> listings;
        LocalDateTime now = LocalDateTime.now();

        if (status == ListingStatus.AVAILABLE) {
            listings = category != null
                    ? listingRepository.findByStatusAndCategoryAndExpiryDateAfter(status, category, now, pageable)
                    : listingRepository.findByStatusAndExpiryDateAfter(status, now, pageable);
        } else if (category != null && status != null) {
            listings = listingRepository.findByStatusAndCategory(status, category, pageable);
        } else if (status != null) {
            listings = listingRepository.findByStatus(status, pageable);
        } else {
            listings = listingRepository.findAll(pageable);
        }

        return listings.map(l -> mapToResponseDto(l, 15));
    }

    // Find available listings near a location. Excludes expired food in SQL.
    @Transactional(readOnly = true)
    public Page<ListingResponseDto> findNearby(Double latitude, Double longitude, Double distanceInMeters,
                                               Pageable pageable, int urlExpiryMinutes) {
        Page<Listing> listings = listingRepository.findNearbyAvailable(
                latitude, longitude, distanceInMeters, pageable);
        return listings.map(l -> mapToResponseDto(l, urlExpiryMinutes));
    }

    // Update listing
    @Transactional
    public ListingResponseDto updateListing(UUID listingId, ListingRequestDto dto) {
        User currentUser = currentUserService.getCurrentUser();

        Listing listing = listingRepository.findById(listingId)
                .orElseThrow(() -> new IllegalArgumentException("Listing not found: " + listingId));

        if (currentUser.getRole() != User.Role.DONOR ||
                !listing.getDonor().getId().equals(currentUser.getId())) {
            throw new IllegalStateException("You can only update your own listings");
        }

        requireExpectedUpdatedAt(dto.getExpectedUpdatedAt());
        if (!Timestamps.sameInstant(dto.getExpectedUpdatedAt(), listing.getUpdatedAt())) {
            throw new StaleWriteException(
                    "Listing was modified since you last synced it. Refresh and retry with the current updatedAt.",
                    mapToResponseDto(listing, 15));
        }

        requireOwnedImageKeys(dto.getImageObjectKeys(), currentUser.getId());

        // Update fields
        listing.setTitle(dto.getTitle());
        listing.setDescription(dto.getDescription());
        listing.setCategory(dto.getCategory());
        listing.setQuantityKg(dto.getQuantityKg());
        listing.setExpiryDate(dto.getExpiryDate());
        listing.setPickupAddress(dto.getPickupAddress());
        listing.setPickupLongitude(dto.getPickupLongitude());
        listing.setPickupLatitude(dto.getPickupLatitude());
        listing.setPickupWindow(dto.getPickupWindow());
        listing.setPickupNotes(dto.getPickupNotes());
        listing.setAllowPartialClaims(dto.getAllowPartialClaims());
        // Advance the version token even when only images change or the
        // scalar fields match, so concurrent offline edits still conflict.
        listing.setUpdatedAt(LocalDateTime.now());

        Listing saved = listingRepository.saveAndFlush(listing);

        // Replace images if new ones provided
        if (dto.getImageObjectKeys() != null && !dto.getImageObjectKeys().isEmpty()) {
            listingImageService.replaceImages(saved, dto.getImageObjectKeys(), dto.getImageCaptions());
        }

        return mapToResponseDto(saved, 15);
    }

    // Update listing status. Validates transition is allowed.
    @Transactional
    public ListingResponseDto updateStatus(UUID listingId, ListingStatus newStatus) {
        Listing listing = listingRepository.findById(listingId)
                .orElseThrow(() -> new IllegalArgumentException("Listing not found: " + listingId));

        // Validate state transition
        if (listing.getStatus() == ListingStatus.COMPLETED || listing.getStatus() == ListingStatus.EXPIRED) {
            throw new IllegalStateException("Cannot change status of a " + listing.getStatus() + " listing");
        }

        listing.setStatus(newStatus);
        Listing updated = listingRepository.saveAndFlush(listing);

        log.info("Listing {} status changed to {}", listingId, newStatus);
        return mapToResponseDto(updated, 15);
    }

    // Delete Listing
    @Transactional
    public void deleteListing(UUID listingId, LocalDateTime expectedUpdatedAt) {
        User currentUser = currentUserService.getCurrentUser();

        Listing listing = listingRepository.findById(listingId)
                .orElseThrow(() -> new IllegalArgumentException("Listing not found: " + listingId));

        if (currentUser.getRole() != User.Role.DONOR ||
                !listing.getDonor().getId().equals(currentUser.getId())) {
            throw new IllegalStateException("You can only delete your own listings");
        }

        requireExpectedUpdatedAt(expectedUpdatedAt);
        if (!Timestamps.sameInstant(expectedUpdatedAt, listing.getUpdatedAt())) {
            throw new StaleWriteException(
                    "Listing was modified since you last synced it. Refresh and retry with the current updatedAt.",
                    mapToResponseDto(listing, 15));
        }

        // Soft delete - set status instead of removing
        listing.setStatus(ListingStatus.EXPIRED);
        listingRepository.saveAndFlush(listing);

        log.info("Listing soft-deleted: {}", listingId);
    }

    private void requireExpectedUpdatedAt(LocalDateTime expectedUpdatedAt) {
        if (expectedUpdatedAt == null) {
            throw new PreconditionRequiredException(
                    "expectedUpdatedAt is required so stale listing edits can be rejected");
        }
    }

    private void requireOwnedImageKeys(List<String> keys, UUID userId) {
        if (keys == null || keys.isEmpty()) {
            return;
        }
        for (String key : keys) {
            if (!ImageObjectKeys.isOwnedBy(key, userId)) {
                throw new IllegalStateException("You can only attach images you uploaded");
            }
        }
    }

    // Map entity to response DTO.
    private ListingResponseDto mapToResponseDto(Listing listing, int urlExpiryMinutes) {
        return ListingResponseDto.builder()
                .id(listing.getId())
                .donorOrgName(listing.getDonor().getOrgName())
                .donorOrgType(listing.getDonor().getOrgType().name())
                .donorContactPerson(listing.getDonor().getContactPerson())
                .donorPhone(listing.getDonor().getPhone())
                .title(listing.getTitle())
                .description(listing.getDescription())
                .category(listing.getCategory())
                .quantityKg(listing.getQuantityKg())
                .expiryDate(listing.getExpiryDate())
                .pickupAddress(listing.getPickupAddress())
                .pickupLatitude(listing.getPickupLatitude())
                .pickupLongitude(listing.getPickupLongitude())
                .pickupWindow(listing.getPickupWindow())
                .status(listing.getStatus())
                .imageUrls(listingImageService.getImagesWithUrls(listing,urlExpiryMinutes))
                .pickupNotes(listing.getPickupNotes())
                .allowPartialClaims(listing.getAllowPartialClaims())
                .createdAt(listing.getCreatedAt())
                .updatedAt(Timestamps.toMicros(listing.getUpdatedAt()))
                .claimCount(listingRepository.countClaimsByListingId(listing.getId()))
                .build();
    }
}
