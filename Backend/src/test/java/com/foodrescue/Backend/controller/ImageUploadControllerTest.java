package com.foodrescue.Backend.controller;

import com.foodrescue.Backend.config.ImageConfig;
import com.foodrescue.Backend.service.storage.ImageStorageService;
import com.foodrescue.Backend.service.storage.ImageStorageService.StoredImage;
import org.junit.jupiter.api.Test;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.setup.MockMvcBuilders;

import java.io.ByteArrayInputStream;

import static org.mockito.Mockito.mock;
import static org.mockito.Mockito.when;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.get;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.content;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

class ImageUploadControllerTest {

    @Test
    void streamsImageByNestedObjectKey() throws Exception {
        ImageStorageService storage = mock(ImageStorageService.class);
        byte[] bytes = new byte[]{1, 2, 3};

        when(storage.loadImage("listings/abc.jpg"))
                .thenReturn(new StoredImage(
                        new ByteArrayInputStream(bytes),
                        "image/jpeg"
                ));

        ImageUploadController controller =
                new ImageUploadController(storage, new ImageConfig());

        MockMvc mockMvc = MockMvcBuilders
                .standaloneSetup(controller)
                .build();

        mockMvc.perform(get("/api/v1/images/view/listings/abc.jpg"))
                .andExpect(status().isOk())
                .andExpect(content().contentType("image/jpeg"))
                .andExpect(content().bytes(bytes));
    }

    @Test
    void returnsNotFoundForMissingObject() throws Exception {
        ImageStorageService storage = mock(ImageStorageService.class);

        when(storage.loadImage("listings/missing.jpg"))
                .thenThrow(new RuntimeException("object does not exist"));

        ImageUploadController controller =
                new ImageUploadController(storage, new ImageConfig());

        MockMvc mockMvc = MockMvcBuilders
                .standaloneSetup(controller)
                .build();

        mockMvc.perform(get("/api/v1/images/view/listings/missing.jpg"))
                .andExpect(status().isNotFound());
    }
}
