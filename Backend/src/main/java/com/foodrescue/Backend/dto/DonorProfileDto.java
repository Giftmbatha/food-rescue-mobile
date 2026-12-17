package com.foodrescue.Backend.dto;

import com.fasterxml.jackson.annotation.JsonProperty;
import com.foodrescue.Backend.entity.Donor;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.Size;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.math.BigDecimal;
import java.time.LocalDateTime;
import java.util.UUID;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class DonorProfileDto {

    private UUID id;
    private UUID userId;

    @NotBlank(message = "Organization name is required")
    @Size(max = 100, message = "Name must not exceed 100 characters")
    private String orgName;

    private Donor.OrgType orgType; // "Restaurant", "Supermarket", "Bakery", etc.

    @NotBlank(message = "Address is required")
    @Size(max = 200, message = "Address must not exceed 200 characters")
    private String address;

    private Double latitude;
    private Double longitude;

    @Size(max = 100, message = "Contact person must not exceed 100 characters")
    private String contactPerson;

    @Size(max = 20, message = "Phone must not exceed 20 characters")
    private String phone;

    // Server-computed; never accepted from profile create/update payloads.
    @JsonProperty(access = JsonProperty.Access.READ_ONLY)
    private Double ratingAvg;
    private Integer totalListings;    private Integer totalClaimsReceived;
    private Double totalKgDonated;
    private LocalDateTime updatedAt;
}