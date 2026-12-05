# AWS deployment (single EC2 instance)

The whole stack runs on one Ubuntu 24.04 `t3.small` in **ap-southeast-2 (Sydney)**, under the same Docker Compose setup as local development. Caddy sits in front and gets a Let's Encrypt certificate automatically.

```
Internet ──443──▶ Caddy ──▶ web (Next.js) ──▶ api (FastAPI + models) ──▶ db (Postgres, local volume)
```

| Resource | Notes |
|---|---|
| EC2 `t3.small`, 30 GB gp3 (encrypted) | ≈ US$19 + $3 per month |
| Elastic IP | ≈ $3.60 per month. Keeps the address, and so the `*.sslip.io` HTTPS name, stable across restarts |
| Security group `pht-web` | 80/443 open to everyone; 22 only from the owner's IP |
| Key pair `pht-deploy` | Private key at `~/.ssh/pht-deploy.pem` on the deploying machine |

All resources are tagged `Project=patient-health-tracker`.

Secrets are generated **on the server** by `setup.sh` into `deploy/aws/.env.prod` (mode 600, git-ignored):
- the Postgres password;
- the JWT secret;
- the site address.

Only Caddy publishes ports. Postgres, the API and the web app are reachable only on the internal Docker network.

## Redeploy after pushing to `main`

```bash
ssh -i ~/.ssh/pht-deploy.pem ubuntu@<elastic-ip> 'cd app && git pull && ./deploy/aws/setup.sh'
```

## Useful commands (on the server, in `~/app`)

```bash
sudo docker compose -f docker-compose.yml -f deploy/aws/docker-compose.prod.yml --env-file deploy/aws/.env.prod ps
sudo docker compose -f docker-compose.yml -f deploy/aws/docker-compose.prod.yml --env-file deploy/aws/.env.prod logs -f api
sudo docker compose -f docker-compose.yml -f deploy/aws/docker-compose.prod.yml --env-file deploy/aws/.env.prod exec db pg_dump -U pht pht > backup.sql
```

## SSH from a new IP
The security group allows SSH only from the IP used at deploy time. To allow your current IP:

```bash
aws ec2 authorize-security-group-ingress --region ap-southeast-2 --group-name pht-web \
  --protocol tcp --port 22 --cidr "$(curl -s https://checkip.amazonaws.com)/32"
```

## Tear down (stops all charges)

```bash
export AWS_REGION=ap-southeast-2
IID=$(aws ec2 describe-instances --filters Name=tag:Project,Values=patient-health-tracker Name=instance-state-name,Values=running,stopped \
  --query 'Reservations[].Instances[].InstanceId' --output text)
ALLOC=$(aws ec2 describe-addresses --filters Name=tag:Project,Values=patient-health-tracker --query 'Addresses[].AllocationId' --output text)
aws ec2 terminate-instances --instance-ids $IID && aws ec2 wait instance-terminated --instance-ids $IID
aws ec2 release-address --allocation-id $ALLOC
aws ec2 delete-security-group --group-name pht-web
aws ec2 delete-key-pair --key-name pht-deploy
```

Terminating the instance deletes its disk, including the database. Run `pg_dump` first if you want to keep the data.

## Limits of this setup
- **No high availability:** it's one server. If it fails, restore from a dump or re-seed.
- **No managed backups:** add a nightly `pg_dump` to S3, or move to RDS, for anything beyond a demo.
- **Public demo accounts:** the demo logins on the sign-in page are public, so anyone can view and edit the synthetic records. Re-seed to reset them.
