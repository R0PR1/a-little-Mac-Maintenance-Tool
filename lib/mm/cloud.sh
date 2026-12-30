#!/usr/bin/env bash

# Cloud command-line tools: versions, updates, and the account each one uses.
#
# Account names can reveal clients. They are read when asked for and only
# printed: never cached, logged, put in `mm status --json` or given to `mm ask`.

# Same columns as mm_agents_catalog.
mm_cloud_catalog() {
    cat <<'EOF_CLOUD'
aws|AWS|aws||formula:awscli|https://awscli.amazonaws.com/AWSCLIV2.pkg
az|Azure|az||cask:azure-cli|upgrade --yes
gcloud|Google Cloud|gcloud||cask:gcloud-cli|components update --quiet
gh|GitHub|gh||formula:gh|
glab|GitLab|glab||formula:glab|
terraform|Terraform|terraform|||
kubectl|Kubernetes|kubectl||formula:kubernetes-cli|
docker|Docker|docker||formula:docker|
vercel|Vercel|vercel|vercel|cask:vercel|
netlify|Netlify|netlify|netlify-cli|formula:netlify-cli|
wrangler|Cloudflare|wrangler|wrangler|formula:wrangler|
supabase|Supabase|supabase|supabase|formula:supabase|
firebase|Firebase|firebase|firebase-tools|formula:firebase-cli|
fly|Fly.io|flyctl||formula:flyctl|version upgrade
stripe|Stripe|stripe||formula:stripe|
EOF_CLOUD
}

# Nothing to show for people who use no cloud tool.
mm_cloud_status() {
    [[ ! -s "$MM_CLOUD_CACHE" || "$(wc -l < "$MM_CLOUD_CACHE")" -ge 2 ]] || return 0
    mm_section 'CLOUD'
    mm_tools_status_line cloud 'Cloud CLIs'
}

