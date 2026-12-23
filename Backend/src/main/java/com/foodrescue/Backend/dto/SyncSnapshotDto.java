package com.foodrescue.Backend.dto;

import com.fasterxml.jackson.annotation.JsonInclude;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;
import java.util.List;

/**
 * Full state the signed-in user needs to work offline.
 *
 * Clients fetch this on reconnect and replace their local cache with it.
 * Every nested entity carries {@code updatedAt} so cached rows and queued
 * writes can be compared against server state.
 */
@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
@JsonInclude(JsonInclude.Include.NON_NULL)
public class SyncSnapshotDto {

    /** Snapshot payload version for forward-compatible clients. */
    @Builder.Default
    private Integer version = 1;

    private LocalDateTime generatedAt;

    private UserResponseDto user;

    /** Present when the user is a donor with a completed profile. */
    private DonorProfileDto donorProfile;
    private DonorStatsDto donorStats;

    /** Present when the user is an NGO with a completed profile. */
    private NgoProfileDto ngoProfile;
    private NgoStatsDto ngoStats;

    /** Browsable public listings (AVAILABLE and not expired). */
    private List<ListingResponseDto> availableListings;

    /** The donor's own listings across all statuses. Empty for NGOs/admins. */
    private List<ListingResponseDto> myListings;

    /** Claims submitted by this NGO or received on this donor's listings. */
    private List<ClaimResponseDto> claims;

    /** Notification history for this user, newest first. */
    private List<NotificationResponseDto> notifications;
    private long unreadNotificationCount;

    /**
     * Nearby available listings when latitude/longitude were supplied to the
     * snapshot request; empty otherwise.
     */
    private List<ListingResponseDto> nearbyListings;
}
