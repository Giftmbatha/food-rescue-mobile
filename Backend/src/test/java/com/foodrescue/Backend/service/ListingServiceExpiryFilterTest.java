package com.foodrescue.Backend.service;

import com.foodrescue.Backend.entity.FoodCategory;
import com.foodrescue.Backend.entity.ListingStatus;
import com.foodrescue.Backend.repository.DonorRepository;
import com.foodrescue.Backend.repository.ListingRepository;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.PageRequest;
import org.springframework.data.domain.Pageable;

import java.time.LocalDateTime;

import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class ListingServiceExpiryFilterTest {

    @Mock
    private ListingRepository listingRepository;
    @Mock
    private DonorRepository donorRepository;
    @Mock
    private CurrentUserService currentUserService;
    @Mock
    private ListingImageService listingImageService;
    @Mock
    private NotificationService notificationService;

    private ListingService listingService;

    @BeforeEach
    void setUp() {
        listingService = new ListingService(
                listingRepository,
                donorRepository,
                currentUserService,
                listingImageService,
                notificationService);
    }

    @Test
    void activeListingsExcludeExpiredFood() {
        Pageable pageable = PageRequest.of(0, 20);
        when(listingRepository.findByStatusAndExpiryDateAfter(
                eq(ListingStatus.AVAILABLE), any(LocalDateTime.class), eq(pageable)))
                .thenReturn(Page.empty());

        listingService.getActiveListings(pageable);

        verify(listingRepository).findByStatusAndExpiryDateAfter(
                eq(ListingStatus.AVAILABLE), any(LocalDateTime.class), eq(pageable));
    }

    @Test
    void availableSearchWithoutCategoryExcludesExpiredFood() {
        Pageable pageable = PageRequest.of(0, 20);
        when(listingRepository.findByStatusAndExpiryDateAfter(
                eq(ListingStatus.AVAILABLE), any(LocalDateTime.class), eq(pageable)))
                .thenReturn(Page.empty());

        listingService.searchListings(ListingStatus.AVAILABLE, null, pageable);

        verify(listingRepository).findByStatusAndExpiryDateAfter(
                eq(ListingStatus.AVAILABLE), any(LocalDateTime.class), eq(pageable));
    }

    @Test
    void availableSearchWithCategoryExcludesExpiredFood() {
        Pageable pageable = PageRequest.of(0, 20);
        when(listingRepository.findByStatusAndCategoryAndExpiryDateAfter(
                eq(ListingStatus.AVAILABLE), eq(FoodCategory.BAKERY),
                any(LocalDateTime.class), eq(pageable)))
                .thenReturn(Page.empty());

        listingService.searchListings(ListingStatus.AVAILABLE, FoodCategory.BAKERY, pageable);

        verify(listingRepository).findByStatusAndCategoryAndExpiryDateAfter(
                eq(ListingStatus.AVAILABLE), eq(FoodCategory.BAKERY),
                any(LocalDateTime.class), eq(pageable));
    }
}
