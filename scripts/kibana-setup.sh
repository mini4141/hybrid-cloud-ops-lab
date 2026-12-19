#!/usr/bin/env bash
# Kibana objects through the saved-objects API: a data view over fleet logs and a saved search for errors.
log() { printf '[%s] %s\n' "$(date -u +%H:%M:%S)" "$*" >&2; }
KB="${1:-http://127.0.0.1:15601}"
for _ in $(seq 1 60); do curl -sf "$KB/api/status" >/dev/null && break; sleep 5; done
H=(-H 'kbn-xsrf: true' -H 'Content-Type: application/json')
curl -s -X POST "$KB/api/data_views/data_view" "${H[@]}" -d '{"override":true,"data_view":{"id":"fleet-logs","title":"fleet-logs-*","name":"Fleet logs","timeFieldName":"@timestamp"}}' >/dev/null
curl -s -X POST "$KB/api/saved_objects/search/fleet-errors?overwrite=true" "${H[@]}" -d '{
  "attributes": {"title": "Fleet errors", "columns": ["fleet_host", "service", "message"], "sort": [["@timestamp", "desc"]],
    "kibanaSavedObjectMeta": {"searchSourceJSON": "{\"query\":{\"query\":\"level:error\",\"language\":\"kuery\"},\"filter\":[],\"indexRefName\":\"kibanaSavedObjectMeta.searchSourceJSON.index\"}"}},
  "references": [{"name": "kibanaSavedObjectMeta.searchSourceJSON.index", "type": "index-pattern", "id": "fleet-logs"}]}' >/dev/null
log "Kibana: data view fleet-logs and saved search 'Fleet errors'"