# Value of a key in one section of an INI or simple TOML file.
mm_ini_get() {
    [[ -f "$1" ]] || return 0
    awk -v section="$2" -v key="$3" '
        /^[[:space:]]*\[/ {
            current = $0
            gsub(/^[[:space:]]*\[[[:space:]]*|[[:space:]]*\].*$/, "", current)
            next
        }
        current == section && (i = index($0, "=")) {
            name = substr($0, 1, i - 1)
            gsub(/[[:space:]]/, "", name)
            if (name != key) next
            value = substr($0, i + 1)
            gsub(/^[[:space:]"\047]+|[[:space:]"\047]+$/, "", value)
            print value
            exit
        }
    ' "$1"
}

mm_json_get() {
    [[ -f "$1" ]] || return 0
    plutil -extract "$2" raw -o - "$1" 2>/dev/null || true
}

# Joins its arguments with " · ", skipping empty ones.
mm_cloud_join() {
    local part text=''
    for part in "$@"; do
        [[ -z "$part" ]] || text="${text:+$text · }$part"
    done
    printf '%s' "$text"
}

# Each mm_cloud_account_* prints "active account<TAB>description", or nothing.
# An empty first part means that something is configured but nothing is active.

# ponytail: looks at the most recent sign-in only, not at each profile's portal.
mm_cloud_aws_session() {
    local file ends latest='' now
    for file in "$HOME"/.aws/sso/cache/*.json; do
        [[ -n "$(mm_json_get "$file" accessToken)" ]] || continue
        # The AWS CLI renews these by itself, so their date says nothing.
        [[ -z "$(mm_json_get "$file" refreshToken)" ]] || return 0
        ends="$(mm_json_get "$file" expiresAt)"
        [[ "$ends" > "$latest" ]] && latest="$ends"
    done
    [[ -n "$latest" ]] || return 0
    now="$(mm_now)"
    now="$(date -u -r "$now" '+%Y-%m-%dT%H:%M:%SZ' 2>/dev/null || date -u -d "@$now" '+%Y-%m-%dT%H:%M:%SZ')"
    if [[ "$latest" > "$now" ]]; then
        printf 'signed in'
    else
        printf 'sign-in expired %s' "${latest%%T*}"
    fi
}

mm_cloud_account_aws() {
    local config="${AWS_CONFIG_FILE:-$HOME/.aws/config}"
    local credentials="${AWS_SHARED_CREDENTIALS_FILE:-$HOME/.aws/credentials}"
    local profile="${AWS_PROFILE:-${AWS_DEFAULT_PROFILE:-default}}"
    local section account sso role key names count session=''

    if [[ -n "${AWS_ACCESS_KEY_ID:-}" ]]; then
        printf 'environment\taccess key from the environment'
        return 0
    fi
    section="profile $profile"
    [[ "$profile" != 'default' ]] || section='default'
    sso="$(mm_ini_get "$config" "$section" sso_account_id)"
    role="$(mm_ini_get "$config" "$section" role_arn)"
    key="$(mm_ini_get "$credentials" "$profile" aws_access_key_id)"
    if [[ -n "$sso$role$key" || "$profile" != 'default' ]]; then
        account="${sso:-$(printf '%s' "$role" | cut -d: -f5)}"
        [[ -z "$sso" ]] || session="$(mm_cloud_aws_session)"
        printf '%s\t%s' "$profile" \
            "$(mm_cloud_join "profile $profile" "${account:+account $account}" "$(mm_ini_get "$config" "$section" region)" "$session")"
        return 0
    fi

    names="$(cat "$config" "$credentials" 2>/dev/null \
        | sed -n 's/^[[:space:]]*\[\(profile[[:space:]]*\)\{0,1\}\([^]]*\)\].*/\2/p' \
        | awk '$0 != "default" && $1 != "sso-session" && $1 != "services" && !seen[$0]++')"
    [[ -n "$names" ]] || return 0
    count="$(printf '%s\n' "$names" | wc -l | tr -d ' ')"
    printf '\t%s' "$(mm_cloud_join 'no active profile' \
        "$count configured: $(printf '%s\n' "$names" | paste -sd , - | sed 's/,/, /g')" "$(mm_cloud_aws_session)")"
}

mm_cloud_account_az() {
    local file="${AZURE_CONFIG_DIR:-$HOME/.azure}/azureProfile.json"
    local count i tenant name
    count="$(mm_json_get "$file" subscriptions)"
    for ((i = 0; i < ${count:-0}; i++)); do
        [[ "$(mm_json_get "$file" "subscriptions.$i.isDefault")" == 'true' ]] || continue
        tenant="$(mm_json_get "$file" "subscriptions.$i.tenantDisplayName")"
        tenant="${tenant:-$(mm_json_get "$file" "subscriptions.$i.tenantDefaultDomain")}"
        tenant="${tenant:-$(mm_json_get "$file" "subscriptions.$i.tenantId")}"
        name="$(mm_json_get "$file" "subscriptions.$i.name")"
        # What the Azure CLI writes after `az login --allow-no-subscriptions`.
        [[ "$name" != 'N/A('* ]] || name=''
        printf '%s\t%s' "$tenant $name" "$(mm_cloud_join \
            "$(mm_json_get "$file" "subscriptions.$i.user.name")" "tenant $tenant" "${name:-no subscription}")"
        return 0
    done
}

mm_cloud_account_gcloud() {
    local dir="${CLOUDSDK_CONFIG:-$HOME/.config/gcloud}" name file account project
    name="${CLOUDSDK_ACTIVE_CONFIG_NAME:-$(cat "$dir/active_config" 2>/dev/null || true)}"
    file="$dir/configurations/config_${name:-default}"
    account="$(mm_ini_get "$file" core account)"
    project="${CLOUDSDK_CORE_PROJECT:-$(mm_ini_get "$file" core project)}"
    [[ -n "$account" ]] || return 0
    printf '%s\t%s' "$name $project" "$(mm_cloud_join "$account" "${project:+project $project}")"
}

mm_cloud_account_gh() {
    local file="${GH_CONFIG_DIR:-$HOME/.config/gh}/hosts.yml" text
    if [[ -n "${GH_TOKEN:-${GITHUB_TOKEN:-}}" ]]; then
        printf 'environment\ttoken from the environment'
        return 0
    fi
    [[ -f "$file" ]] || return 0
    text="$(awk '
        /^[^ #]/ { host = $1; sub(/:$/, "", host) }
        /^ +user: *[^ ]/ { printf "%s%s · %s", (n++ ? ", " : ""), $2, host }
    ' "$file")"
    # A login never says whether it is production.
    [[ -z "$text" ]] || printf 'github\t%s' "$text"
}

mm_cloud_account_kubectl() {
    local file context
    local IFS=':'
    for file in ${KUBECONFIG:-$HOME/.kube/config}; do
        [[ -f "$file" ]] || continue
        context="$(awk '$1 == "current-context:" { gsub(/["\047]/, "", $2); print $2; exit }' "$file")"
        [[ -n "$context" ]] || continue
        printf '%s\tcontext %s' "$context" "$context"
        return 0
    done
}

