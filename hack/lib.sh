# wait_job NS JOB TIMEOUT_SECONDS: returns 0 on Complete, 1 on Failed or timeout.
wait_job() {
  local ns=$1 job=$2 t=${3:-600} state=""
  for _ in $(seq "$t"); do
    state=$(kubectl -n "$ns" get "job/$job" -o jsonpath='{range .status.conditions[?(@.status=="True")]}{.type}{" "}{end}')
    case "$state" in *Complete*) return 0 ;; *Failed*) return 1 ;; esac
    sleep 1
  done
  return 1
}
