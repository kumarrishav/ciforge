package demo;

import java.util.List;
import java.util.Map;
import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RestController;

@SpringBootApplication
@RestController
public class Application {
    record Item(long price, long qty) {}

    static long total(List<Item> items) {
        return items.stream().mapToLong(i -> i.price() * i.qty()).sum();
    }

    @PostMapping("/total")
    Map<String, Long> post(@RequestBody List<Item> items) {
        return Map.of("total", total(items));
    }

    public static void main(String[] args) {
        SpringApplication.run(Application.class, args);
    }
}
