package com.foodrescue.Backend.service;

import com.foodrescue.Backend.dto.ListingImageDto;
import com.foodrescue.Backend.entity.Listing;
import com.foodrescue.Backend.entity.ListingImage;
import com.foodrescue.Backend.repository.ListingImageRepository;
import com.foodrescue.Backend.service.storage.ImageStorageService;
import org.junit.jupiter.api.Test;
import org.junit.jupiter.api.extension.ExtendWith;
import org.mockito.InjectMocks;
import org.mockito.Mock;
import org.mockito.junit.jupiter.MockitoExtension;

import java.util.List;
import java.util.UUID;

import static org.assertj.core.api.Assertions.assertThat;
import static org.mockito.Mockito.when;

@ExtendWith(MockitoExtension.class)
class ListingImageServiceTest {

    @Mock
    private ListingImageRepository listingImageRepository;

    @Mock
    private ImageStorageService imageStorageService;

    @InjectMocks
    private ListingImageService listingImageService;

    @Test
    void returnsStableProxyUrlForEachImage() {
        UUID listingId = UUID.randomUUID();
        Listing listing = Listing.builder()
                .id(listingId)
                .build();

        ListingImage image = ListingImage.builder()
                .listing(listing)
                .objectKey("listings/abc.jpg")
                .displayOrder(0)
                .build();

        when(listingImageRepository.findByListingIdOrderByDisplayOrderAsc(listingId))
                .thenReturn(List.of(image));
        when(imageStorageService.generatePresignedUrl("listings/abc.jpg", 15))
                .thenReturn("http://localhost:9000/foodrescue-images/listings/abc.jpg?signature");

        List<ListingImageDto> images = listingImageService.getImagesWithUrls(listing, 15);

        assertThat(images).hasSize(1);
        assertThat(images.get(0).getObjectKey()).isEqualTo("listings/abc.jpg");
        assertThat(images.get(0).getUrl())
                .isEqualTo("/api/v1/images/view/listings/abc.jpg");
        assertThat(images.get(0).getPresignedUrl())
                .contains("localhost:9000");
    }
}
