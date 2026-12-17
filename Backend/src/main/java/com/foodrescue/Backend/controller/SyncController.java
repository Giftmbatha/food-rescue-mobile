package com.foodrescue.Backend.controller;

import com.foodrescue.Backend.dto.SyncSnapshotDto;
import com.foodrescue.Backend.service.SyncService;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RequestParam;
import org.springframework.web.bind.annotation.RestController;

/**
 * Offline sync pull endpoint.
 *
 * {@code GET /api/v1/sync/snapshot} returns the user's full cacheable state in
 * one consistent snapshot. Clients replace their local cache on reconnect.
 */
@RestController
@RequestMapping("/api/v1/sync")
@RequiredArgsConstructor
@Slf4j
public class SyncController {

    private final SyncService syncService;

    /**
     * Fetch the full snapshot for the authenticated user.
     *
     * @param latitude       optional latitude for nearby listings
     * @param longitude      optional longitude for nearby listings
     * @param distanceMeters optional nearby radius, defaults to 5000 m
     */
    @GetMapping("/snapshot")
    public ResponseEntity<SyncSnapshotDto> getSnapshot(
            @RequestParam(required = false) Double latitude,
            @RequestParam(required = false) Double longitude,
            @RequestParam(required = false) Double distanceMeters) {

        log.info("Fetching sync snapshot");
        return ResponseEntity.ok(syncService.getSnapshot(latitude, longitude, distanceMeters));
    }
}
