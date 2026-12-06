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
The committed npm lockfile is recovered from the previously tested AWS candidate; Docker builds use npm ci to preserve that dependency set.

## AWS rollout gates

- Provision only after budget approval; use tags, budget alerts, encrypted storage, SSM and least-privilege roles.
- Create ECR and an OIDC GitHub role restricted to this repository and protected release environment; use immutable SHA tags/digests, not access keys.
- Deploy an approved digest after CI and readiness checks; preserve the previous digest.
- Keep Vercel production and DNS unchanged until the staging rollout and functional tests pass.
- Backup data and test restoration; use backwards-compatible migrations and separate approval. Image rollback does not reverse DB migrations.
- This workflow verifies candidate image build/startup only; existing project CI is still required.

Preserve Prisma 7 generated client and existing PostgreSQL. Run npm run release:env and review npm run db:migrate:status. Only run npm run db:migrate:deploy after migration approval and backup. Never seed production at deploy. Validate tenant/role isolation, school records, documents and payment workflows.

## Existing production: school-only operating mode

For an existing production database containing its administrators, set
`ADMIN_BOOTSTRAP_DISABLED=true` and omit `ADMIN_BOOTSTRAP_TOKEN`. If online
billing has not been configured, explicitly set `BILLING_PROVIDER=disabled`
and omit the Mercado Pago credentials. Checkout, reconciliation and external
webhooks reject requests without writing billing records. School functions
remain available; commercial readiness is **not** certified. Manual school
financial records are not online gateway transactions.

Both platform organization slugs are reserved, which preserves tenant
isolation before and after the pending rebrand migrations. Do not seed the
existing database or reset migrations. Verify a restorable backup and approved
migration history before applying the rebrand. Use the real gateway only
after separate configuration and testing; never substitute dummy credentials.
