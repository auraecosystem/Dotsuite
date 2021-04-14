kubectl create secret generic api-key \
  --from-literal=api-key="secret" \
  --namespace=staging
