package com.foodrescue.Backend.dto;

import com.foodrescue.Backend.entity.DevicePlatform;
import jakarta.validation.constraints.NotBlank;
import jakarta.validation.constraints.NotNull;
import jakarta.validation.constraints.Size;
import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class DeviceTokenRequestDto {

    @NotBlank(message = "Device token is required")
    @Size(max = 512, message = "Device token must not exceed 512 characters")
    private String token;

    @NotNull(message = "Platform is required")
    private DevicePlatform platform;
}
