"""
locustfile.py — Load test for HA Cloud Application
Usage:
    pip install locust
    locust -f scripts/locustfile.py --host http://<ALB_DNS_NAME>
    # Then open http://localhost:8089 to start the test
"""

from locust import HttpUser, task, between
import random


class AppUser(HttpUser):
    """Simulates a user making requests to the HA application."""

    wait_time = between(0.5, 2.0)   # Seconds between requests

    @task(5)
    def homepage(self):
        """Most frequent request — shows load distribution across instances."""
        with self.client.get("/", catch_response=True) as resp:
            if resp.status_code == 200:
                data = resp.json()
                # Track which instance served this request
                instance_id = data.get("served_by", {}).get("instance_id", "unknown")
                resp.success()
            else:
                resp.failure(f"Unexpected status: {resp.status_code}")

    @task(3)
    def health_check(self):
        """Direct health check — validates health endpoint response."""
        with self.client.get("/health", catch_response=True) as resp:
            if resp.status_code == 200:
                resp.success()
            elif resp.status_code == 503:
                resp.failure("Instance reported unhealthy")
            else:
                resp.failure(f"Unexpected status: {resp.status_code}")

    @task(2)
    def db_ping(self):
        """Database connectivity check — validates DB tier health."""
        with self.client.get("/db/ping", catch_response=True) as resp:
            if resp.status_code in (200, 503):
                resp.success()   # 503 is expected during DB failover
            else:
                resp.failure(f"Unexpected status: {resp.status_code}")

    @task(1)
    def instance_info(self):
        """Fetch instance info — reveals AZ-level distribution."""
        self.client.get("/info")
