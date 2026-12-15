package com.foodrescue.Backend.service;

import com.foodrescue.Backend.entity.Listing;
import com.foodrescue.Backend.entity.ListingStatus;
import com.foodrescue.Backend.repository.ListingRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.time.LocalDateTime;
import java.util.List;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class ListingExpiryServiceTest {

    @Mock
    private ListingRepository listingRepository;

    private ListingExpiryService expiryService;

    @BeforeEach
    void setUp() {
        expiryService = new ListingExpiryService(listingRepository);
    }

    @Test
    void marksOverdueAvailableAndClaimedListingsAsExpired() {
        LocalDateTime now = LocalDateTime.of(2026, 12, 15, 12, 0);
        Listing available = Listing.builder()
                .title("Bread")
                .status(ListingStatus.AVAILABLE)
                .expiryDate(now.minusHours(1))
                .build();
        Listing claimed = Listing.builder()
                .title("Soup")
                .status(ListingStatus.CLAIMED)
                .expiryDate(now.minusMinutes(5))
                .build();

        when(listingRepository.findByStatusInAndExpiryDateBefore(
                eq(List.of(ListingStatus.AVAILABLE, ListingStatus.CLAIMED)), eq(now)))
                .thenReturn(List.of(available, claimed));

        int expired = expiryService.expireOverdueListings(now);

        assertThat(expired).isEqualTo(2);
        assertThat(available.getStatus()).isEqualTo(ListingStatus.EXPIRED);
        assertThat(claimed.getStatus()).isEqualTo(ListingStatus.EXPIRED);
        verify(listingRepository).saveAll(List.of(available, claimed));
    }

    @Test
    void doesNothingWhenNoListingsAreOverdue() {
        LocalDateTime now = LocalDateTime.of(2026, 12, 15, 12, 0);
        when(listingRepository.findByStatusInAndExpiryDateBefore(any(), eq(now)))
                .thenReturn(List.of());

        assertThat(expiryService.expireOverdueListings(now)).isZero();
        verify(listingRepository, never()).saveAll(any());
    }
}
