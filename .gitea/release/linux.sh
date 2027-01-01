set -eu
export RELEASE_TAG="${CI_COMMIT_TAG:-${RELEASE_TAG:-}}"
printf '%s\n' "$RELEASE_TAG" | grep -Eq '^[A-Za-z0-9][A-Za-z0-9_.-]{0,110}$' || exit 2
set -eo pipefail
export GITHUB_WORKSPACE="$CI_PROJECT_DIR" GITHUB_SHA="$CI_COMMIT_SHA" GITHUB_REPOSITORY=Uniseem/NodeControll
export GITHUB_RUN_ID="$CI_PIPELINE_ID" GITHUB_RUN_ATTEMPT="$CI_JOB_ID"
export RUNNER_TEMP="$(mktemp -d)"
export GITHUB_ENV="$RUNNER_TEMP/env" GITHUB_OUTPUT="$RUNNER_TEMP/out"
export GIT_CONFIG_VALUE_0="$CI_PROJECT_DIR"

(
set -Eeuo pipefail
[[ "${GITHUB_SHA}" =~ ^[0-9a-f]{40}$ ]]
test "$(git --no-replace-objects -C "${GITHUB_WORKSPACE}" rev-parse --verify HEAD)" = "${GITHUB_SHA}"
test "$(git --no-replace-objects -C "${GITHUB_WORKSPACE}" cat-file -t "${GITHUB_SHA}")" = commit
test -z "$(git --no-replace-objects -C "${GITHUB_WORKSPACE}" for-each-ref \
  --count=1 --format='%(refname)' refs/replace/)"

verifier="${RUNNER_TEMP}/verify_tracked_source.py"
test ! -e "${verifier}"
test ! -L "${verifier}"
verifier_tmp="$(mktemp "${RUNNER_TEMP}/verify-tracked-source.XXXXXX.py")"
trap 'rm -f -- "${verifier_tmp}"' EXIT
git --no-replace-objects -C "${GITHUB_WORKSPACE}" cat-file blob \
  "${GITHUB_SHA}:tools/verify_tracked_source.py" > "${verifier_tmp}"
test -s "${verifier_tmp}"
chmod 0500 "${verifier_tmp}"
mv "${verifier_tmp}" "${verifier}"
trap - EXIT

verifier_record="$(sha256sum -- "${verifier}")"
verifier_sha256="${verifier_record%% *}"
[[ "${verifier_sha256}" =~ ^[0-9a-f]{64}$ ]]
printf 'sha256=%s\n' "${verifier_sha256}" >> "${GITHUB_OUTPUT}"

)
export PINNED_VERIFIER_SHA256="$(cut -d= -f2 "$GITHUB_OUTPUT")"

(
set -Eeuo pipefail
verifier="${RUNNER_TEMP}/verify_tracked_source.py"
test -f "${verifier}"
test ! -L "${verifier}"
test "$(stat -c '%a' -- "${verifier}")" = 500
test "$(stat -c '%u' -- "${verifier}")" = "$(id -u)"
verifier_record="$(sha256sum -- "${verifier}")"
test "${verifier_record%% *}" = "${PINNED_VERIFIER_SHA256}"
test "$(git --no-replace-objects -C "${GITHUB_WORKSPACE}" rev-parse --verify HEAD)" = "${GITHUB_SHA}"
test "$(python3 --version)" = "Python ${PYTHON_VERSION}"
python3 -I -B "${verifier}" \
  "${GITHUB_SHA}" "${GITHUB_WORKSPACE}" "${GITHUB_WORKSPACE}"

)

(
set -Eeuo pipefail
test "$(rustc --version | awk '{print $2}')" = "${RUST_VERSION}"
test "$(rustc --version --verbose | sed -n 's/^host: //p')" = "x86_64-unknown-linux-gnu"
test "$(getconf GNU_LIBC_VERSION)" = "glibc 2.36"
rustc --version --verbose
cargo --version --verbose
getconf GNU_LIBC_VERSION

)

(
set -Eeuo pipefail
test ! -e "${CARGO_HOME}"
test ! -L "${CARGO_HOME}"
install -d -m 0755 "${CARGO_HOME}"
test -d "${CARGO_HOME}"
test ! -L "${CARGO_HOME}"
test -z "$(find "${CARGO_HOME}" -mindepth 1 -print -quit)"
source_date_epoch="$(git --no-replace-objects -C "${GITHUB_WORKSPACE}" show -s --format=%ct "${GITHUB_SHA}")"
[[ "${source_date_epoch}" =~ ^[0-9]+$ ]]
printf 'SOURCE_DATE_EPOCH=%s\n' "${source_date_epoch}" >> "${GITHUB_ENV}"

)
export SOURCE_DATE_EPOCH="$(git show -s --format=%ct HEAD)"

