package com.foodrescue.Backend.service;

import com.foodrescue.Backend.entity.Listing;
import com.foodrescue.Backend.entity.ListingStatus;
import com.foodrescue.Backend.repository.ListingRepository;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

import java.time.LocalDateTime;
import java.util.List;

/**
 * Moves listings whose expiry date has passed into the terminal EXPIRED state.
 *
 * Read filters already hide overdue listings, so this job is about keeping the
 * stored state honest for donors' listing history and future sync snapshots.
 */
@Service
@RequiredArgsConstructor
@Slf4j
public class ListingExpiryService {

    /** Listings in these states can still become EXPIRED when time passes. */
    private static final List<ListingStatus> EXPIRABLE_STATUSES =
            List.of(ListingStatus.AVAILABLE, ListingStatus.CLAIMED);

    private final ListingRepository listingRepository;

    /**
     * Periodic sweep. Interval is configurable (default 5 minutes) and exposed
     * so the first run happens immediately at startup.
     */
    @Scheduled(
            fixedDelayString = "${app.expiry.sweep-interval-ms:300000}",
            initialDelayString = "${app.expiry.initial-delay-ms:60000}")
    @Transactional
    public void scheduledSweep() {
        expireOverdueListings(LocalDateTime.now());
    }

    /**
     * Expire every AVAILABLE or CLAIMED listing whose expiry date is at or
     * before {@code now}.
     *
     * @return number of listings transitioned to EXPIRED
     */
    @Transactional
    public int expireOverdueListings(LocalDateTime now) {
        List<Listing> overdue = listingRepository
                .findByStatusInAndExpiryDateBefore(EXPIRABLE_STATUSES, now);

        if (overdue.isEmpty()) {
            return 0;
        }

        for (Listing listing : overdue) {
            listing.setStatus(ListingStatus.EXPIRED);
        }
        listingRepository.saveAll(overdue);

        log.info("Expired {} overdue listings", overdue.size());
        return overdue.size();
    }
}
