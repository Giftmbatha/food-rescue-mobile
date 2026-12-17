package com.foodrescue.Backend.controller;

import com.foodrescue.Backend.dto.DeviceTokenRequestDto;
import com.foodrescue.Backend.dto.NotificationResponseDto;
import com.foodrescue.Backend.service.CurrentUserService;
import com.foodrescue.Backend.service.DeviceTokenService;
import com.foodrescue.Backend.service.IdempotencyService;
import com.foodrescue.Backend.service.NotificationService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.data.web.PageableDefault;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.*;

import java.util.Map;
import java.util.UUID;

/**
 * REST endpoints for the in-app notification centre and FCM device tokens.
 *
 * Push delivery itself is triggered asynchronously via Spring events when
 * notifications are created; this controller only handles the in-app feed and
 * device-token registration.
 */
@RestController
@RequestMapping("/api/v1/notifications")
@RequiredArgsConstructor
@Slf4j
public class NotificationController {

    private final NotificationService notificationService;
    private final DeviceTokenService deviceTokenService;
    private final CurrentUserService currentUserService;
    private final IdempotencyService idempotencyService;

    /**
     * Register (or refresh) the FCM token of the current device.
     * Called after sign-in and whenever FCM rotates the token.
     */
    @PostMapping("/devices")
    public ResponseEntity<Void> registerDevice(
            @Valid @RequestBody DeviceTokenRequestDto requestDto) {

        UUID userId = currentUserService.getCurrentUser().getId();
        deviceTokenService.register(userId, requestDto.getToken(), requestDto.getPlatform());
        return ResponseEntity.noContent().build();
    }

    /**
     * Unregister the current device's FCM token, e.g. on logout.
     */
    @DeleteMapping("/devices")
    public ResponseEntity<Void> unregisterDevice(@RequestParam("token") String token) {
        UUID userId = currentUserService.getCurrentUser().getId();
        deviceTokenService.unregister(userId, token);
        return ResponseEntity.noContent().build();
    }

    /**
     * Get paginated notification history.
     * Default: 20 items, newest first.
     */
    @GetMapping
    public ResponseEntity<Page<NotificationResponseDto>> getNotifications(
            @PageableDefault(size = 20, sort = "createdAt", direction = Sort.Direction.DESC)
            Pageable pageable) {

        log.info("Fetching notifications for current user");
        return ResponseEntity.ok(notificationService.getMyNotifications(pageable));
    }

    // Get unread count for app badge.
    @GetMapping("/unread-count")
    public ResponseEntity<Map<String, Long>> getUnreadCount() {
        long count = notificationService.getUnreadCount();
        return ResponseEntity.ok(Map.of("count", count));
    }

    // Mark single notification as read.
    @PutMapping("/{id}/read")
    public ResponseEntity<NotificationResponseDto> markAsRead(
            @PathVariable UUID id,
            @RequestHeader(value = IdempotencyService.HEADER, required = false) String idempotencyKey) {
        log.info("Marking notification as read: {}", id);
        NotificationResponseDto response = idempotencyService.execute(
                idempotencyKey,
                "PUT /notifications/" + id + "/read",
                null,
                HttpStatus.OK.value(),
                NotificationResponseDto.class,
                () -> notificationService.markAsRead(id));
        return ResponseEntity.ok(response);
    }

    // Mark all notifications as read.
    @PutMapping("/read-all")
    public ResponseEntity<Void> markAllAsRead(
            @RequestHeader(value = IdempotencyService.HEADER, required = false) String idempotencyKey) {
        log.info("Marking all notifications as read");
        idempotencyService.executeVoid(
                idempotencyKey,
                "PUT /notifications/read-all",
                null,
                HttpStatus.NO_CONTENT.value(),
                notificationService::markAllAsRead);
        return ResponseEntity.noContent().build();
    }
}