(
cargo build --locked --workspace --bins --release
)

(
set -Eeuo pipefail
openapi_tmp="${RUNNER_TEMP}/nodecontroll-v1.json"
target/release/export-openapi > "${openapi_tmp}"
test -s "${openapi_tmp}"
mv "${openapi_tmp}" openapi/nodecontroll-v1.json

)
apt-get update -qq
apt-get install -y --no-install-recommends curl xz-utils ca-certificates
(
  cd /tmp
  archive=node-v24.19.0-linux-x64.tar.xz
  curl -fsSLO https://nodejs.org/dist/v24.19.0/$archive
  curl -fsSLO https://nodejs.org/dist/v24.19.0/SHASUMS256.txt
  sha256sum --check --ignore-missing SHASUMS256.txt
  tar -xJf "$archive" -C /usr/local --strip-components=1
)

(
set -Eeuo pipefail
npm install --global --ignore-scripts --no-audit --no-fund "pnpm@${PNPM_VERSION}"
test "$(node --version)" = "v${NODE_VERSION}"
test "$(pnpm --version)" = "${PNPM_VERSION}"
node --version
npm --version
pnpm --version

)

(
node tools/validate_openapi.mjs openapi/nodecontroll-v1.json
)

(
node tools/sanitize_upstream_generated.mjs
)

(
pnpm --config.enable-global-virtual-store=false install --frozen-lockfile --ignore-scripts
)

(
node tools/collect_third_party_licenses.mjs artifacts/notices
)

(
pnpm --config.enable-global-virtual-store=false web:generate
)

(
pnpm --config.enable-global-virtual-store=false web:typecheck
)

(
pnpm --config.enable-global-virtual-store=false --filter @nodecontroll/web exec vite build
)

(
set -Eeuo pipefail
git --no-replace-objects add --intent-to-add -- \
  openapi/nodecontroll-v1.json \
  apps/web/src/api/generated
git --no-replace-objects diff --exit-code -- \
  openapi/nodecontroll-v1.json \
  apps/web/src/api/generated

)

(
git --no-replace-objects diff --exit-code HEAD --
)

