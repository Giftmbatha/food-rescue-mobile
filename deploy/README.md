# Deploying the backend (Oracle Cloud Always Free VM)

The stack is four containers on one VM: Caddy (TLS + reverse proxy), the Spring Boot
backend image, PostGIS, and RustFS. Only Caddy exposes ports 80/443.

## First-time setup

1. Create an Ubuntu 24.04 ARM (Ampere A1) VM, reserve a public IP, and point your
   domain's A record at it. Open only 80/443 in the security list; restrict SSH to
   your own IP. Add 2-4 GB of swap.
2. Install Docker Engine and the Compose plugin, then clone this repository (or copy
   the `deploy/` directory) to `/opt/food-rescue`.
3. Create the deployment env file:
   ```bash
   cd /opt/food-rescue/deploy
   cp .env.example .env
   chmod 600 .env
   nano .env   # fill in every value
   ```
   `RESEND_API_KEY` and `EMAIL_FROM` are required: the backend refuses to start in
   the `prod` profile without them so password reset codes are never logged to the
   console. `EMAIL_FROM` must be an address on a domain verified in Resend.
4. (Push notifications) Copy the Firebase service-account JSON (Firebase console →
   Project settings → Service accounts → Generate new private key) to
   `deploy/secrets/firebase-service-account.json` and lock it down:
   ```bash
   mkdir -p /opt/food-rescue/deploy/secrets
   chmod 700 /opt/food-rescue/deploy/secrets
   chmod 600 /opt/food-rescue/deploy/secrets/firebase-service-account.json
   ```
   The directory is mounted read-only at `/run/secrets`; never commit the file.
   If it is missing the backend still starts with push disabled and in-app
   notifications keep working.
5. Publish the backend image and start the stack. Normally CI publishes it; until
   then, build it from the repository root and push it from your workstation:
   ```bash
   docker build -t ghcr.io/giftmbatha/food-rescue-backend:latest Backend
   docker push ghcr.io/giftmbatha/food-rescue-backend:latest
   ```
   Then on the VM:
   ```bash
   cd /opt/food-rescue/deploy
   echo "$GHCR_TOKEN" | docker login ghcr.io -u <github-username> --password-stdin
   docker compose pull
   docker compose up -d
   docker compose ps
   ```

## Verifying

```bash
curl -fsS https://<DOMAIN>/actuator/health
docker compose logs -f backend
```

On first boot Liquibase creates the schema (including the PostGIS extension) and
Hibernate validates it with `ddl-auto: validate`. If startup fails on a missing env
var, Liquibase checksum mismatch after schema changes, or validation error, check
`docker compose logs backend`.

The backend log should show `Email transport: Resend` and either
`Push notifications enabled: FCM via Firebase project ...` or a clear
`Push notifications disabled` line if the credentials file is absent. Then test a
password reset from the app and confirm delivery in Resend; test a claim action
and confirm the push arrives on the registered device.

## Local development

Run only the infrastructure locally:

```bash
cd Backend
docker compose up -d       # Postgres (PostGIS) + RustFS; matches localhost:5432 / 9000
```

Then run the backend from IntelliJ or Maven with the environment variables from
`Backend/.env.example` (at minimum `DB_USERNAME`, `DB_PASSWORD`, `JWT_SECRET`).

Reset the local database after a schema baseline change:

```bash
docker compose down -v && docker compose up -d
```

## Updating

```bash
docker compose pull backend
docker compose up -d backend
```

Roll back by setting `BACKEND_IMAGE` in `.env` to the previous tag and re-running
`docker compose up -d backend`.

## Still required before launch (M8)

- Nightly `pg_dump` and RustFS data sync to offsite storage (Oracle Object Storage or R2).
- Restore drill and uptime alerting on `/actuator/health`.
