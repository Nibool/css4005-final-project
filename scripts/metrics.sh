#!/bin/bash
# Publish custom metrics to CloudWatch every minute.
export PATH=$PATH:/snap/bin:/usr/local/bin AWS_DEFAULT_REGION=us-east-1
[ -f /etc/project.env ] && . /etc/project.env
put() { aws cloudwatch put-metric-data --namespace "$PREFIX" --metric-name "$1" --value "$2" "${@:3}"; }
case $1 in
  node) put MemoryUsed "$(free | awk '/Mem:/{printf "%.1f",($2-$7)/$2*100}')" --dimensions "Node=$2" ;;
  cluster)
    put HpaReplicas "$(kubectl get hpa campus -o jsonpath='{.status.currentReplicas}')"
    put PodRestarts "$(kubectl get pods -l app=campus -o jsonpath='{.items[*].status.containerStatuses[0].restartCount}' | awk '{for(i=1;i<=NF;i++)s+=$i}END{print s+0}')" ;;
  db)
    put DbConnections "$(mysql -Nse "SHOW STATUS LIKE 'Threads_connected'" | awk '{print $2}')"
    put DbDiskUsed "$(df --output=pcent /var/lib/mysql | tail -1 | tr -dc 0-9)"
    LAG=$(mysql -e 'SHOW REPLICA STATUS\G' | awk '/Seconds_Behind_Source/{print $2}')
    if [ -n "$LAG" ]; then [ "$LAG" = NULL ] && LAG=9999; put ReplicationLag "$LAG"; fi ;;
esac