(
set -Eeuo pipefail
workspace="${GITHUB_WORKSPACE}"
verifier="${RUNNER_TEMP}/verify_tracked_source.py"
test -f "${verifier}"
test ! -L "${verifier}"
test "$(stat -c '%a' -- "${verifier}")" = 500
test "$(stat -c '%u' -- "${verifier}")" = "$(id -u)"
verifier_record="$(sha256sum -- "${verifier}")"
test "${verifier_record%% *}" = "${PINNED_VERIFIER_SHA256}"
test "$(git --no-replace-objects -C "${workspace}" rev-parse --verify HEAD)" = "${GITHUB_SHA}"

replace_ref="$(git --no-replace-objects -C "${workspace}" for-each-ref \
  --count=1 --format='%(refname)' refs/replace/)"
if [[ -n "${replace_ref}" ]]; then
  printf 'replacement ref is forbidden: %s\n' "${replace_ref}" >&2
  exit 1
fi
python3 -I -B "${verifier}" \
  "${GITHUB_SHA}" "${workspace}" "${workspace}"

for allowed_root in \
  target \
  node_modules \
  apps/web/node_modules \
  artifacts \
  apps/web/dist
do
  allowed_path="${workspace}/${allowed_root}"
  if [[ -e "${allowed_path}" || -L "${allowed_path}" ]]; then
    if [[ ! -d "${allowed_path}" || -L "${allowed_path}" ]]; then
      printf 'allowed generated root must be a real directory: %s\n' "${allowed_root}" >&2
      exit 1
    fi
  fi
done

committed_paths="$(mktemp "${RUNNER_TEMP}/committed-paths.XXXXXX")"
committed_nodes="$(mktemp "${RUNNER_TEMP}/committed-nodes.XXXXXX")"
current_nodes="$(mktemp "${RUNNER_TEMP}/current-nodes.XXXXXX")"
extra_nodes="$(mktemp "${RUNNER_TEMP}/extra-nodes.XXXXXX")"
trap 'rm -f -- "${committed_paths}" "${committed_nodes}" "${current_nodes}" "${extra_nodes}"' EXIT

git --no-replace-objects -C "${workspace}" ls-tree \
  -r -z --full-tree --name-only "${GITHUB_SHA}" > "${committed_paths}"
: > "${committed_nodes}"
while IFS= read -r -d '' path; do
  test -n "${path}"
  printf '%s\0' "${path}" >> "${committed_nodes}"
  parent="${path}"
  while [[ "${parent}" == */* ]]; do
    parent="${parent%/*}"
    printf '%s\0' "${parent}" >> "${committed_nodes}"
  done
done < "${committed_paths}"
sort -z -u -o "${committed_nodes}" -- "${committed_nodes}"

(
  cd -- "${workspace}"
  find . -mindepth 1 -path './.git' -prune -o -printf '%P\0'
) | sort -z -u > "${current_nodes}"
comm -z -2 -3 -- "${current_nodes}" "${committed_nodes}" > "${extra_nodes}"

unexpected=0
while IFS= read -r -d '' path; do
  case "${path}" in
    target|target/*|node_modules|node_modules/*|apps/web/node_modules|apps/web/node_modules/*|artifacts|artifacts/*|apps/web/dist|apps/web/dist/*)
      ;;
    *)
      printf 'unexpected untracked or ignored worktree node: %q\n' "${path}" >&2
      unexpected=1
      ;;
  esac
done < "${extra_nodes}"
test "${unexpected}" -eq 0

replace_ref="$(git --no-replace-objects -C "${workspace}" for-each-ref \
  --count=1 --format='%(refname)' refs/replace/)"
test -z "${replace_ref}"

)

(
set -Eeuo pipefail
umask 022
if [[ -e artifacts/package || -L artifacts/package ]]; then
  echo "package root must not exist before assembly" >&2
  exit 1
fi
mkdir -p artifacts/package/bin artifacts/package/openapi artifacts/package/web
install -m 0644 LICENSE artifacts/package/LICENSE
install -m 0644 THIRD_PARTY_NOTICES.md artifacts/package/THIRD_PARTY_NOTICES.md
cp -a artifacts/notices artifacts/package/notices
printf '%s\n' \
  "run_id=${GITHUB_RUN_ID}" \
  "run_attempt=${GITHUB_RUN_ATTEMPT}" \
  "commit=${GITHUB_SHA}" \
  "target=x86_64-unknown-linux-gnu" \
  "glibc=2.36" \
  "builder=rust@sha256:e536cf316987faedfe8ae120f83b70c7df0068fdb4fc9efcce55c71a625001d5" \
  "source=https://github.com/${GITHUB_REPOSITORY}/tree/${GITHUB_SHA}" \
  > artifacts/package/BUILD-METADATA
install -m 0755 target/release/nodecontroll-master artifacts/package/bin/nodecontroll-master
install -m 0755 target/release/nodecontroll-agent artifacts/package/bin/nodecontroll-agent
install -m 0644 openapi/nodecontroll-v1.json artifacts/package/openapi/nodecontroll-v1.json
cp -a apps/web/dist/. artifacts/package/web/
(
  cd artifacts/package
  find . -type f ! -name CONTENTS.sha256 -print0 \
    | sort -z \
    | xargs -0 sha256sum \
    > CONTENTS.sha256
)

if [[ ! -d artifacts/package || -L artifacts/package ]]; then
  echo "package root must be a real directory" >&2
  exit 1
fi
if [[ "$(stat -c '%a' artifacts/package)" != 755 ]]; then
  echo "package root must have mode 0755" >&2
  exit 1
fi
if ! find artifacts/package -mindepth 1 -print0 \
  | while IFS= read -r -d '' package_entry; do
    if [[ -L "${package_entry}" ]]; then
      echo "package tree contains a symbolic link: ${package_entry}" >&2
      exit 1
    fi
    if [[ -d "${package_entry}" ]]; then
      if [[ "$(stat -c '%a' "${package_entry}")" != 755 ]]; then
        echo "package directory must have mode 0755: ${package_entry}" >&2
        exit 1
      fi
      continue
    fi
    if [[ ! -f "${package_entry}" ]]; then
      echo "package tree contains a special file: ${package_entry}" >&2
      exit 1
    fi
    expected_mode=644
    case "${package_entry}" in
      artifacts/package/bin/nodecontroll-master|artifacts/package/bin/nodecontroll-agent)
        expected_mode=755
        ;;
    esac
    if [[ "$(stat -c '%a' "${package_entry}")" != "${expected_mode}" ]]; then
      echo "package file mode differs from ${expected_mode}: ${package_entry}" >&2
      exit 1
    fi
  done; then
  echo "package tree traversal or mode validation failed" >&2
  exit 1
fi

test "${SOURCE_DATE_EPOCH:-}" = \
  "$(git --no-replace-objects -C "${GITHUB_WORKSPACE}" show -s --format=%ct "${GITHUB_SHA}")"
tar \
  --format=gnu \
  --sort=name \
  --mtime="@${SOURCE_DATE_EPOCH}" \
  --owner=0 \
  --group=0 \
  --numeric-owner \
  -cf - \
  -C artifacts/package . \
  | gzip -n -9 > artifacts/nodecontroll-linux-x86_64-glibc2.36.tar.gz
rm -rf artifacts/package

)

(
set -Eeuo pipefail
workspace="${GITHUB_WORKSPACE}"
verifier="${RUNNER_TEMP}/verify_tracked_source.py"
test -f "${verifier}"
test ! -L "${verifier}"
test "$(stat -c '%a' -- "${verifier}")" = 500
test "$(stat -c '%u' -- "${verifier}")" = "$(id -u)"
verifier_record="$(sha256sum -- "${verifier}")"
test "${verifier_record%% *}" = "${PINNED_VERIFIER_SHA256}"
test "$(git --no-replace-objects -C "${workspace}" rev-parse --verify HEAD)" = "${GITHUB_SHA}"

replace_ref="$(git --no-replace-objects -C "${workspace}" for-each-ref \
  --count=1 --format='%(refname)' refs/replace/)"
if [[ -n "${replace_ref}" ]]; then
  printf 'replacement ref is forbidden: %s\n' "${replace_ref}" >&2
  exit 1
fi
python3 -I -B "${verifier}" \
  "${GITHUB_SHA}" "${workspace}" "${workspace}"

for allowed_root in \
  target \
  node_modules \
  apps/web/node_modules \
  artifacts \
  apps/web/dist
do
  allowed_path="${workspace}/${allowed_root}"
  if [[ -e "${allowed_path}" || -L "${allowed_path}" ]]; then
    if [[ ! -d "${allowed_path}" || -L "${allowed_path}" ]]; then
      printf 'allowed generated root must be a real directory: %s\n' "${allowed_root}" >&2
      exit 1
    fi
  fi
done

committed_paths="$(mktemp "${RUNNER_TEMP}/committed-paths.XXXXXX")"
committed_nodes="$(mktemp "${RUNNER_TEMP}/committed-nodes.XXXXXX")"
current_nodes="$(mktemp "${RUNNER_TEMP}/current-nodes.XXXXXX")"
extra_nodes="$(mktemp "${RUNNER_TEMP}/extra-nodes.XXXXXX")"
trap 'rm -f -- "${committed_paths}" "${committed_nodes}" "${current_nodes}" "${extra_nodes}"' EXIT

git --no-replace-objects -C "${workspace}" ls-tree \
  -r -z --full-tree --name-only "${GITHUB_SHA}" > "${committed_paths}"
: > "${committed_nodes}"
while IFS= read -r -d '' path; do
  test -n "${path}"
  printf '%s\0' "${path}" >> "${committed_nodes}"
  parent="${path}"
  while [[ "${parent}" == */* ]]; do
    parent="${parent%/*}"
    printf '%s\0' "${parent}" >> "${committed_nodes}"
  done
done < "${committed_paths}"
sort -z -u -o "${committed_nodes}" -- "${committed_nodes}"

(
  cd -- "${workspace}"
  find . -mindepth 1 -path './.git' -prune -o -printf '%P\0'
) | sort -z -u > "${current_nodes}"
comm -z -2 -3 -- "${current_nodes}" "${committed_nodes}" > "${extra_nodes}"

unexpected=0
while IFS= read -r -d '' path; do
  case "${path}" in
    target|target/*|node_modules|node_modules/*|apps/web/node_modules|apps/web/node_modules/*|artifacts|artifacts/*|apps/web/dist|apps/web/dist/*)
      ;;
    *)
      printf 'unexpected untracked or ignored worktree node: %q\n' "${path}" >&2
      unexpected=1
      ;;
  esac
done < "${extra_nodes}"
test "${unexpected}" -eq 0

replace_ref="$(git --no-replace-objects -C "${workspace}" for-each-ref \
  --count=1 --format='%(refname)' refs/replace/)"
test -z "${replace_ref}"

)
mkdir release-files
cp artifacts/nodecontroll-linux-x86_64-glibc2.36.tar.gz release-files/
test -n "$(find release-files -type f -size +0c -print -quit)"
