package com.foodrescue.Backend.dto;

import lombok.AllArgsConstructor;
import lombok.Builder;
import lombok.Data;
import lombok.NoArgsConstructor;

@Data
@Builder
@NoArgsConstructor
@AllArgsConstructor
public class ListingImageDto {
    private String objectKey;

    /**
     * Stable URL served by the backend image proxy.
     * This is the URL clients should use for display.
     */
    private String url;

    /**
     * Temporary MinIO/S3 URL kept for backwards compatibility.
     * New clients should use {@link #url}.
     */
    private String presignedUrl;

    private String caption;
    private Integer displayOrder;
}
