# CSS4005 Final Project Report

## 0. Cover
| | |
|---|---|
| Student | Omirgali Duman, ID: FILL_ME |
| Course / stream | CSS4005-ENG-FILL_ME |
| Track | AWS Learner Lab |
| Region / zones | us-east-1, zones FILL_ME (a and b) |
| Repository | https://github.com/FILL_ME/css4005-final-project |
| Demo video | FILL_ME (if torn down) |
| Submission date | FILL_ME |

## 1. Variant applied
| Field | My value | Where it is applied |
|---|---|---|
| theme | Club budgets | `APP_NAME` in terraform.tfvars -> k8s/app.yaml ConfigMap; screenshot of home page |
| resource_prefix | ci-duman-omirgali-7469 | every resource name + `Project` tag (provider default_tags in terraform/main.tf); console screenshot |
| vpc_cidr | 10.153.0.0/16 | terraform/network.tf, subnet plan in section 3 |
| traffic_pattern | scheduled-peaks | cron on k3s-server raises HPA minReplicas at peak (scripts/node.sh.tftpl) + HPA; load test |
| rpo | 4 h | logical backup every 3 h (scripts/db.sh.tftpl cron), snapshots every 3 h, GTID replica |
| rto | 4 h | restore test and failover drill timings (section 7) |
| monthly_budget_usd | 25 | Learner Lab spend counter screenshot (Budgets not available in the lab) |
| db_engine | mysql | db-primary + db-replica, MySQL 8.0 |
| clickhouse_required | no | no ClickHouse node |
| cluster | k3s-fixed-3-nodes | 1 server + 2 agents from launch templates (terraform/compute.tf) |
| hpa_cpu_target | 60 | k8s/app.yaml HorizontalPodAutoscaler |
| password_min_length | 15 | validate_password.length (scripts/db.sh.tftpl), PASSWORD_MIN_LENGTH, tests/test_policy.py |
| password_require_symbol | no | validate_password.special_char_count=0, PASSWORD_REQUIRE_SYMBOL=no |
| alert_cpu_pct | 80 | terraform/monitoring.tf `cpu` alarms |
| alert_5xx_per_min | 20 | terraform/monitoring.tf `errors` alarm |
| backup_retention_days | 7 | S3 lifecycle (backups/) + snapshot.sh deletes snapshots older than 7 days |

## 2. Architecture
### 2.1 Diagram
FILL_ME: insert the diagram (draw it in diagrams.net from README.md; show zones, subnets with CIDRs, ALB, 3 nodes, DB primary/replica, NAT, S3, ECR, SSM, CloudWatch, GitHub Actions).
### 2.2 Shared responsibility
AWS is responsible for the physical data centres, the hypervisor, the network backbone and the managed services we use (S3, ALB, NAT Gateway, ECR, SSM, CloudWatch). I am responsible for the guest OS patching (unattended-upgrades), the Kubernetes cluster, security groups, IAM usage, secrets, the data in S3 and the whole database: installation, replication, backups, restore, failover and password policy. Self-hosting MySQL moves all database operations from AWS to me.
### 2.3 ADRs
See docs/adr/ADRs.md (5 ADRs: single NAT, k3s ingress path, MySQL replication/failover, TLS and secrets in the lab, scheduled peaks). FILL_ME: paste them here.

## 3. Networking
| Tier | Zone | CIDR | Route table |
|---|---|---|---|
| public-a / public-b | a / b | 10.153.0.0/24, 10.153.1.0/24 | 0.0.0.0/0 -> IGW |
| app-a / app-b | a / b | 10.153.10.0/24, 10.153.11.0/24 | 0.0.0.0/0 -> NAT |
| db-a / db-b | a / b | 10.153.20.0/24, 10.153.21.0/24 | 0.0.0.0/0 -> NAT |

| SG | Source | Port | Why |
|---|---|---|---|
| alb | 0.0.0.0/0 | 80, 443 | public entry; 80 only redirects to 443 |
| app | alb SG | 80 | Traefik on nodes, only from the load balancer |
| app | app SG | all | k3s node-to-node traffic (API 6443, flannel) |
| db | app SG | 3306 | pods talk to MySQL |
| db | db SG | 3306 | replica connects to primary |

Second layer: NACL on the DB subnets: allow 3306 from the four private subnets, explicit deny 3306 from 0.0.0.0/0, allow ephemeral ports for return traffic. Evidence: FILL_ME (screenshots of SGs, NACL, route tables; DB has no public IP; `nc` test).

