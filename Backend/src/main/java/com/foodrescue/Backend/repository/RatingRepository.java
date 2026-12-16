package com.foodrescue.Backend.repository;

import com.foodrescue.Backend.entity.Rating;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.util.Collection;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

@Repository
public interface RatingRepository extends JpaRepository<Rating, UUID> {

    boolean existsByClaimIdAndRaterId(UUID claimId, UUID raterId);

    Optional<Rating> findByClaimIdAndRaterId(UUID claimId, UUID raterId);

    /**
     * Load the ratings a user already left for a page of claims.
     *
     * Avoids one query per claim when building paginated claim responses.
     */
    List<Rating> findByRaterIdAndClaimIdIn(UUID raterId, Collection<UUID> claimIds);

    Page<Rating> findByRateeId(UUID rateeId, Pageable pageable);

    long countByRateeId(UUID rateeId);

    @Query("SELECT AVG(r.score) FROM Rating r WHERE r.ratee.id = :rateeId")
    Double averageScoreByRateeId(@Param("rateeId") UUID rateeId);
}
