package com.foodrescue.Backend.controller;

import com.foodrescue.Backend.entity.DevicePlatform;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.exception.GlobalExceptionHandler;
import com.foodrescue.Backend.service.CurrentUserService;
import com.foodrescue.Backend.service.DeviceTokenService;
import com.foodrescue.Backend.service.IdempotencyService;
import com.foodrescue.Backend.service.NotificationService;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;
import org.springframework.http.MediaType;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.util.UUID;

import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@ExtendWith(MockitoExtension.class)
class NotificationDeviceControllerTest {

    @Mock
    private NotificationService notificationService;

    @Mock
    private DeviceTokenService deviceTokenService;

    @Mock
    private CurrentUserService currentUserService;

    @Mock
    private IdempotencyService idempotencyService;

    private MockMvc mockMvc;
    private UUID userId;

    @BeforeEach
    void setUp() {
        mockMvc = MockMvcBuilders
                .standaloneSetup(new NotificationController(
                        notificationService, deviceTokenService, currentUserService, idempotencyService))
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
        userId = UUID.randomUUID();
    }

    @Test
    void registerDeviceStoresTokenForCurrentUser() throws Exception {
        when(currentUserService.getCurrentUser()).thenReturn(user());

        mockMvc.perform(post("/api/v1/notifications/devices")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"token\":\"fcm-token-1\",\"platform\":\"ANDROID\"}"))
                .andExpect(status().isNoContent());

        verify(deviceTokenService).register(userId, "fcm-token-1", DevicePlatform.ANDROID);
    }

    @Test
    void registerDeviceRejectsBlankToken() throws Exception {
        mockMvc.perform(post("/api/v1/notifications/devices")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"token\":\"\",\"platform\":\"ANDROID\"}"))
                .andExpect(status().isBadRequest());
    }

    @Test
    void registerDeviceRejectsUnknownPlatform() throws Exception {
        mockMvc.perform(post("/api/v1/notifications/devices")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("{\"token\":\"fcm-token-1\",\"platform\":\"WINDOWS\"}"))
                .andExpect(status().isBadRequest());
    }

    @Test
    void unregisterDeviceRemovesTokenForCurrentUser() throws Exception {
        when(currentUserService.getCurrentUser()).thenReturn(user());

        mockMvc.perform(delete("/api/v1/notifications/devices")
                        .param("token", "fcm-token-1"))
                .andExpect(status().isNoContent());

        verify(deviceTokenService).unregister(userId, "fcm-token-1");
    }

    private User user() {
        return User.builder()
                .id(userId)
                .email("donor@example.com")
                .role(User.Role.DONOR)
                .fullName("Donor")
                .isActive(true)
                .build();
    }
}
