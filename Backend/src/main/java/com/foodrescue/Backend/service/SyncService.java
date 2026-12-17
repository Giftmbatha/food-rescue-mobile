package com.foodrescue.Backend.service;

import com.foodrescue.Backend.dto.*;
import com.foodrescue.Backend.entity.ListingStatus;
import com.foodrescue.Backend.entity.User;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Isolation;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.List;

/**
 * Assembles the full offline snapshot for the signed-in user.
 *
 * The read-only REPEATABLE_READ transaction gives every list in the payload
 * the same database view, so replacing the local cache cannot mix two
 * different server states.
 */
@Service
@RequiredArgsConstructor
@Slf4j
public class SyncService {

    private static final int NEARBY_LIMIT = 50;
    private static final double DEFAULT_NEARBY_DISTANCE_METERS = 5_000;

    private final AuthService authService;
    private final DonorService donorService;
    private final NgoService ngoService;
    private final ListingService listingService;
    private final ClaimService claimService;
    private final NotificationService notificationService;

    @Transactional(readOnly = true, isolation = Isolation.REPEATABLE_READ)
    public SyncSnapshotDto getSnapshot(Double latitude, Double longitude, Double distanceMeters) {
        UserResponseDto user = authService.getUser();
        boolean isDonor = user.getRole() == User.Role.DONOR;
        boolean isNgo = user.getRole() == User.Role.NGO;
        boolean includeNearby = latitude != null && longitude != null;

        DonorProfileDto donorProfile = null;
        DonorStatsDto donorStats = null;
        if (isDonor) {
            donorProfile = donorService.findMyProfile().orElse(null);
            if (donorProfile != null) {
                donorStats = donorService.getStats(user.getId());
            }
        }

        NgoProfileDto ngoProfile = null;
        NgoStatsDto ngoStats = null;
        if (isNgo) {
            ngoProfile = ngoService.findMyProfile().orElse(null);
            if (ngoProfile != null) {
                ngoStats = ngoService.getStats(user.getId());
            }
        }

        // Full snapshots for v1: datasets are small and replace the local cache.
        Pageable newestFirst = Pageable.unpaged(Sort.by(Sort.Direction.DESC, "createdAt"));

        List<ListingResponseDto> availableListings = listingService
                .searchListings(ListingStatus.AVAILABLE, null, newestFirst)
                .getContent();

        List<ListingResponseDto> myListings = isDonor
                ? listingService.getMyListings(newestFirst).getContent()
                : List.of();

        List<ClaimResponseDto> claims = (isDonor || isNgo)
                ? claimService.getMyClaims(newestFirst).getContent()
                : List.of();

        List<NotificationResponseDto> notifications = notificationService
                .getMyNotifications(Pageable.unpaged())
                .getContent();
        long unreadCount = notificationService.getUnreadCount();

        List<ListingResponseDto> nearbyListings = includeNearby
                ? listingService.findNearby(
                        latitude,
                        longitude,
                        distanceMeters != null ? distanceMeters : DEFAULT_NEARBY_DISTANCE_METERS,
                        PageRequest.of(0, NEARBY_LIMIT),
                        15)
                .getContent()
                : List.of();

        log.info("Sync snapshot for user {}: {} available listings, {} own listings, {} claims, {} notifications",
                user.getId(), availableListings.size(), myListings.size(), claims.size(), notifications.size());

        return SyncSnapshotDto.builder()
                .version(1)
                .generatedAt(LocalDateTime.now())
                .user(user)
                .donorProfile(donorProfile)
                .donorStats(donorStats)
                .ngoProfile(ngoProfile)
                .ngoStats(ngoStats)
                .availableListings(availableListings)
                .myListings(myListings)
                .claims(claims)
                .notifications(notifications)
                .unreadNotificationCount(unreadCount)
                .nearbyListings(nearbyListings)
                .build();
    }
}
