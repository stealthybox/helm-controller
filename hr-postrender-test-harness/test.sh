set -x

TEST_NAME="${1:-podinfo}"
CHECK_VALUE="${2:-cpu}"

check_diff() {
    helm get manifest -n "${TEST_NAME}" podinfo | grep "${CHECK_VALUE}" 
    kubectl describe hr -n "${TEST_NAME}" podinfo | grep "${CHECK_VALUE}"
}

hr_status() {
    kubectl describe hr -n "${TEST_NAME}" podinfo | rg 'Generation|History|Revision|Digest|Type|Reason|Status|Message'
}

# kubectl apply -f "${TEST_NAME}"-before-values
# sleep 10
# check_diff
# hr_status

# echo
# echo ---APPLY 0-values ---

kubectl apply -f "${TEST_NAME}"-before
sleep 10
check_diff
hr_status

echo
echo ---APPLY 1---

kubectl apply -f "${TEST_NAME}"-1
hr_status

sleep 2
hr_status
check_diff

echo
echo ---APPLY 2---

kubectl apply -f "${TEST_NAME}"-2
hr_status

sleep 2
hr_status
check_diff

sleep 12
hr_status
check_diff

kubectl logs deployments/helm-controller -n helm-system \
| grep '"namespace":"'"${TEST_NAME}"'"' \
| jq '.reconcileID + " | " + .msg' \
#| grep -E '^.|START'


echo
echo "Checking helm manifest matches HR spec:"
kubectl wait hr/podinfo --for condition=ready
kubectl get hr,po -n podinfo

if helm get manifest -n podinfo podinfo | grep "cpu: 2$"; then
  if kubectl describe hr -n podinfo podinfo | grep "cpu: 2$"; then
    echo "test passed ✅"
  else
    echo "test failed 🔍⚠️"
  fi
else
  echo "test failed 🔍⚠️"
fi
