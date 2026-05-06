package com.saferoute.operator.internal;

import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
@RequestMapping("/internal")
public class HealthController {

  private record HealthResponse(String status, String service) {}

  @GetMapping("/health")
  public ResponseEntity<HealthResponse> health() {
    return ResponseEntity.ok(new HealthResponse("ok", "operator-service"));
  }

  @GetMapping("/ready")
  public ResponseEntity<HealthResponse> ready() {
    return ResponseEntity.ok(new HealthResponse("ok", "operator-service"));
  }
}