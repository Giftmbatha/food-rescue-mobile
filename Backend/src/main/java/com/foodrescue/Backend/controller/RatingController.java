package com.foodrescue.Backend.controller;

import com.foodrescue.Backend.dto.RatingRequestDto;
import com.foodrescue.Backend.dto.RatingResponseDto;
import com.foodrescue.Backend.service.IdempotencyService;
import com.foodrescue.Backend.service.RatingService;
import jakarta.validation.Valid;
import lombok.RequiredArgsConstructor;
import lombok.extern.slf4j.Slf4j;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.domain.Sort;
import org.springframework.data.web.PageableDefault;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.security.access.prepost.PreAuthorize;
import org.springframework.web.bind.annotation.*;

import java.util.UUID;

/**
 * REST controller for post-pickup ratings.
 *
 * Authorization lives in {@link RatingService}: only the two participants of
 * a completed claim can rate each other, and only once per claim.
 */
@RestController
@RequestMapping("/api/v1/ratings")
@RequiredArgsConstructor
@Slf4j
public class RatingController {

    private final RatingService ratingService;
    private final IdempotencyService idempotencyService;

    @PostMapping
    @PreAuthorize("hasAnyRole('DONOR', 'NGO')")
    public ResponseEntity<RatingResponseDto> createRating(
            @RequestHeader(value = IdempotencyService.HEADER, required = false) String idempotencyKey,
            @Valid @RequestBody RatingRequestDto dto) {

        log.info("Creating rating for claim: {}", dto.getClaimId());
        RatingResponseDto response = idempotencyService.execute(
                idempotencyKey,
                "POST /ratings",
                dto,
                HttpStatus.CREATED.value(),
                RatingResponseDto.class,
                () -> ratingService.rateClaim(dto));
        return ResponseEntity.status(HttpStatus.CREATED).body(response);
    }

    @GetMapping("/user/{userId}")
    public ResponseEntity<Page<RatingResponseDto>> getRatingsForUser(
            @PathVariable UUID userId,
            @PageableDefault(
                    size = 20,
                    sort = "createdAt",
                    direction = Sort.Direction.DESC
            ) Pageable pageable) {

        return ResponseEntity.ok(ratingService.getRatingsForUser(userId, pageable));
    }
}
