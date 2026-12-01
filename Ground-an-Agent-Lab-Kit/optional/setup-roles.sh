#!/usr/bin/env bash
# Ground an Agent lab – OPTIONAL trainer/participant setup helper (Azure CLI).
# Creates the storage container, uploads the grounding files and assigns the RBAC roles
# the lab needs. Review before running. Requires: az login, Owner or User Access
# Administrator on the resource group. Fill in the variables below.
set -euo pipefail

RG="<resource-group>"
LOCATION="swedencentral"                 # use a region where your Foundry resource lives
STORAGE="<storageaccountname>"           # existing or new, general-purpose v2
SEARCH="<search-service-name>"           # Basic tier or higher
FOUNDRY="<foundry-resource-name>"        # the Foundry (AI Services) account that holds your project
CONTAINER="hr-docs"

SUB_ID=$(az account show --query id -o tsv)
SEARCH_ID="/subscriptions/$SUB_ID/resourceGroups/$RG/providers/Microsoft.Search/searchServices/$SEARCH"
STORAGE_ID="/subscriptions/$SUB_ID/resourceGroups/$RG/providers/Microsoft.Storage/storageAccounts/$STORAGE"
FOUNDRY_ID="/subscriptions/$SUB_ID/resourceGroups/$RG/providers/Microsoft.CognitiveServices/accounts/$FOUNDRY"
ME=$(az ad signed-in-user show --query id -o tsv)

echo "1) Search service: enable RBAC + keys, and a system-assigned identity"
az search service update -g "$RG" -n "$SEARCH" \
  --auth-options aadOrApiKey --aad-auth-failure-mode http401WithBearerChallenge \
  --identity-type SystemAssigned
SEARCH_MI=$(az search service show -g "$RG" -n "$SEARCH" --query identity.principalId -o tsv)

echo "2) Foundry account system-assigned identity (used by the agent's search connection)"
FOUNDRY_MI=$(az cognitiveservices account show -g "$RG" -n "$FOUNDRY" --query identity.principalId -o tsv)
if [ -z "$FOUNDRY_MI" ] || [ "$FOUNDRY_MI" = "None" ]; then
  az cognitiveservices account identity assign -g "$RG" -n "$FOUNDRY"
  FOUNDRY_MI=$(az cognitiveservices account show -g "$RG" -n "$FOUNDRY" --query identity.principalId -o tsv)
fi

assign () { az role assignment create --assignee-object-id "$1" --assignee-principal-type "$2" --role "$3" --scope "$4" -o none && echo "   + $3"; }

echo "3) Roles for YOU (run the Import data wizard, use Search explorer)"
assign "$ME" User "Search Service Contributor"     "$SEARCH_ID"
assign "$ME" User "Search Index Data Contributor"  "$SEARCH_ID"
assign "$ME" User "Search Index Data Reader"       "$SEARCH_ID"
assign "$ME" User "Storage Blob Data Contributor"  "$STORAGE_ID"

echo "4) Roles for the SEARCH SERVICE identity (read blobs, call the embedding model)"
assign "$SEARCH_MI" ServicePrincipal "Storage Blob Data Reader"   "$STORAGE_ID"
assign "$SEARCH_MI" ServicePrincipal "Foundry Project Manager"    "$FOUNDRY_ID"   # older tenants: "Azure AI Project Manager"
assign "$SEARCH_MI" ServicePrincipal "Cognitive Services OpenAI User" "$FOUNDRY_ID"

echo "5) Roles for the FOUNDRY identity (agent's Azure AI Search tool, keyless)"
assign "$FOUNDRY_MI" ServicePrincipal "Search Index Data Contributor" "$SEARCH_ID"
assign "$FOUNDRY_MI" ServicePrincipal "Search Service Contributor"    "$SEARCH_ID"

echo "6) Container + upload grounding files"
az storage container create --account-name "$STORAGE" -n "$CONTAINER" --auth-mode login -o none
az storage blob upload-batch --account-name "$STORAGE" -d "$CONTAINER" -s ../grounding-files --auth-mode login --overwrite -o none

echo "Done. Role assignments can take 5-10 minutes to propagate."
