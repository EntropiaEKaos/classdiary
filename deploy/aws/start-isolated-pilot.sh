#!/usr/bin/env bash
# Start three isolated, local-only staging apps from prevalidated source revisions.
# No production data, cloud credentials, external integrations, DNS or public ports.
# Readiness is verified inside each container; an internal Docker network is not a public preview.
set -Eeuo pipefail
umask 077
readonly ROOT=/opt/entropia/staging/pilot
readonly LABEL=org.entropia.aws-pilot
[[ "${EUID}" == 0 ]] || { echo "Run as root on the dedicated staging host." >&2; exit 1; }
[[ "${1:-}" == "--isolated-staging-only" ]] || { echo "Explicit --isolated-staging-only required." >&2; exit 1; }
for tool in git docker curl openssl flock; do command -v "$tool" >/dev/null || { echo "Missing dependency: $tool" >&2; exit 1; }; done
docker info >/dev/null
install -d -m 0700 "$ROOT"
exec 9>"$ROOT/.lock"
flock -n 9 || { echo "Another pilot run is in progress." >&2; exit 1; }

secret() { openssl rand -hex 32; }
wait_http() {
  local container="$1" path="$2" status
  for ((i=0; i<100; i++)); do
    status="$(docker exec "$container" node -e 'fetch("http://127.0.0.1:3000"+process.argv[1],{signal:AbortSignal.timeout(3500)}).then(r=>console.log(r.status)).catch(()=>console.log("unreachable"))' "$path" 2>/dev/null || true)"
    if [[ "$status" == 200 ]]; then return 0; fi
    sleep 3
  done
  echo "Readiness failed inside $container: ${status:-unreachable}" >&2
  docker inspect -f '{{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{end}}' "$container" >&2 || true
  return 1
}
owned_container() {
  [[ "$(docker inspect -f '{{index .Config.Labels "org.entropia.aws-pilot"}}' "$1")" == "$2" ]] ||
    { echo "Refusing to touch unrelated container $1" >&2; return 1; }
}
start_app() (
  set -Eeuo pipefail
  local name="$1" repo="$2" sha="$3" port="$4" pg="$5" ready="$6" migration="$7"
  local dir="$ROOT/$name" src="$ROOT/$name/src"
  local net="entropia-pilot-$name" db="entropia-pilot-$name-db" app="entropia-pilot-$name-app"
  local volume="entropia-pilot-$name-data" image="entropia-pilot/$name:$sha"
  local url="https://$name.staging.invalid" pwd
  echo "=== $phase: $name / $sha ==="
  install -d -m 0700 "$dir"
  if [[ ! -d "$src/.git" ]]; then
    [[ ! -e "$src" ]] || { echo "Incomplete source directory; inspect manually." >&2; return 1; }
    git init -q "$src"
    git -C "$src" remote add origin "https://github.com/EntropiaEKaos/$repo.git"
    git -C "$src" fetch --depth=1 origin "$sha"
    git -C "$src" checkout --detach FETCH_HEAD
  fi
  [[ "$(git -C "$src" rev-parse HEAD)" == "$sha" ]] || { echo "Unexpected source revision" >&2; return 1; }
  [[ -z "$(git -C "$src" status --porcelain)" ]] || { echo "Refusing dirty source checkout" >&2; return 1; }
  if ! docker image inspect "$image" >/dev/null 2>&1; then
    local -a args=()
    case "$name" in
      forged) args=(--build-arg "NEXT_PUBLIC_APP_URL=$url" --build-arg "RUNEFORGE_DEPLOY_SHA=$sha" --build-arg RUNEFORGE_DEPLOY_ENV=staging);;
      moriah) args=(--build-arg "NEXT_PUBLIC_SITE_URL=$url");;
      edusync) args=(--build-arg "NEXT_PUBLIC_APP_URL=$url");;
    esac
    docker build "${args[@]}" --label "$LABEL=$name" -t "$image" "$src"
  fi
  [[ "$(docker image inspect -f '{{index .Config.Labels "org.entropia.aws-pilot"}}' "$image")" == "$name" ]]
  [[ "$phase" == build ]] && return 0
  if [[ ! -f "$dir/db.env" ]]; then
    # Never reuse a database whose credentials have disappeared.
    if docker volume inspect "$volume" >/dev/null 2>&1; then echo "Volume exists without credential file; stop." >&2; return 1; fi
    printf 'POSTGRES_USER=pilot\nPOSTGRES_DB=pilot\nPOSTGRES_PASSWORD=%s\n' "$(secret)" > "$dir/db.env.tmp"
    mv "$dir/db.env.tmp" "$dir/db.env"
  fi
  pwd="$(sed -n 's/^POSTGRES_PASSWORD=//p' "$dir/db.env")"
  [[ "$pwd" =~ ^[a-f0-9]{64}$ ]] || { echo "Invalid generated database credential" >&2; return 1; }
  if [[ ! -f "$dir/app.env" ]]; then
    {
      printf 'DATABASE_URL=postgresql://pilot:%s@%s:5432/pilot\nDIRECT_URL=postgresql://pilot:%s@%s:5432/pilot\n' "$pwd" "$db" "$pwd" "$db"
      case "$name" in
        forged)
          printf 'RUNEFORGE_DEPLOY_SHA=%s\nRUNEFORGE_DEPLOY_ENV=staging\nRANKED_RELEASE_CERTIFIED=false\nNEXT_PUBLIC_APP_URL=%s\n' "$sha" "$url"
          printf 'PLAYER_SESSION_SECRET=%s\nADMIN_SESSION_SECRET=%s\nMFA_ENCRYPTION_KEY=%s\nPAYMENT_ENCRYPTION_KEY=%s\nAUTH_SECRETS_ENCRYPTION_KEY=%s\nADMIN_USERNAME=staging-admin\nADMIN_PASSWORD=%s\nADMIN_ROLE=admin\n' "$(secret)" "$(secret)" "$(secret)" "$(secret)" "$(secret)" "$(secret)"
          ;;
        moriah)
          printf 'NEXT_PUBLIC_SITE_URL=%s\nSESSION_SECRET=%s\nADMIN_BOOTSTRAP_TOKEN=%s\nCRON_SECRET=%s\n' "$url" "$(secret)" "$(secret)" "$(secret)"
          ;;
        edusync)
          printf 'NEXT_PUBLIC_APP_URL=%s\nADMIN_BOOTSTRAP_TOKEN=%s\n' "$url" "$(secret)"
          ;;
      esac
    } > "$dir/app.env.tmp"
    mv "$dir/app.env.tmp" "$dir/app.env"
  fi
  # Exact URL check prevents a changed .env from directing migrations at production.
  [[ "$(grep -c '^DATABASE_URL=' "$dir/app.env")" == 1 && "$(grep -c '^DIRECT_URL=' "$dir/app.env")" == 1 ]]
  grep -Fxq "DATABASE_URL=postgresql://pilot:$pwd@$db:5432/pilot" "$dir/app.env"
  grep -Fxq "DIRECT_URL=postgresql://pilot:$pwd@$db:5432/pilot" "$dir/app.env"
  if ! docker network inspect "$net" >/dev/null 2>&1; then docker network create --internal --label "$LABEL=$name" "$net" >/dev/null; fi
  [[ "$(docker network inspect -f '{{.Internal}} {{index .Labels "org.entropia.aws-pilot"}}' "$net")" == "true $name" ]]
  if ! docker volume inspect "$volume" >/dev/null 2>&1; then docker volume create --label "$LABEL=$name" "$volume" >/dev/null; fi
  [[ "$(docker volume inspect -f '{{index .Labels "org.entropia.aws-pilot"}}' "$volume")" == "$name" ]]
  if docker container inspect "$db" >/dev/null 2>&1; then
    owned_container "$db" "$name"
    docker start "$db" >/dev/null
  else
    docker run -d --name "$db" --label "$LABEL=$name" --network "$net" --restart unless-stopped \
      --memory 640m --shm-size 128m --env-file "$dir/db.env" -v "$volume:/var/lib/postgresql/data" "postgres:$pg-bookworm" >/dev/null
  fi
  for ((i=0; i<60; i++)); do
    if docker exec "$db" pg_isready -U pilot -d pilot >/dev/null 2>&1; then break; fi
    sleep 2
  done
  docker exec "$db" pg_isready -U pilot -d pilot
  if [[ ! -f "$dir/migrated-$sha" ]]; then
    docker run --rm --network "$net" --memory 1500m --env-file "$dir/app.env" "$image" npm run "$migration"
    touch "$dir/migrated-$sha"
  fi
  if [[ "$name" == edusync && ! -f "$dir/seeded" ]]; then
    if [[ ! -f "$dir/seed.env" ]]; then
      printf 'SEED_OWNER_EMAIL=admin@edusync.local\nSEED_OWNER_PASSWORD=%s\nSEED_ROLE_PASSWORD=%s\n' "$(secret)" "$(secret)" > "$dir/seed.env".tmp
      mv "$dir/seed.env.tmp" "$dir/seed.env"
    fi
    docker run --rm --log-driver none --network "$net" --memory 1500m --env-file "$dir/app.env" --env-file "$dir/seed.env" "$image" npm run seed > "$dir/seed.log" 2>&1
    touch "$dir/seeded"
  fi
  if docker container inspect "$app" >/dev/null 2>&1; then
    owned_container "$app" "$name"
    [[ "$(docker inspect -f '{{.Config.Image}}' "$app")" == "$image" ]]
    docker start "$app" >/dev/null
  else
    docker run -d --name "$app" --label "$LABEL=$name" --network "$net" --restart unless-stopped --init \
      --memory 1400m --env-file "$dir/app.env" \
      --log-opt max-size=10m --log-opt max-file=3 "$image" >/dev/null
  fi
  wait_http "$app" "$ready"
  echo "PASS: $name isolated database readiness"
)
# Sequential builds reduce memory pressure on the 8GB host. Stop at the first failure.
# Revisions correspond to passing AWS container-candidate CI runs.
for phase in build run; do
  start_app edusync classdiary 16f5f35fc79bb3d550c7b73a08424a31e0cb95e9 3003 16 /api/health/ready db:migrate:deploy
  start_app moriah SiteNovoMoriah 13f415a1eea50109ce7a25551b9081256f1a81d4 3002 17 /api/health db:deploy
  start_app forged RuneForgedTCG d9dbcedb3c9a7e52986342e41f97aea1a787cfbf 3001 17 '/api/health?ready=1' db:migrate
done
for app in edusync moriah forged; do
  docker inspect -f '{{.Name}} {{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{end}}' "entropia-pilot-$app-app"
done
echo 'All three staging readiness checks passed. No production services or DNS changed.'
