package com.foodrescue.Backend.controller;

import com.foodrescue.Backend.config.ImageConfig;
import com.foodrescue.Backend.entity.User;
import com.foodrescue.Backend.exception.GlobalExceptionHandler;
import com.foodrescue.Backend.service.CurrentUserService;
import com.foodrescue.Backend.service.ListingImageService;
import com.foodrescue.Backend.service.storage.ImageStorageService;
import com.foodrescue.Backend.service.storage.ImageStorageService.StoredImage;
import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.mock.web.MockMultipartFile;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.io.ByteArrayInputStream;
import java.util.UUID;

import static org.mockito.ArgumentMatchers.anyString;
import static org.mockito.ArgumentMatchers.eq;
import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.never;
import static org.mockito.Mockito.verify;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.delete;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.multipart;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

class ImageUploadControllerTest {

    private ImageStorageService storage;
    private CurrentUserService currentUserService;
    private ListingImageService listingImageService;
    private MockMvc mockMvc;

    private final UUID userId = UUID.randomUUID();
    private final UUID otherUserId = UUID.randomUUID();

    @BeforeEach
    void setUp() {
        storage = mock(ImageStorageService.class);
        currentUserService = mock(CurrentUserService.class);
        listingImageService = mock(ListingImageService.class);

        User user = User.builder()
                .id(userId)
                .email("donor@example.com")
                .role(User.Role.DONOR)
                .fullName("Donor")
                .build();
        when(currentUserService.getCurrentUser()).thenReturn(user);

        ImageUploadController controller = new ImageUploadController(
                storage, new ImageConfig(), currentUserService, listingImageService);

        mockMvc = MockMvcBuilders
                .standaloneSetup(controller)
                .setControllerAdvice(new GlobalExceptionHandler())
                .build();
    }

    @Test
    void streamsImageByNestedObjectKey() throws Exception {
        byte[] bytes = new byte[]{1, 2, 3};

        when(storage.loadImage("listings/abc.jpg"))
                .thenReturn(new StoredImage(
                        new ByteArrayInputStream(bytes),
                        "image/jpeg"
                ));

        mockMvc.perform(get("/api/v1/images/view/listings/abc.jpg"))
                .andExpect(status().isOk())
                .andExpect(content().contentType("image/jpeg"))
                .andExpect(content().bytes(bytes));
    }

    @Test
    void returnsNotFoundForMissingObject() throws Exception {
        when(storage.loadImage("listings/missing.jpg"))
                .thenThrow(new RuntimeException("object does not exist"));

        mockMvc.perform(get("/api/v1/images/view/listings/missing.jpg"))
                .andExpect(status().isNotFound());
    }

    @Test
    void uploadScopesObjectKeyToTheCurrentUser() throws Exception {
        MockMultipartFile file = new MockMultipartFile(
                "file", "photo.jpg", "image/jpeg", new byte[]{1, 2, 3});
        String expectedKey = "listings/" + userId + "/generated.jpg";

        when(storage.uploadImage(eq(file), eq("listings/" + userId + "/")))
                .thenReturn(expectedKey);
        when(storage.generatePresignedUrl(expectedKey, 15))
                .thenReturn("http://localhost:9000/food-rescue/" + expectedKey);

        mockMvc.perform(multipart("/api/v1/images/upload")
                        .file(file)
                        .param("folder", "listings"))
                .andExpect(status().isOk())
                .andExpect(jsonPath("$.objectKey").value(expectedKey));
    }

    @Test
    void uploadSanitizesFolderInput() throws Exception {
        MockMultipartFile file = new MockMultipartFile(
                "file", "photo.png", "image/png", new byte[]{1, 2, 3});
        String expectedFolder = "listings/" + userId + "/";

        when(storage.uploadImage(eq(file), eq("listings/" + userId + "/")))
                .thenReturn("listings/" + userId + "/generated.png");

        mockMvc.perform(multipart("/api/v1/images/upload")
                        .file(file)
                        .param("folder", "../listings/"))
                .andExpect(status().isOk());

        verify(storage).uploadImage(file, expectedFolder);
    }

    @Test
    void ownerCanDeleteOwnImage() throws Exception {
        String key = "listings/" + userId + "/abc.jpg";

        mockMvc.perform(delete("/api/v1/images/" + key))
                .andExpect(status().isNoContent());

        verify(listingImageService).removeImageRecords(key);
        verify(storage).deleteImage(key);
    }

    @Test
    void cannotDeleteAnotherUsersImage() throws Exception {
        String key = "listings/" + otherUserId + "/abc.jpg";

        mockMvc.perform(delete("/api/v1/images/" + key))
                .andExpect(status().isForbidden());

        verify(listingImageService, never()).removeImageRecords(anyString());
        verify(storage, never()).deleteImage(anyString());
    }

    @Test
    void cannotDeleteLegacyUnscopedKey() throws Exception {
        mockMvc.perform(delete("/api/v1/images/listings/abc.jpg"))
                .andExpect(status().isForbidden());

        verify(storage, never()).deleteImage(anyString());
    }
}
