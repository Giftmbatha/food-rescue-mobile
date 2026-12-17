package com.foodrescue.Backend.service;

import com.foodrescue.Backend.dto.ClaimResponseDto;
import com.foodrescue.Backend.dto.DonorProfileDto;
import com.foodrescue.Backend.dto.DonorStatsDto;
import com.foodrescue.Backend.dto.ListingResponseDto;
import com.foodrescue.Backend.dto.NgoProfileDto;
import com.foodrescue.Backend.dto.NgoStatsDto;
import com.foodrescue.Backend.dto.NotificationResponseDto;
import com.foodrescue.Backend.dto.SyncSnapshotDto;
import com.foodrescue.Backend.dto.UserResponseDto;
import com.foodrescue.Backend.entity.ClaimStatus;
import com.foodrescue.Backend.entity.Listing;
import com.foodrescue.Backend.entity.ListingStatus;
import com.foodrescue.Backend.entity.User;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.ArgumentCaptor;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.data.domain.PageImpl;
import org.springframework.data.domain.Pageable;

import java.time.LocalDateTime;
import java.util.List;
import java.util.Optional;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.ArgumentMatchers.any;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.ArgumentMatchers.isNull;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.verifyNoInteractions;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class SyncServiceTest {

    @Mock
    private AuthService authService;
    @Mock
    private DonorService donorService;
    @Mock
    private NgoService ngoService;
    @Mock
    private ListingService listingService;
    @Mock
    private ClaimService claimService;
    @Mock
    private NotificationService notificationService;

    private SyncService syncService;

    private final UUID userId = UUID.randomUUID();
    private ListingResponseDto availableListing;
    private ListingResponseDto ownListing;
    private ClaimResponseDto claim;
    private NotificationResponseDto notification;

    @BeforeEach
    void setUp() {
        syncService = new SyncService(
                authService, donorService, ngoService, listingService, claimService, notificationService);

        LocalDateTime now = LocalDateTime.of(2026, 12, 17, 10, 0, 0, 123_456_000);
        availableListing = ListingResponseDto.builder()
                .id(UUID.randomUUID())
                .title("Available bread")
                .status(ListingStatus.AVAILABLE)
                .updatedAt(now)
                .build();
        ownListing = ListingResponseDto.builder()
                .id(UUID.randomUUID())
                .title("Own bread")
                .status(ListingStatus.COMPLETED)
                .updatedAt(now)
                .build();
        claim = ClaimResponseDto.builder()
                .id(UUID.randomUUID())
                .listingId(ownListing.getId())
                .status(ClaimStatus.PENDING)
                .updatedAt(now)
                .build();
        notification = NotificationResponseDto.builder()
                .id(UUID.randomUUID())
                .title("Claim update")
                .isRead(false)
                .createdAt(now)
                .updatedAt(now)
                .build();
    }

    @Test
    void donorSnapshotIncludesProfileStatsOwnListingsClaimsAndNotifications() {
        UserResponseDto donor = user(User.Role.DONOR);
        DonorProfileDto profile = DonorProfileDto.builder()
                .id(userId)
                .orgName("Corner Bakery")
                .updatedAt(LocalDateTime.of(2026, 12, 17, 9, 0))
                .build();
        DonorStatsDto stats = DonorStatsDto.builder()
                .donorId(userId)
                .orgName("Corner Bakery")
                .totalListings(2)
                .build();

        when(authService.getUser()).thenReturn(donor);
        when(donorService.findMyProfile()).thenReturn(Optional.of(profile));
        when(donorService.getStats(userId)).thenReturn(stats);
        stubCommonLists();
        when(listingService.getMyListings(any(Pageable.class)))
                .thenReturn(new PageImpl<>(List.of(ownListing)));
        when(claimService.getMyClaims(any(Pageable.class)))
                .thenReturn(new PageImpl<>(List.of(claim)));

        SyncSnapshotDto snapshot = syncService.getSnapshot(null, null, null);

        assertThat(snapshot.getVersion()).isEqualTo(1);
        assertThat(snapshot.getGeneratedAt()).isNotNull();
        assertThat(snapshot.getUser().getRole()).isEqualTo(User.Role.DONOR);
        assertThat(snapshot.getDonorProfile()).isSameAs(profile);
        assertThat(snapshot.getDonorStats()).isSameAs(stats);
        assertThat(snapshot.getNgoProfile()).isNull();
        assertThat(snapshot.getNgoStats()).isNull();
        assertThat(snapshot.getAvailableListings()).containsExactly(availableListing);
        assertThat(snapshot.getMyListings()).containsExactly(ownListing);
        assertThat(snapshot.getClaims()).containsExactly(claim);
        assertThat(snapshot.getNotifications()).containsExactly(notification);
        assertThat(snapshot.getUnreadNotificationCount()).isEqualTo(3L);
        assertThat(snapshot.getNearbyListings()).isEmpty();

        verifyNoInteractions(ngoService);
        verify(listingService, never()).findNearby(any(), any(), any(), any(), any(Integer.class));
    }

    @Test
    void ngoSnapshotIncludesNgoProfileStatsAndClaimsButNoOwnListings() {
        UserResponseDto ngo = user(User.Role.NGO);
        NgoProfileDto profile = NgoProfileDto.builder()
                .id(userId)
                .orgName("Hope Kitchen")
                .updatedAt(LocalDateTime.of(2026, 12, 17, 9, 0))
                .build();
        NgoStatsDto stats = NgoStatsDto.builder()
                .ngoId(userId)
                .orgName("Hope Kitchen")
                .totalClaims(4)
                .build();

        when(authService.getUser()).thenReturn(ngo);
        when(ngoService.findMyProfile()).thenReturn(Optional.of(profile));
        when(ngoService.getStats(userId)).thenReturn(stats);
        stubCommonLists();
        when(claimService.getMyClaims(any(Pageable.class)))
                .thenReturn(new PageImpl<>(List.of(claim)));

        SyncSnapshotDto snapshot = syncService.getSnapshot(null, null, null);

        assertThat(snapshot.getUser().getRole()).isEqualTo(User.Role.NGO);
        assertThat(snapshot.getNgoProfile()).isSameAs(profile);
        assertThat(snapshot.getNgoStats()).isSameAs(stats);
        assertThat(snapshot.getDonorProfile()).isNull();
        assertThat(snapshot.getDonorStats()).isNull();
        assertThat(snapshot.getMyListings()).isEmpty();
        assertThat(snapshot.getClaims()).containsExactly(claim);

        verifyNoInteractions(donorService);
        verify(listingService, never()).getMyListings(any(Pageable.class));
    }

    @Test
    void donorWithoutProfileStillReceivesSnapshot() {
        when(authService.getUser()).thenReturn(user(User.Role.DONOR));
        when(donorService.findMyProfile()).thenReturn(Optional.empty());
        stubCommonLists();
        when(listingService.getMyListings(any(Pageable.class))).thenReturn(new PageImpl<>(List.of()));
        when(claimService.getMyClaims(any(Pageable.class))).thenReturn(new PageImpl<>(List.of()));

        SyncSnapshotDto snapshot = syncService.getSnapshot(null, null, null);

        assertThat(snapshot.getDonorProfile()).isNull();
        assertThat(snapshot.getDonorStats()).isNull();
        assertThat(snapshot.getAvailableListings()).containsExactly(availableListing);
        verify(donorService, never()).getStats(any());
    }

    @Test
    void adminSnapshotContainsSharedDataOnly() {
        when(authService.getUser()).thenReturn(user(User.Role.ADMIN));
        stubCommonLists();

        SyncSnapshotDto snapshot = syncService.getSnapshot(null, null, null);

        assertThat(snapshot.getDonorProfile()).isNull();
        assertThat(snapshot.getNgoProfile()).isNull();
        assertThat(snapshot.getMyListings()).isEmpty();
        assertThat(snapshot.getClaims()).isEmpty();
        assertThat(snapshot.getAvailableListings()).containsExactly(availableListing);

        verifyNoInteractions(donorService, ngoService, claimService);
    }

    @Test
    void snapshotIncludesNearbyListingsOnlyWhenCoordinatesProvided() {
        when(authService.getUser()).thenReturn(user(User.Role.ADMIN));
        stubCommonLists();
        when(listingService.findNearby(eq(-29.85), eq(31.02), eq(5_000.0), any(Pageable.class), eq(15)))
                .thenReturn(new PageImpl<>(List.of(availableListing)));

        SyncSnapshotDto snapshot = syncService.getSnapshot(-29.85, 31.02, null);

        assertThat(snapshot.getNearbyListings()).containsExactly(availableListing);

        ArgumentCaptor<Pageable> pageable = ArgumentCaptor.forClass(Pageable.class);
        verify(listingService).findNearby(eq(-29.85), eq(31.02), eq(5_000.0), pageable.capture(), eq(15));
        assertThat(pageable.getValue().getPageNumber()).isZero();
        assertThat(pageable.getValue().getPageSize()).isEqualTo(50);
    }

    @Test
    void snapshotUsesRequestedNearbyDistance() {
        when(authService.getUser()).thenReturn(user(User.Role.ADMIN));
        stubCommonLists();
        when(listingService.findNearby(eq(-29.85), eq(31.02), eq(1_200.0), any(Pageable.class), eq(15)))
                .thenReturn(new PageImpl<>(List.of()));

        SyncSnapshotDto snapshot = syncService.getSnapshot(-29.85, 31.02, 1_200.0);

        assertThat(snapshot.getNearbyListings()).isEmpty();
        verify(listingService).findNearby(eq(-29.85), eq(31.02), eq(1_200.0), any(Pageable.class), eq(15));
    }

    private void stubCommonLists() {
        when(listingService.searchListings(eq(ListingStatus.AVAILABLE), isNull(), any(Pageable.class)))
                .thenReturn(new PageImpl<>(List.of(availableListing)));
        when(notificationService.getMyNotifications(any(Pageable.class)))
                .thenReturn(new PageImpl<>(List.of(notification)));
        when(notificationService.getUnreadCount()).thenReturn(3L);
    }

    private UserResponseDto user(User.Role role) {
        return UserResponseDto.builder()
                .id(userId)
                .email("user@example.com")
                .role(role)
                .fullName("User")
                .isActive(true)
                .build();
    }
}