mm_cloud_account_docker() {
    local file="${DOCKER_CONFIG:-$HOME/.docker}/config.json" context registries
    context="${DOCKER_CONTEXT:-$(mm_json_get "$file" currentContext)}"
    registries="$(mm_json_get "$file" auths | sed -e '/\/access-token$/d' -e '/\/refresh-token$/d' \
        -e 's|^https://||' -e 's|^index\.docker\.io.*|Docker Hub|' | paste -sd , - | sed 's/,/, /g')"
    [[ -n "$context$registries" ]] || return 0
    printf '%s\t%s' "${context:-default}" \
        "$(mm_cloud_join "${context:+context $context}" "${registries:+signed in to $registries}")"
}

mm_cloud_account_terraform() {
    local hosts
    hosts="$(mm_json_get "$HOME/.terraform.d/credentials.tfrc.json" credentials | paste -sd , - | sed 's/,/, /g')"
    [[ -z "$hosts" ]] || printf 'terraform\tsigned in to %s' "$hosts"
}

mm_cloud_account_stripe() {
    local file="${XDG_CONFIG_HOME:-$HOME/.config}/stripe/config.toml" account name
    account="$(mm_ini_get "$file" default account_id)"
    name="$(mm_ini_get "$file" default display_name)"
    [[ -z "$account$name" ]] || printf '%s\t%s' "$name" "$(mm_cloud_join "$name" "$account")"
}

mm_cloud_is_production() {
    printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/(non|pre|not)[-_. ]?prod(uction)?//g' \
        | grep -Eq '(^|[^a-z])prod(uction)?([^a-z]|$)'
}

# Asks the service itself. Prints nothing, because some of these answer with a token.
mm_cloud_verify() {
    case "$1" in
        aws) mm_timeout 20 aws sts get-caller-identity ;;
        az) mm_timeout 20 az account get-access-token --output none ;;
        gcloud) CLOUDSDK_CORE_DISABLE_PROMPTS=1 mm_timeout 20 gcloud auth print-access-token ;;
        gh) mm_timeout 20 gh api user --silent ;;
        kubectl) mm_timeout 20 kubectl get --raw /version --request-timeout=10s ;;
        *) return 3 ;;
    esac </dev/null >/dev/null 2>&1
}

mm_cloud_accounts() {
    local verify="$1" dir id label command row active text rc rows=''
    local search_path
    search_path="$(mm_agents_path)"
    local PATH="$search_path"
    MM_EXIT_STATE=0

    dir="$(mktemp -d)"
    while IFS='|' read -r id label command _; do
        mm_command_exists "$command" && declare -F "mm_cloud_account_$id" >/dev/null || continue
        row="$("mm_cloud_account_$id" | tr -d '\n\r\033')"
        rows+="$id|$label|${row//|//}"$'\n'
        if [[ "$verify" -eq 1 && -n "${row%%$'\t'*}" ]]; then
            { rc=0; mm_cloud_verify "$id" || rc=$?; printf '%s' "$rc" > "$dir/$id"; } &
        fi
    done < <(mm_cloud_catalog)
    wait

    while IFS='|' read -r id label row; do
        [[ -n "$id" ]] || continue
        active="${row%%$'\t'*}"
        text="${row#*$'\t'}"
        rc="$(cat "$dir/$id" 2>/dev/null || printf 3)"
        case "$rc" in
            0) text+=' · access confirmed' ;;
            3) ;;
            *) text+=' · access not confirmed (expired, revoked or offline)' ;;
        esac
        if [[ -z "$row" ]]; then
            mm_line_disabled "$label" 'no account found'
        elif [[ -z "$active" ]]; then
            mm_line_info "$label" "$text"
        elif mm_cloud_is_production "$active"; then
            mm_line_warn "$label" "$text · PRODUCTION"
        elif [[ "$rc" != 0 && "$rc" != 3 ]]; then
            mm_line_warn "$label" "$text"
        else
            mm_line_ok "$label" "$text"
        fi
        [[ "$rc" == 0 || "$rc" == 3 ]] || mm_raise_state 1
    done <<<"$rows"
    [[ -n "$rows" ]] || mm_info 'None found.'
    rm -rf "$dir"
    return "$MM_EXIT_STATE"
}

