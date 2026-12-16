package com.foodrescue.Backend.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

import java.time.LocalDateTime;
import java.util.UUID;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class RatingResponseDto {

    private UUID id;
    private UUID claimId;
    private UUID raterId;
    private UUID rateeId;
    private Integer score;
    private String comment;
    private LocalDateTime createdAt;
}
