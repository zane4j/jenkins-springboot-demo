package com.zane4j.demo.api;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import java.util.Map;
@RestController
@RequestMapping("/api")
public class HelloController {
    @GetMapping("/hello")
    public Map<String, String> hello() {
        return Map.of("application", "jenkins-springboot-demo",
                "message", "Hello from zane4j! CI/CD deployment verified. Version 2.", "status", "ok");
    }
}
