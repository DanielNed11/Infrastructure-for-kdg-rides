# Infrastructure

Infrastructure scripts and CI configuration for the KdG Rides Integration 4 deployment.

The pipeline is intended to be used by the Spring backend project. The backend project builds, tests, scans, publishes the Docker image, and then runs these infrastructure scripts.

## Architecture

- Google Compute Engine VM runs Nginx and two Docker app containers.
- Nginx terminates HTTPS with a Let's Encrypt certificate from Certbot.
- Nginx proxies traffic to two local containers on `127.0.0.1:8081` and `127.0.0.1:8082`.
- Rolling deployment updates one container at a time and rewrites the Nginx upstream so one healthy backend remains available.
- PostgreSQL runs on Google Cloud SQL and only allows access from the VM public IP.
- DuckDNS points `kdg-rides.duckdns.org` to the reserved VM static IP.

## Scripts

Run from the repository root:

```bash
./scripts/check-env.sh
./scripts/create-vm.sh
./scripts/setup-firewall.sh
./scripts/setup-docker.sh
./scripts/setup-duckdns.sh
./scripts/setup-cloud-sql.sh
./scripts/setup-nginx.sh
./scripts/deploy.sh
```

Manual destroy:

```bash
./scripts/destroy.sh
```

Cloud SQL is kept by default. To delete it too:

```bash
DESTROY_CLOUD_SQL=true ./scripts/destroy.sh
```

## Required GitLab Variables

The backend project needs:

- `GCP_SERVICE_ACCOUNT_KEY` as a File variable
- `INFRA_ENV_FILE` as a File variable
- backend runtime variables such as `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `GOOGLE_MAPS_API_KEY`, `GOOGLE_MAP_ID`, `ORS_API_KEY`, `DE_LIJN_API_KEY`, and `APP_BASE_URL`

GitLab provides the container registry variables used by the pipeline.