## 4. Compute, Linux and the Kubernetes cluster
Launch templates (aws_launch_template in terraform/compute.tf) for k3s-server, k3s-agent-1/2, db-primary, db-replica; startup scripts scripts/node.sh.tftpl and scripts/db.sh.tftpl. No SSH: access by SSM Session Manager / Run Command (scripts/ssm.sh). Volumes encrypted, IMDSv2 required, unattended-upgrades installed. Evidence: FILL_ME (`ss -tulpn`, `systemctl status`).
Cluster: k3s, server in app-a, agents in app-b and app-a (token from SSM, never in code). Evidence: FILL_ME (`kubectl get nodes -L topology.kubernetes.io/zone`).
Workload (k8s/app.yaml): 2 replicas, requests 100m/128Mi, limits 500m/256Mi, liveness /healthz, readiness /readyz, runAsUser 10001, topologySpreadConstraints over the zone label, Service + Ingress (Traefik), ConfigMap for settings, Secret created by scripts/deploy.sh from SSM at deploy time, HPA 60% CPU, min 2 max 8, rolling update maxUnavailable 0 with a 10 s preStop sleep.
Rolling update / rollback / node-zone drill: FILL_ME (outputs from RUNBOOK section 6).

## 5. Load balancing and auto scaling
ALB in public-a/b, HTTP 80 redirects to HTTPS 443, target group on port 80 of the three nodes, health check `/readyz`. Pod scaling: HPA; node level: fixed capacity plan (3 nodes: 2 vCPU + 2 x 2 vCPU, enough for 8 pods of 500m limit at most), peaks handled by a scheduled raise of the HPA minimum (09:00-18:00 Almaty time). Load test: ApacheBench `ab -k -t 240 -c 100`, graphs FILL_ME. Self-healing: FILL_ME. HTTPS: self-signed certificate imported into ACM (browser warning; a real domain + ACM certificate would remove it).

## 6. Storage
Bucket ci-duman-omirgali-7469-files-ACCOUNT: versioning, SSE-S3 encryption, Block Public Access, lifecycle (backups/ expire after 7 days; items/ to STANDARD_IA after 30 days; noncurrent versions expire). Presigned URL 60 s: FILL_ME. DB data on a separate encrypted 10 GB gp3 volume mounted on /var/lib/mysql; snapshots every 3 h by scripts/snapshot.sh, retention 7 days: FILL_ME (snapshot list).

## 7. Self-hosted database
MySQL 8.0 on Ubuntu 24.04, primary in zone a (10.153.20.10), replica in zone b (10.153.21.10), asynchronous GTID replication, replica read-only. FILL_ME: replication status output.
Roles: admin (all on campus, not used by the app), app_rw (SELECT/INSERT/UPDATE/DELETE), app_ro (SELECT). Denied actions: FILL_ME.
Password policy: validate_password component, length 15, policy MEDIUM, special chars not required; weak password rejected: FILL_ME; `/api/admin/check-password`: FILL_ME.
Backups: mysqldump every 3 h to S3 plus EBS snapshots every 3 h -> maximum loss about 3 h < RPO 4 h.
Restore test: FILL_ME seconds vs RTO 4 h. Failover drill: FILL_ME seconds, data loss FILL_ME rows vs RPO 4 h.
| | Self-hosted MySQL (mine) | RDS MySQL |
|---|---|---|
| Backups | my cron + snapshots, I test restores | automated, point-in-time recovery |
| Patching | me (apt, unattended-upgrades) | AWS maintenance windows |
| Failover | manual script, minutes | Multi-AZ automatic, 1-2 min |
| Monitoring | my metrics.sh + CloudWatch agent | built in |
| Cost | 2 x t3.small + EBS, cheaper | roughly 2-3x for Multi-AZ |
| Effort | high | low |
Conclusion: RDS for production teams without a DBA; self-hosting when cost or control matters or to learn how it works.

