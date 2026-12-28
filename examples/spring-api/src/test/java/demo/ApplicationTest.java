package demo;

import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.post;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.jsonPath;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.WebMvcTest;
import org.springframework.test.web.servlet.MockMvc;

@WebMvcTest
class ApplicationTest {
    @Autowired MockMvc mvc;

    @Test
    void addsUpACart() throws Exception {
        mvc.perform(post("/total").contentType("application/json").content("[{\"price\":2,\"qty\":3},{\"price\":1,\"qty\":1}]"))
            .andExpect(jsonPath("$.total").value(7));
    }
}