mm_cloud_command() {
    local action='all' verify=0 json=0 rc=0
    case "${1:-}" in
        update)
            shift
            mm_run_locked cloud mm_tools_update cloud "$@"
            return
            ;;
        fix)
            shift
            mm_run_locked cloud mm_tools_fix cloud "$@"
            return
            ;;
        versions|accounts)
            action="$1"
            shift
            ;;
    esac
    while [[ $# -gt 0 ]]; do
        case "$action:$1" in
            all:--check|accounts:--check) verify=1 ;;
            accounts:--json) json=1 ;;
            *)
                mm_error 'Usage: mm cloud [--check] | versions | accounts [--check] [--json] | update <name>|--all [--force] | fix <name>'
                return 64
                ;;
        esac
        shift
    done

    if [[ "$json" -eq 1 ]]; then
        # shellcheck disable=SC2034
        MM_RECORD=1
        mm_cloud_accounts "$verify" >/dev/null || rc=$?
        mm_json_lines all
        printf '\n'
        return "$rc"
    fi
    if [[ "$action" != 'accounts' ]]; then
        mm_section 'CLOUD CLIS'
        mm_tools_show cloud || rc=$?
    fi
    if [[ "$action" != 'versions' ]]; then
        mm_section 'CLOUD ACCOUNTS'
        mm_cloud_accounts "$verify" || rc=1
    fi
    return "$rc"
}

# Keys and login files on this Mac. No name or value is printed.
mm_cloud_security_lines() {
    local credentials="${AWS_SHARED_CREDENTIALS_FILE:-$HOME/.aws/credentials}"
    local count file mode open='' seen=0

    if [[ -f "$credentials" ]]; then
        # Temporary keys come with a session token and expire by themselves.
        count="$(awk '
            function done() { if (secret && !token) n++; secret = token = 0 }
            /^[[:space:]]*\[/ { done() }
            /^[[:space:]]*aws_secret_access_key[[:space:]]*=[[:space:]]*[^[:space:]]/ { secret = 1 }
            /^[[:space:]]*aws_session_token[[:space:]]*=[[:space:]]*[^[:space:]]/ { token = 1 }
            END { done(); print n + 0 }
        ' "$credentials")"
        if [[ "$count" -gt 0 ]]; then
            mm_line_warn 'AWS keys' "$count permanent in plain text"
            mm_hint 'Prefer temporary access: aws configure sso'
            mm_raise_state 1
        else
            mm_line_ok 'AWS keys' 'none permanent in plain text'
        fi
    fi

    for file in "$credentials" "$HOME/.azure/msal_token_cache.json" "$HOME/.kube/config" "$HOME/.docker/config.json" \
        "$HOME/.config/gh/hosts.yml" "$HOME/.config/stripe/config.toml" "$HOME/.terraform.d/credentials.tfrc.json" \
        "$HOME/.config/gcloud/credentials.db" "$HOME/.config/gcloud/application_default_credentials.json"; do
        [[ -f "$file" ]] || continue
        seen=1
        mode="$(ls -ldL "$file")"
        [[ "$mode" != ????r* && "$mode" != ???????r* ]] || open+=" ~${file#"$HOME"}"
    done
    if [[ -n "$open" ]]; then
        mm_line_warn 'Cloud logins' 'readable by other accounts of this Mac'
        mm_hint "chmod 600$open"
        mm_raise_state 1
    elif [[ "$seen" -eq 1 ]]; then
        mm_line_ok 'Cloud logins' 'private to you'
    fi
}