## 8. Identity and secrets
Learner Lab forces LabRole / LabInstanceProfile. Secrets (db_admin, db_app_rw, db_app_ro, db_repl, secret_key, k3s_token) are SSM Parameter Store SecureString (Secrets Manager fallback documented); nodes read them at boot/deploy; the pod gets them as files /secrets/DB_PASSWORD and /secrets/SECRET_KEY (`*_FILE` variables). Passwords come from random_password; Terraform state contains them, so state is local, not committed (.gitignore) and I destroy it after grading.
Least-privilege policy I would attach in a real account (app nodes):
```json
{"Version":"2012-10-17","Statement":[
 {"Effect":"Allow","Action":["ssm:GetParameter"],"Resource":"arn:aws:ssm:us-east-1:ACCOUNT:parameter/ci-duman-omirgali-7469/*"},
 {"Effect":"Allow","Action":["s3:GetObject","s3:PutObject"],"Resource":"arn:aws:s3:::ci-duman-omirgali-7469-files-ACCOUNT/items/*"},
 {"Effect":"Allow","Action":["s3:ListBucket"],"Resource":"arn:aws:s3:::ci-duman-omirgali-7469-files-ACCOUNT"},
 {"Effect":"Allow","Action":["ecr:GetAuthorizationToken"],"Resource":"*"},
 {"Effect":"Allow","Action":["ecr:BatchGetImage","ecr:GetDownloadUrlForLayer"],"Resource":"arn:aws:ecr:us-east-1:ACCOUNT:repository/ci-duman-omirgali-7469-app"},
 {"Effect":"Allow","Action":["logs:CreateLogStream","logs:PutLogEvents"],"Resource":"arn:aws:logs:us-east-1:ACCOUNT:log-group:/ci-duman-omirgali-7469/*"}]}
```
DB nodes would additionally get s3:PutObject on backups/*, ec2:CreateSnapshot/DeleteSnapshot and cloudwatch:PutMetricData. Rotation plan: set a new app_rw password in MySQL (`ALTER USER ... IDENTIFIED BY`), update the SSM parameter, run `deploy.sh` (rolling restart picks up the new secret) with zero downtime. Not done (stretch). Proof no secrets in git: gitleaks CI run FILL_ME.

## 9. Containers and CI/CD
Dockerfile: multi-stage, non-root user 10001, healthcheck. ECR repository with scan on push and immutable tags (git SHA). Pipeline (.github/workflows/ci.yml): ruff, pytest, gitleaks, terraform fmt/validate, Trivy config, build, Trivy image (fail on CRITICAL); deploy job (when repo variable DEPLOY=yes) pushes to ECR and runs scripts/deploy.sh on the server via SSM; deploy.sh waits for `kubectl rollout status` and runs `rollout undo` on failure. Screenshots of green and failed run: FILL_ME. CI auth: short-lived Learner Lab credentials in GitHub Secrets because OIDC needs IAM roles that the lab does not allow.

## 10. Security checks
| Check | Tool | Finding | Severity | Status |
|---|---|---|---|---|
| Secret scan | gitleaks | FILL_ME | | |
| Image scan | Trivy + ECR | FILL_ME | | |
| IaC scan | Trivy config | FILL_ME (e.g. ALB open to 0.0.0.0/0 by design; egress all) | | accepted + why |
| Password policy | DB + app + CI test | enforced, test in tests/test_policy.py | | fixed |
| Network review | manual | only ALB has 0.0.0.0/0 inbound (80/443) | | ok |
| Storage review | manual | BPA on, SSE on, EBS encrypted | | ok |
| IAM review | manual | LabRole is broader than needed (lab limit), ideal policy in section 8 | medium | accepted (lab) |
| TLS | manual | self-signed cert on ALB | low | accepted (no domain) |

## 11. Infrastructure as Code
Files in terraform/: main, network, storage, secrets, compute, monitoring (one directory, split by area, not Terraform modules: accepted gap). Variant values in terraform.tfvars (no secrets). State: local, ignored by git. CI runs fmt -check and validate. destroy -> apply: FILL_ME minutes.

## 12. Monitoring and logging
Dashboard ci-duman-omirgali-7469: LB requests/5xx/latency, node CPU and memory, HPA replicas and pod restarts, DB replication lag/connections/disk, plus a Logs Insights widget with app rate/errors/p95 computed from the JSON request logs (not from /metrics: accepted gap). Alarms: CPU > 80% (each node), 5xx > 20/min, unhealthy targets, replication lag; SNS e-mail. One firing and resolving: FILL_ME. Logs: Fluent Bit DaemonSet -> /ci-duman-omirgali-7469/app; DB error log via CloudWatch agent -> /ci-duman-omirgali-7469/db. Saved query by request_id: FILL_ME.

## 13. High availability, Well-Architected and cost
Zone drill: FILL_ME. Well-Architected (one paragraph each, with evidence): FILL_ME for operational excellence (Terraform, runbook, CI), security (SG chaining, encryption, secrets), reliability (2 zones, replica, probes, HPA), performance efficiency (HPA, right-sized t3), cost optimization (single NAT, t3.small, S3 lifecycle, destroy after use), sustainability (small instances, destroy when idle).
Cost: Pricing Calculator estimate FILL_ME; actual lab spend FILL_ME; budget cap $25 (lab spend counter). Optimizations: single NAT, small instances, lifecycle to IA, tear down between sessions. Teardown proof: FILL_ME.

## 14. Reflection
FILL_ME: hardest problem. Next steps: Terraform modules, OIDC, automated failover. Sources and tools: AWS and k3s documentation; Claude (AI assistant) used to draft Terraform, scripts and this report skeleton, which I reviewed and tested.
