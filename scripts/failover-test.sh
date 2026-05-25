#!/bin/bash
# ─────────────────────────────────────────────────────────────────────────────
# failover-test.sh — Simulate EC2 instance failure and measure RTO
#
# Usage:
#   chmod +x scripts/failover-test.sh
#   ./scripts/failover-test.sh <ALB_DNS_NAME> <ASG_NAME> [AWS_REGION]
#
# What it does:
#   1. Identifies running instances in the ASG
#   2. Terminates one instance via AWS CLI
#   3. Polls the ALB endpoint every second, recording when service is restored
#   4. Reports the measured RTO
# ─────────────────────────────────────────────────────────────────────────────

set -euo pipefail

ALB_DNS="${1:?Usage: $0 <ALB_DNS_NAME> <ASG_NAME> [REGION]}"
ASG_NAME="${2:?Usage: $0 <ALB_DNS_NAME> <ASG_NAME> [REGION]}"
REGION="${3:-ap-south-1}"
ENDPOINT="http://${ALB_DNS}/health"

echo "================================================"
echo "  HA Cloud App — EC2 Failover Test"
echo "================================================"
echo "ALB Endpoint : $ENDPOINT"
echo "ASG Name     : $ASG_NAME"
echo "Region       : $REGION"
echo ""

# Step 1: Get a running instance ID from the ASG
echo "→ Fetching instance IDs from ASG..."
INSTANCE_ID=$(aws autoscaling describe-auto-scaling-groups \
  --auto-scaling-group-names "$ASG_NAME" \
  --region "$REGION" \
  --query 'AutoScalingGroups[0].Instances[?LifecycleState==`InService`] | [0].InstanceId' \
  --output text)

if [ -z "$INSTANCE_ID" ] || [ "$INSTANCE_ID" = "None" ]; then
  echo "ERROR: No InService instances found in ASG $ASG_NAME"
  exit 1
fi

echo "→ Target instance for termination: $INSTANCE_ID"
echo ""

# Step 2: Confirm service is healthy before starting
echo "→ Pre-test health check..."
HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" "$ENDPOINT" || echo "000")
if [ "$HTTP_CODE" != "200" ]; then
  echo "ERROR: Service is not healthy before test (HTTP $HTTP_CODE). Aborting."
  exit 1
fi
echo "   Service is healthy (HTTP 200) ✓"
echo ""

# Step 3: Terminate the instance
echo "→ Terminating instance $INSTANCE_ID at $(date '+%H:%M:%S.%3N')..."
FAILURE_TIME=$(date +%s%3N)
aws ec2 terminate-instances \
  --instance-ids "$INSTANCE_ID" \
  --region "$REGION" \
  --output text > /dev/null

echo "   Termination command sent."
echo ""

# Step 4: Poll endpoint every second until it returns 200
echo "→ Polling $ENDPOINT every second..."
echo "   (Measuring time until service is fully restored)"
echo ""

FAIL_DETECTED=false
RECOVERY_TIME=""

for i in $(seq 1 180); do
  sleep 1
  HTTP_CODE=$(curl -s -o /dev/null -w "%{http_code}" --max-time 3 "$ENDPOINT" || echo "000")
  ELAPSED_MS=$(( $(date +%s%3N) - FAILURE_TIME ))
  ELAPSED_S=$(echo "scale=1; $ELAPSED_MS/1000" | bc)

  if [ "$HTTP_CODE" = "200" ]; then
    STATUS="✓ 200"
    if [ "$FAIL_DETECTED" = "true" ] && [ -z "$RECOVERY_TIME" ]; then
      RECOVERY_TIME=$ELAPSED_S
    fi
  else
    STATUS="✗ $HTTP_CODE"
    FAIL_DETECTED=true
  fi

  printf "   T+%5ss  %s\n" "$ELAPSED_S" "$STATUS"

  # After recovery, poll for 10 more seconds to confirm stability
  if [ -n "$RECOVERY_TIME" ] && [ "$i" -gt "$(echo "$RECOVERY_TIME + 10" | bc | cut -d. -f1)" ]; then
    break
  fi
done

echo ""
echo "================================================"
echo "  Test Results"
echo "================================================"
if [ -n "$RECOVERY_TIME" ]; then
  echo "  ✓ Service restored after ${RECOVERY_TIME} seconds"
  echo "  RTO = ${RECOVERY_TIME}s"
  if (( $(echo "$RECOVERY_TIME < 30" | bc -l) )); then
    echo "  ✓ PASS — Within 30-second target"
  else
    echo "  ✗ FAIL — Exceeded 30-second target"
  fi
else
  echo "  ✗ Service did NOT recover within 3 minutes"
fi
echo "================================================"
