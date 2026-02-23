#!/bin/bash
set -euo pipefail

hr_yaml="${1}"

cat <&0 > all.yaml

echo "
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization
resources:
  - all.yaml

" > kustomization.yaml

cat $hr_yaml | gojq -e --yaml-input --yaml-output '.spec.postRenderers[0].kustomize' >> kustomization.yaml

kustomize build . # && rm all.yaml
