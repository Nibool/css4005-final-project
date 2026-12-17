# Architecture Decision Records

## ADR-1: One NAT Gateway for both zones
**Context:** Budget is $25/month; a NAT Gateway costs about $0.045/h plus data. **Decision:** one NAT in public-a. **Alternatives:** one NAT per zone. **Consequences:** about half the NAT cost; if zone A fails, private nodes in zone B lose outbound internet (inbound traffic and already running pods keep working). Accepted for a student budget.

## ADR-2: k3s-fixed-3-nodes, scaling at pod level, ALB to Traefik on every node
**Context:** variant fixes the cluster type: 1 server + 2 agents over 2 zones. **Decision:** the ALB targets port 80 on all 3 nodes; k3s ServiceLB publishes Traefik on port 80 of each node; the HPA scales pods, node capacity is fixed. **Alternatives:** EKS (not available in Learner Lab), NodePort. **Consequences:** simple, no controllers; the single control-plane node is a single point of failure for the API (running pods continue serving if it dies).

## ADR-3: MySQL with async GTID replication, manual failover
**Context:** self-hosted DB, RPO 4 h, RTO 4 h. **Decision:** primary in zone A, read-only replica in zone B, GTID auto-positioning, failover by script (stop primary, promote replica, repoint app). **Alternatives:** semi-sync replication, group replication/InnoDB Cluster. **Consequences:** few seconds of possible data loss, far below RPO; manual promotion is acceptable for an RTO of 4 h and the drill finishes in minutes.

## ADR-4: Self-signed certificate on the ALB, secrets in SSM Parameter Store
**Context:** no domain; Learner Lab forbids creating IAM roles. **Decision:** a self-signed cert imported into ACM for HTTPS; secrets are SecureString parameters in SSM Parameter Store read by the nodes with LabInstanceProfile. **Consequences:** browsers show a warning (a real domain plus an ACM-issued cert fixes it). With LabRole, nodes can read all parameters; the least-privilege policy I would use in a real account is in the report.

## ADR-5: Scheduled peaks via cron-driven HPA minimum
**Context:** traffic_pattern = scheduled-peaks, nodes are fixed. **Decision:** cron on the server raises the HPA minReplicas to 4 at 09:00 Almaty time and lowers it to 2 at 18:00; the HPA (60% CPU) handles anything above. **Consequences:** capacity is ready before the peak; no node scaling, which the cluster variant does not have.
