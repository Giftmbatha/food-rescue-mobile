package com.foodrescue.Backend.controller;

import com.foodrescue.Backend.dto.ListingResponseDto;
import com.foodrescue.Backend.dto.SyncSnapshotDto;
import com.foodrescue.Backend.dto.UserResponseDto;
import com.foodrescue.Backend.entity.ListingStatus;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.service.SyncService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.time.LocalDateTime;
import java.util.List;
import java.util.UUID;

import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@ExtendWith(MockitoExtension.class)
class SyncControllerTest {

    @Mock
    private SyncService syncService;

    private MockMvc mockMvc;

    @BeforeEach
    void setUp() {
        mockMvc = MockMvcBuilders
                .standaloneSetup(new SyncController(syncService))
                .build();
    }

    @Test
    void snapshotReturnsUserStateAndOmitsNullSections() throws Exception {
        UUID userId = UUID.randomUUID();
        LocalDateTime updatedAt = LocalDateTime.of(2026, 12, 17, 10, 0, 0, 123_456_000);
        SyncSnapshotDto snapshot = SyncSnapshotDto.builder()
                .version(1)
                .generatedAt(updatedAt)
                .user(UserResponseDto.builder()
                        .id(userId)
                        .email("donor@example.com")
                        .role(User.Role.DONOR)
                        .fullName("Donor")
                        .isActive(true)
                        .updatedAt(updatedAt)
                        .build())
                .availableListings(List.of(ListingResponseDto.builder()
                        .id(UUID.randomUUID())
                        .title("Fresh bread")
                        .status(ListingStatus.AVAILABLE)
                        .updatedAt(updatedAt)
                        .build()))
                .myListings(List.of())
                .claims(List.of())
                .notifications(List.of())
                .unreadNotificationCount(0)
                .nearbyListings(List.of())
                .build();
        when(syncService.getSnapshot(null, null, null)).thenReturn(snapshot);

        mockMvc.perform(get("/api/v1/sync/snapshot"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.version").value(1))
                .andExpect(jsonPath("$.generatedAt").exists())
                .andExpect(jsonPath("$.user.id").value(userId.toString()))
                .andExpect(jsonPath("$.user.updatedAt").exists())
                .andExpect(jsonPath("$.availableListings[0].title").value("Fresh bread"))
                .andExpect(jsonPath("$.availableListings[0].updatedAt").exists())
                .andExpect(jsonPath("$.unreadNotificationCount").value(0))
                .andExpect(jsonPath("$.donorProfile").doesNotExist())
                .andExpect(jsonPath("$.ngoProfile").doesNotExist())
                .andExpect(jsonPath("$.donorStats").doesNotExist());
    }

    @Test
    void snapshotForwardsLocationParameters() throws Exception {
        when(syncService.getSnapshot(-29.85, 31.02, 2_000.0))
                .thenReturn(SyncSnapshotDto.builder()
                        .version(1)
                        .generatedAt(LocalDateTime.now())
                        .user(UserResponseDto.builder().id(UUID.randomUUID()).role(User.Role.NGO).build())
                        .nearbyListings(List.of())
                        .build());

        mockMvc.perform(get("/api/v1/sync/snapshot")
                        .param("latitude", "-29.85")
                        .param("longitude", "31.02")
                        .param("distanceMeters", "2000"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.nearbyListings").isArray());

        verify(syncService).getSnapshot(-29.85, 31.02, 2_000.0);
    }
}
