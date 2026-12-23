package com.foodrescue.Backend.dto;

import com.foodrescue.Backend.entity.ClaimStatus;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDate;
import java.time.LocalDateTime;
import java.util.UUID;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class ClaimResponseDto {

    private UUID id;

    // Claim
    private UUID listingId;
    private ClaimStatus status;
    private LocalDateTime proposedPickupTime;
    private String message;
    private String donorResponse;
    private LocalDateTime completedAt;
    private LocalDateTime createdAt;
    private LocalDateTime updatedAt;

    // NGO
    private UUID ngoId;
    private String ngoOrgName;

    // Donor
    private UUID donorId;
    private String donorOrgName;
    private String donorOrgType;

    // Listing
    private String listingTitle;
    private String category;
    private Double quantityKg;
    private LocalDate expiryDate;
    private String pickupAddress;
    private Double pickupLatitude;
    private Double pickupLongitude;
    private String pickupWindow;
    private String pickupNotes;
    private Boolean allowPartialClaims;

    // Rating by the authenticated viewer (donor or NGO of this claim)
    private Boolean canRate;
    private Integer myRatingScore;
    private String myRatingComment;
}