package com.foodrescue.Backend.repository;

import com.foodrescue.Backend.entity.Listing;
import com.foodrescue.Backend.entity.ListingStatus;
import com.foodrescue.Backend.entity.FoodCategory;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.time.LocalDateTime;
import java.util.Collection;
import java.util.List;
import java.util.UUID;

@Repository
public interface ListingRepository extends JpaRepository<Listing, UUID> {

    // Find Listings by donor
    Page<Listing> findByDonorId(UUID donorId, Pageable pageable);

    // Find Listings by status
    Page<Listing> findByStatus(ListingStatus status, Pageable pageable);

    // Find Listings by status and category (used for non-active statuses, e.g. history)
    Page<Listing> findByStatusAndCategory(ListingStatus status, FoodCategory category, Pageable pageable);

    // Find non-expired Listings by status (e.g. AVAILABLE)
    Page<Listing> findByStatusAndExpiryDateAfter(
            ListingStatus status, LocalDateTime now, Pageable pageable);

    // Find non-expired Listings by status and category
    Page<Listing> findByStatusAndCategoryAndExpiryDateAfter(
            ListingStatus status, FoodCategory category, LocalDateTime now, Pageable pageable);

    // Listings eligible to be moved to EXPIRED by the sweep job
    List<Listing> findByStatusInAndExpiryDateBefore(
            Collection<ListingStatus> statuses, LocalDateTime now);

    /**
     * Geospatial search: find available, non-expired listings within radius.
     *
     * Uses PostGIS geography so the distance is measured in meters.
     * Distance in meters.
     */
    @Query(value = """
        SELECT l.* FROM listings l
        WHERE l.status = 'AVAILABLE'
        AND l.expiry_date > CURRENT_TIMESTAMP
        AND ST_DWithin(
            ST_SetSRID(ST_MakePoint(l.pickup_longitude, l.pickup_latitude), 4326)::geography,
            ST_SetSRID(ST_MakePoint(:longitude, :latitude), 4326)::geography,
            :distanceInMeters
        )
        ORDER BY ST_Distance(
            ST_SetSRID(ST_MakePoint(l.pickup_longitude, l.pickup_latitude), 4326)::geography,
            ST_SetSRID(ST_MakePoint(:longitude, :latitude), 4326)::geography
        )
        """, nativeQuery = true)
    Page<Listing> findNearbyAvailable(
            @Param("latitude") Double latitude,
            @Param("longitude") Double longitude,
            @Param("distanceInMeters") Double distanceInMeters,
            Pageable pageable
    );

    // Count claims for a listing
    @Query("SELECT COUNT(c) FROM Claim c JOIN c.listing l WHERE l.id = :listingId")
    Integer countClaimsByListingId(@Param("listingId") UUID listingId);

    long countByDonorId(UUID donorId);
    long countByDonorIdAndStatus(UUID donorId, ListingStatus status);

    @Query("SELECT SUM(l.quantityKg) FROM Listing l " +
            "JOIN Claim c ON c.listing = l " +
            "WHERE l.donor.id = :donorId AND c.status = 'COMPLETED'")
    Double sumQuantityKgByDonorIdAndCompletedClaims(@Param("donorId") UUID donorId);
}
