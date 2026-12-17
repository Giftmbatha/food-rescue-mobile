package com.foodrescue.Backend.controller;

import com.foodrescue.Backend.dto.DonorProfileDto;
import com.foodrescue.Backend.dto.DonorStatsDto;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.service.CurrentUserService;
import com.foodrescue.Backend.service.DonorService;
import com.foodrescue.Backend.service.IdempotencyService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.UUID;

@RestController
@RequestMapping("/api/v1/donors")
@RequiredArgsConstructor
@Slf4j
public class DonorController {

    private final DonorService donorService;
    private final CurrentUserService currentUserService;
    private final IdempotencyService idempotencyService;

    /**
     * Create the current donor's profile.
     */
    @PostMapping
    @PreAuthorize("hasRole('DONOR')")
    public ResponseEntity<DonorProfileDto> createProfile(
            @RequestHeader(value = IdempotencyService.HEADER, required = false) String idempotencyKey,
            @Valid @RequestBody DonorProfileDto dto) {

        DonorProfileDto createdProfile = idempotencyService.execute(
                idempotencyKey,
                "POST /donors",
                dto,
                HttpStatus.CREATED.value(),
                DonorProfileDto.class,
                () -> donorService.createProfile(dto));

        return ResponseEntity
                .status(HttpStatus.CREATED)
                .body(createdProfile);
    }

    /**
     * Get public donor profile.
     */
    @GetMapping("/{id}")
    public ResponseEntity<DonorProfileDto> getProfile(
            @PathVariable UUID id) {

        return ResponseEntity.ok(
                donorService.getProfile(id)
        );
    }

    /**
     * Get current donor's own profile.
     */
    @GetMapping("/me")
    @PreAuthorize("hasRole('DONOR')")
    public ResponseEntity<DonorProfileDto> getMyProfile() {

        return ResponseEntity.ok(
                donorService.getMyProfile()
        );
    }

    /**
     * Update donor profile.
     */
    @PutMapping("/{id}")
    @PreAuthorize("hasRole('DONOR')")
    public ResponseEntity<DonorProfileDto> updateProfile(
            @PathVariable UUID id,
            @RequestHeader(value = IdempotencyService.HEADER, required = false) String idempotencyKey,
            @Valid @RequestBody DonorProfileDto dto) {

        return ResponseEntity.ok(
                idempotencyService.execute(
                        idempotencyKey,
                        "PUT /donors/" + id,
                        dto,
                        HttpStatus.OK.value(),
                        DonorProfileDto.class,
                        () -> donorService.updateProfile(id, dto))
        );
    }

    /**
     * Get donor impact statistics.
     */
    @GetMapping("/{id}/stats")
    public ResponseEntity<DonorStatsDto> getStats(
            @PathVariable UUID id) {

        return ResponseEntity.ok(
                donorService.getStats(id)
        );
    }

    /**
     * Get current donor's statistics.
     */
    @GetMapping("/me/stats")
    @PreAuthorize("hasRole('DONOR')")
    public ResponseEntity<DonorStatsDto> getMyStats() {

        User currentUser = currentUserService.getCurrentUser();

        return ResponseEntity.ok(
                donorService.getStats(currentUser.getId())
        );
    }
}