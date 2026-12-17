# Club budgets: production-grade platform on AWS (CSS4005 final project)

FastAPI app "Club budgets" on a k3s cluster (3 nodes, 2 zones), behind an ALB with HTTPS, with a self-hosted MySQL primary + replica, S3 attachments with presigned URLs, secrets in SSM Parameter Store, CI/CD with scans, CloudWatch dashboards, alarms and logs. Everything is Terraform. Resource prefix: `ci-duman-omirgali-7469`.

```
Internet -> ALB (public-a/b, 80->443, TLS) -> Traefik on k3s nodes (app-a/b) -> pods (HPA 60%)
                                              k3s-server(a) agent-1(b) agent-2(a)
pods -> MySQL primary (db-a) --async GTID--> replica (db-b)        pods -> S3 (presigned URLs)
nodes/DB -> NAT (public-a) -> internet; secrets: SSM; logs/metrics: CloudWatch
```
Network 10.153.0.0/16: public 10.153.0.0/24, .1.0/24; app .10.0/24, .11.0/24; db .20.0/24, .21.0/24.

Deploy: see RUNBOOK.md. ADRs: docs/adr/ADRs.md. Report: REPORT.md. Defence notes: DEFENSE.md.
