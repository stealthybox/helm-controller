#!/bin/bash
set -e
CTX="--context kind-hr-postrender-3"
ATTEMPT=$1

echo ""
echo "============================================="
echo "  VERIFICATION ATTEMPT #${ATTEMPT}"
echo "============================================="

# Helper to show observedGeneration details
show_obsgen() {
  local PREFIX="$1"
  local GEN OBSGEN READY_OBSGEN RELEASED_OBSGEN READY_STATUS READY_MSG
  GEN=$(kubectl $CTX get helmrelease podinfo -n default -o jsonpath='{.metadata.generation}')
  OBSGEN=$(kubectl $CTX get helmrelease podinfo -n default -o jsonpath='{.status.observedGeneration}')
  READY_OBSGEN=$(kubectl $CTX get helmrelease podinfo -n default -o jsonpath='{.status.conditions[?(@.type=="Ready")].observedGeneration}')
  RELEASED_OBSGEN=$(kubectl $CTX get helmrelease podinfo -n default -o jsonpath='{.status.conditions[?(@.type=="Released")].observedGeneration}')
  READY_STATUS=$(kubectl $CTX get helmrelease podinfo -n default -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')
  READY_MSG=$(kubectl $CTX get helmrelease podinfo -n default -o jsonpath='{.status.conditions[?(@.type=="Ready")].message}' | cut -c1-80)
  echo "  ${PREFIX} gen=${GEN} status.obsGen=${OBSGEN} Ready.obsGen=${READY_OBSGEN} Released.obsGen=${RELEASED_OBSGEN} Ready=${READY_STATUS} msg=${READY_MSG}"
}

# Step 0: Reset to clean baseline
echo "[$(date +%H:%M:%S)] Resetting to clean baseline..."
kubectl $CTX apply -f - <<'EOF'
apiVersion: source.toolkit.fluxcd.io/v1
kind: OCIRepository
metadata:
  name: podinfo
spec:
  interval: 5m0s
  insecure: true
  url: oci://hr-postrender-registry:5000/charts/podinfo
  layerSelector:
    mediaType: "application/vnd.cncf.helm.chart.content.v1.tar+gzip"
    operation: copy
  ref:
    semver: "6.10.1"
---
apiVersion: helm.toolkit.fluxcd.io/v2
kind: HelmRelease
metadata:
  name: podinfo
  namespace: default
spec:
  interval: 5m
  timeout: 2m
  chartRef:
    kind: OCIRepository
    name: podinfo
  install:
    timeout: 2m
    remediation:
      retries: 0
  upgrade:
    timeout: 90s
    remediation:
      retries: 0
  postRenderers:
    - kustomize:
        patches:
          - target:
              kind: Deployment
              name: podinfo
            patch: |
              - op: add
                path: /metadata/labels/custom-label
                value: "before"
  values:
    replicaCount: 2
    image:
      repository: ghcr.io/stefanprodan/podinfo
      tag: 6.10.1
    ui:
      message: "baseline-${ATTEMPT}"
    hooks:
      preUpgrade:
        job:
          enabled: true
          sleepSeconds: 20
          exitCode: 0
          hookDeletePolicy: before-hook-creation
          ttlSecondsAfterFinished: 30
EOF

kubectl $CTX wait --for=condition=ready helmrelease/podinfo -n default --timeout=180s >/dev/null 2>&1
BASELINE_LABEL=$(kubectl $CTX get deployment podinfo -n default -o jsonpath='{.metadata.labels.custom-label}')
echo "[$(date +%H:%M:%S)] Baseline ready, label=${BASELINE_LABEL}"
show_obsgen "BASELINE"

# Step 1: Trigger upgrade
kubectl $CTX patch helmrelease podinfo -n default --type='merge' \
  -p="{\"spec\":{\"values\":{\"ui\":{\"message\":\"upgrade-${ATTEMPT}\"}}}}" >/dev/null
echo ""
echo "[$(date +%H:%M:%S)] Upgrade triggered, waiting for action to start..."
for i in $(seq 1 15); do
  MSG=$(kubectl $CTX get helmrelease podinfo -n default -o jsonpath='{.status.conditions[?(@.type=="Ready")].message}')
  if echo "$MSG" | grep -q "Running.*upgrade"; then break; fi
  sleep 1
done
echo "[$(date +%H:%M:%S)] Upgrade running"
show_obsgen "DURING-UPGRADE"

# Step 2: Change postRenderers while upgrade is blocked on hook
sleep 5
kubectl $CTX patch helmrelease podinfo -n default --type='merge' -p='{
  "spec": {
    "postRenderers": [
      {
        "kustomize": {
          "patches": [
            {
              "target": { "kind": "Deployment", "name": "podinfo" },
              "patch": "- op: add\n  path: /metadata/labels/custom-label\n  value: \"after\""
            }
          ]
        }
      }
    ]
  }
}' >/dev/null
echo ""
echo "[$(date +%H:%M:%S)] PostRenderers changed to 'after'"
show_obsgen "AFTER-PR-CHANGE"

# Step 3: Wait for ALL reconciliation cycles to complete (obsGen == gen)
echo ""
echo "[$(date +%H:%M:%S)] Waiting for all reconciliation cycles to complete..."
for i in $(seq 1 120); do
  GEN=$(kubectl $CTX get helmrelease podinfo -n default -o jsonpath='{.metadata.generation}')
  OBSGEN=$(kubectl $CTX get helmrelease podinfo -n default -o jsonpath='{.status.observedGeneration}')
  READY=$(kubectl $CTX get helmrelease podinfo -n default -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')
  if [ "$GEN" = "$OBSGEN" ] && [ "$READY" = "True" ]; then
    echo "[$(date +%H:%M:%S)] All cycles complete (gen=${GEN} obsGen=${OBSGEN})"
    break
  fi
  if [ $((i % 5)) -eq 0 ]; then
    show_obsgen "POLL-${i}"
  fi
  sleep 2
done

# Step 4: Check result
LABEL=$(kubectl $CTX get deployment podinfo -n default -o jsonpath='{.metadata.labels.custom-label}')
echo ""
show_obsgen "FINAL"
echo ""
echo "  RESULT: label=${LABEL}"

if [ "$LABEL" = "after" ]; then
  echo "  >> FIX VERIFIED: postRenderers applied automatically without --force"
else
  echo "  >> STILL BROKEN: label='${LABEL}' instead of 'after'"
fi

echo "============================================="
