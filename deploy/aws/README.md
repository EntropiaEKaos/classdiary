# AWS migration — container candidate

This is a non-production migration foundation. Vercel configuration remains unchanged. No AWS resource is created and no deployment or DNS change is triggered.

## Local/staging

Use Node 22, Docker and an isolated PostgreSQL instance. Build:
```sh
docker build -t edusync:candidate --build-arg NEXT_PUBLIC_APP_URL=https://staging.example.invalid .
```

Provide required variables through a private environment file outside the Git checkout; use staging credentials and staging DB. The NEXT_PUBLIC_* build args are public only (not secrets). Supply relevant public values at build time.

```sh
APP_IMAGE=edusync:candidate APP_ENV_FILE=/secure/staging.env docker compose -f deploy/aws/compose.yaml up -d
curl -fsS 'http://127.0.0.1:3003/api/health/live'
```

Use the loopback-only port behind a TLS reverse proxy. Check database readiness separately at /api/health/ready.
This repository has no committed npm lockfile; the candidate uses the existing CI install strategy. Generate and review the lockfile before production and switch to npm ci.

## AWS rollout gates

- Provision only after budget approval; use tags, budget alerts, encrypted storage, SSM and least-privilege roles.
- Create ECR and an OIDC GitHub role restricted to this repository and protected release environment; use immutable SHA tags/digests, not access keys.
- Deploy an approved digest after CI and readiness checks; preserve the previous digest.
- Keep Vercel production and DNS unchanged until the staging rollout and functional tests pass.
- Backup data and test restoration; use backwards-compatible migrations and separate approval. Image rollback does not reverse DB migrations.
- This workflow verifies candidate image build/startup only; existing project CI is still required.

Preserve Prisma 7 generated client and existing PostgreSQL. Run npm run release:env and review npm run db:migrate:status. Only run npm run db:migrate:deploy after migration approval and backup. Never seed production at deploy. Validate tenant/role isolation, school records, documents and payment workflows.
