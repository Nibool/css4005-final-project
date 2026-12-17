# Runbook: from zero to evidence (AWS Learner Lab, us-east-1)

Everything runs in WSL/Ubuntu. Replace nothing else than the CHANGE_ME values.

## 0. One-time tools
    sudo snap install terraform --classic
    sudo snap install aws-cli --classic
    sudo apt install -y docker.io git apache2-utils jq && sudo usermod -aG docker $USER   # then reopen the terminal

## 1. Credentials (every time the lab is started)
Learner Lab -> Start Lab -> AWS Details -> Show -> copy the 3 lines into `~/.aws/credentials`:
    [default]
    aws_access_key_id=...
    aws_secret_access_key=...
    aws_session_token=...
Check: `aws sts get-caller-identity`

## 2. Push the repo (the VMs clone it at boot, so it must be public and pushed)
Edit `terraform/terraform.tfvars`: repo_url and alert_email. Then:
    git add -A && git commit -m "platform" && git push

## 3. Build the platform (note the time: this is the "destroy -> apply" timing)
    cd terraform && terraform init && time terraform apply -auto-approve
Wait ~10 min after it finishes (VMs install k3s and MySQL). Check the replica:
    ../scripts/ssm.sh db-replica "mysql -e 'SHOW REPLICA STATUS\G' | grep -E 'Running|Behind'"
    ../scripts/ssm.sh k3s-server "kubectl get nodes -L topology.kubernetes.io/zone"
Confirm the SNS e-mail subscription (link in your mailbox).

## 4. Deploy the app
    cd .. && ./scripts/release.sh
    curl -k $(terraform -chdir=terraform output -raw url)/info
Open the URL in a browser (accept the warning), screenshot with the title "Club budgets".

## 5. Evidence commands (screenshot each; the prefix must be visible)
Network / SG: AWS console -> VPC, Subnets, Route tables, Security groups, Network ACLs.
DB unreachable from internet: `nc -zv -w5 <any public IP of ALB> 3306` fails (ALB listens only on 80/443); the DB has no public IP.
DB unreachable from public tier: there is no VM in the public tier; show the db SG allows only the app and db SGs and the NACL denies 3306 from 0.0.0.0/0.
Hardening: `./scripts/ssm.sh db-primary "ss -tulpn; systemctl status mysql --no-pager"` and the same for k3s-server.
Cluster: `./scripts/ssm.sh k3s-server "kubectl get nodes -L topology.kubernetes.io/zone; kubectl get pods -o wide; kubectl get hpa; kubectl rollout history deploy/campus"`
S3: console -> bucket -> Properties/Management; presigned URL:
    curl -k -X POST $URL/api/items -H 'content-type: application/json' -d '{"title":"Budget 2026"}'
    echo hello > a.txt; curl -k -F file=@a.txt $URL/api/items/1/attachment
    curl -skI $URL/api/items/1/attachment | grep -i location     # presigned URL, expires in 60 s
    (open the URL: works; wait 70 s: AccessDenied)
Snapshots: `./scripts/ssm.sh db-primary "PREFIX=ci-duman-omirgali-7469 /opt/app/scripts/snapshot.sh"` then console -> EC2 -> Snapshots.
Backup + restore test: `./scripts/ssm.sh db-primary "BUCKET=<bucket> /opt/app/scripts/backup.sh"` then `./scripts/ssm.sh db-primary "/opt/app/scripts/restore-test.sh"` (shows duration; RTO is 4 h).
Roles + denied actions (run on db-primary, H is its own IP):
    H=$(hostname -I | awk '{print $1}'); P=$(aws ssm get-parameter --name /ci-duman-omirgali-7469/db_app_ro --with-decryption --query Parameter.Value --output text)
    mysql -uapp_ro -p"$P" -h $H campus -e "INSERT INTO items(title,description,created_at) VALUES('x','',NOW())"   # denied
    (same with app_rw and `DROP TABLE items` -> denied; admin is not used by the app)
Weak password rejected: `mysql -e "CREATE USER t@'%' IDENTIFIED BY 'short1'"` -> error; and
    curl -sk -X POST $URL/api/admin/check-password -H 'content-type: application/json' -d '{"password":"short"}'
Logs: CloudWatch -> Logs Insights -> group /ci-duman-omirgali-7469/app, query:
    fields @timestamp, msg, status, duration_ms | filter request_id = "PASTE_ID" | sort @timestamp
(get an id from `curl -sk -D- $URL/info | grep -i x-request-id`). Save the query.
Dashboard: CloudWatch -> Dashboards -> ci-duman-omirgali-7469.

## 6. Drills
Rolling update + rollback: change the title in app/main.py home(), commit, push, `./scripts/release.sh`; while it runs: `while true; do curl -sko /dev/null -w '%{http_code}\n' $URL/readyz; sleep 0.5; done` (all 200). Rollback: `./scripts/ssm.sh k3s-server "kubectl rollout undo deploy/campus; kubectl rollout history deploy/campus"`.
Load test + HPA: `ab -k -t 240 -c 100 $URL/info` while `./scripts/ssm.sh k3s-server "kubectl get hpa; kubectl get pods"` (repeat). Scheduled peak: `./scripts/ssm.sh k3s-server "kubectl patch hpa campus -p '{\"spec\":{\"minReplicas\":4}}'"`.
Pod kill: `./scripts/ssm.sh k3s-server "kubectl delete pod -l app=campus --wait=false"` (site keeps answering).
Zone/node drill: `./scripts/ssm.sh k3s-server "kubectl drain k3s-agent-1-name --ignore-daemonsets --delete-emptydir-data"` (get the node name from `kubectl get nodes`; agent-1 is the only node in zone b), then curl keeps returning 200, then `kubectl uncordon`. Also stop one agent in the EC2 console.
Alert firing: `ab -k -t 120 -c 200 $URL/nonexistent` is 404, not 5xx; instead stop the DB: `./scripts/ssm.sh db-primary "systemctl stop mysql"` (readyz returns 503, 5xx alarm fires), then start it again and show OK. Or lower a threshold temporarily.
DB failover: `./scripts/failover.sh` (prints seconds). Check data: `curl -sk $URL/api/items`.

## 7. Cost and teardown
Console: Learner Lab spend counter (screenshot). Pricing Calculator: 5 x t3 instances, 1 NAT, 1 ALB, 5 EBS volumes, 24/7.
Teardown (after grading) and proof: `cd terraform && terraform destroy -auto-approve`, then screenshot of the EC2/VPC consoles empty.
