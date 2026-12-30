#!/usr/bin/env bats

load helpers/test_helper

fake_cli() {
    mkdir -p "$(dirname "$1")"
    printf '#!/usr/bin/env bash\nprintf "%%s\\n" "%s $*" >> "$MM_MOCK_LOG"\n%s\n' "$(basename "$1")" "$2" > "$1"
    chmod +x "$1"
}

setup() {
    mm_test_setup
    touch "$MM_MOCK_LOADED_DIR/io.mm.daily"
    unset AWS_PROFILE AWS_DEFAULT_PROFILE AWS_ACCESS_KEY_ID AWS_CONFIG_FILE AWS_SHARED_CREDENTIALS_FILE AZURE_CONFIG_DIR
    unset GH_TOKEN GITHUB_TOKEN GH_CONFIG_DIR KUBECONFIG DOCKER_CONFIG DOCKER_CONTEXT CLOUDSDK_CONFIG
    unset CLOUDSDK_ACTIVE_CONFIG_NAME CLOUDSDK_CORE_PROJECT
    root="$BATS_TEST_TMPDIR/opt"
    bin="$root/bin"
    mkdir -p "$bin"
    fake_cli "$root/aws-cli/aws" 'echo "aws-cli/2.17.58 Python/3.12.6 Darwin/25.6.0"'
    fake_cli "$root/Cellar/azure-cli/2.90.0/bin/az" 'echo "azure-cli   2.90.0 *"'
    fake_cli "$root/Cellar/gh/2.108.0/bin/gh" 'echo "gh version 2.108.0 (2026-12-16)"'
    fake_cli "$root/Cellar/terraform/1.14.9/bin/terraform" 'echo "Terraform v1.14.9"'
    fake_cli "$root/OrbStack.app/Contents/MacOS/kubectl" '[[ "$1" == version ]] && echo "Client Version: v1.33.9"'
    ln -s "$root/aws-cli/aws" "$root/Cellar/azure-cli/2.90.0/bin/az" "$root/Cellar/gh/2.108.0/bin/gh" \
        "$root/Cellar/terraform/1.14.9/bin/terraform" "$root/OrbStack.app/Contents/MacOS/kubectl" "$bin/"
    # Trimmed from real `brew info` output. One untrusted formula hides all the others.
    cat > "$bin/brew" <<'MOCK'
#!/usr/bin/env bash
printf 'brew %s\n' "$*" >> "$MM_MOCK_LOG"
[[ "$1" != "${MM_MOCK_BREW_FAIL:-}" ]] || exit 1
[[ "$1" == info ]] || exit 0
if [[ "$2" == --cask ]]; then
    echo '==> azure-cli (Azure CLI): 2.94.1 (Cask)'
    exit 0
fi
if [[ "$*" == *terraform* ]]; then
    echo 'Error: Refusing to load formula hashicorp/tap/terraform from untrusted tap hashicorp/tap.' >&2
    exit 1
fi
[[ "$*" != *awscli* ]] || echo '==> awscli: stable 2.44.9 (bottled), HEAD (Formula)'
[[ "$*" != *gh* ]] || echo '==> some/tap/gh: stable 2.108.0 (Formula)'
MOCK
    printf '#!/usr/bin/env bash\nexit "${MM_MOCK_PGREP:-1}"\n' > "$bin/pgrep"
    chmod +x "$bin/brew" "$bin/pgrep"
    export PATH="$bin:$PATH"
    export MM_AGENTS_PATH="$bin:$BATS_TEST_DIRNAME/fixtures/bin:/usr/bin:/bin"
}

azure_login() {
    mkdir -p "$HOME/.azure"
    # The Azure CLI writes a byte order mark.
    printf '\357\273\277{"subscriptions":[{"isDefault":false,"name":"old","tenantId":"t0","user":{"name":"x"}},{"isDefault":true,"name":"%s","tenantId":"t1","tenantDisplayName":"Contoso","user":{"name":"me@contoso.test"}}]}' "$1" \
        > "$HOME/.azure/azureProfile.json"
}

aws_profiles() {
    mkdir -p "$HOME/.aws/sso/cache"
    printf '[default]\nregion = eu-west-3\n[profile acme-prod]\nsso_account_id = 111122223333\nregion = eu-west-1\n[profile acme-nonprod]\nsso_account_id = 444455556666\n[sso-session acme]\n' > "$HOME/.aws/config"
    printf '{"accessToken":"SECRET-TOKEN","expiresAt":"%s"}' "$1" > "$HOME/.aws/sso/cache/a.json"
    printf '{"clientSecret":"x","expiresAt":"2099-01-01T00:00:00Z"}' > "$HOME/.aws/sso/cache/b.json"
}

@test "cloud versions says what is outdated and what mm cannot update" {
    run "$MM_BIN" cloud versions
    [ "$status" -eq 1 ]
    [[ "$output" == *"! AWS"*"2.17.58 → 2.44.9"*"AWSCLIV2.pkg"* ]]
    [[ "$output" == *"! Azure"*"2.90.0 → 2.94.1"*"brew fetch --cask azure-cli && brew uninstall --formula azure-cli && brew install --cask azure-cli"* ]]
    [[ "$output" == *"✓ GitHub"*"2.108.0"* ]]
    [[ "$output" == *"· Terraform"*"latest version unknown"*"brew trust --formula hashicorp/tap/terraform"* ]]
    [[ "$output" == *"✓ Kubernetes"*"1.33.9 · updated with OrbStack"* ]]
    [[ "$output" != *"ACCOUNTS"* ]]
}

@test "cloud update never runs what needs the user" {
    run "$MM_BIN" cloud update --all
    [ "$status" -eq 1 ]
    [[ "$output" == *"mm cannot update AWS by itself"* ]]
    [[ "$output" == *"mm cannot update Azure by itself"* ]]
    run "$MM_BIN" cloud update kubectl
    [[ "$output" == *"Update OrbStack instead"* ]]
    ! grep -Eq '^brew (upgrade|install|uninstall|trust)|^aws$|^az upgrade' "$MM_MOCK_LOG"
}

@test "cloud fix runs the printed steps in order and stops at a failure" {
    run "$MM_BIN" cloud fix az
    [ "$status" -eq 0 ]
    [ "$(grep -E '^brew (fetch|uninstall|install)' "$MM_MOCK_LOG" | tr '\n' ';')" = \
        'brew fetch --cask azure-cli;brew uninstall --formula azure-cli;brew install --cask azure-cli;' ]
    : > "$MM_MOCK_LOG"
    MM_MOCK_BREW_FAIL=fetch run "$MM_BIN" cloud fix az
    [ "$status" -eq 2 ]
    [[ "$output" == *"To finish in Terminal"*"brew fetch --cask azure-cli && "* ]]
    ! grep -Eq '^brew (uninstall|install)' "$MM_MOCK_LOG"
    run "$MM_BIN" cloud fix terraform
    grep -q '^brew trust --formula hashicorp/tap/terraform$' "$MM_MOCK_LOG"
}

@test "cloud fix runs nothing for a download, a current CLI, a working one or a forged cache" {
    run "$MM_BIN" cloud fix aws
    [[ "$output" == *"Nothing to run for AWS"*"AWSCLIV2.pkg"* ]]
    printf '1\ngh|GitHub|1|2|formula|gh|outdated|x|1||brew uninstall gh\n' > "$HOME/Library/Caches/mm/cloud"
    run "$MM_BIN" cloud fix gh
    [[ "$output" == *"Nothing to run for GitHub"* ]]
    MM_MOCK_PGREP=0 run "$MM_BIN" cloud fix az
    [ "$status" -eq 1 ]
    run "$MM_BIN" cloud fix
    [ "$status" -eq 64 ]
    ! grep -Eq '^brew (fetch|uninstall|install)' "$MM_MOCK_LOG"
}

@test "cloud update uses Homebrew, and skips a CLI that is working" {
    fake_cli "$root/Cellar/gh/2.108.0/bin/gh" 'echo "gh version 2.0.0"'
    MM_MOCK_PGREP=0 run "$MM_BIN" cloud update gh
    [[ "$output" == *"GitHub is running, skipped"* ]]
    ! grep -q '^brew upgrade' "$MM_MOCK_LOG"
    run "$MM_BIN" cloud update gh
    grep -q '^brew upgrade --formula gh' "$MM_MOCK_LOG"
}

@test "accounts show the Azure tenant, the AWS profile and the GitHub login" {
    azure_login 'Shop'
    aws_profiles '2026-09-01T00:00:00Z'
    mkdir -p "$HOME/.config/gh" "$HOME/.kube"
    printf 'github.com:\n    git_protocol: ssh\n    users:\n        octo:\n    user: octo\n' > "$HOME/.config/gh/hosts.yml"
    printf 'current-context: staging\n' > "$HOME/.kube/config"
    run "$MM_BIN" cloud accounts
    [ "$status" -eq 0 ]
    [[ "$output" == *"✓ Azure"*"me@contoso.test · tenant Contoso · Shop"* ]]
    [[ "$output" == *"· AWS"*"no active profile · 2 configured: acme-prod, acme-nonprod · sign-in expired 2026-09-01"* ]]
    [[ "$output" == *"✓ GitHub"*"octo · github.com"* ]]
    [[ "$output" == *"✓ Kubernetes"*"context staging"* ]]
    [[ "$output" == *"− Terraform"*"no account found"* ]]
    [[ "$output" != *"SECRET-TOKEN"* ]]
}

@test "accounts read Google Cloud, Terraform, Docker and Stripe files" {
    for name in gcloud docker stripe; do fake_cli "$bin/$name" 'echo 1.0.0'; done
    mkdir -p "$HOME/.config/gcloud/configurations" "$HOME/.config/stripe" "$HOME/.terraform.d" "$HOME/.docker"
    printf 'work' > "$HOME/.config/gcloud/active_config"
    printf '[core]\naccount = me@contoso.test\nproject = shop-prod\n[compute]\nregion = x\n' > "$HOME/.config/gcloud/configurations/config_work"
    printf '{"credentials":{"app.terraform.io":{"token":"SECRET-TOKEN"}}}' > "$HOME/.terraform.d/credentials.tfrc.json"
    printf '{"currentContext":"orbstack","auths":{"https://index.docker.io/v1/":{},"https://index.docker.io/v1/access-token":{},"ghcr.io":{}}}' > "$HOME/.docker/config.json"
    printf "color = 'on'\n[default]\ndisplay_name = 'Contoso Shop'\naccount_id = 'acct_1'\ntest_mode_api_key = 'SECRET-TOKEN'\n" > "$HOME/.config/stripe/config.toml"
    run "$MM_BIN" cloud accounts
    [[ "$output" == *"! Google Cloud"*"me@contoso.test · project shop-prod · PRODUCTION"* ]]
    [[ "$output" == *"✓ Terraform"*"signed in to app.terraform.io"* ]]
    [[ "$output" == *"✓ Docker"*"context orbstack · signed in to Docker Hub, ghcr.io"* ]]
    [[ "$output" == *"✓ Stripe"*"Contoso Shop · acct_1"* ]]
    [[ "$output" != *"SECRET-TOKEN"* ]]
}

@test "an active production account stands out, a non-production one does not" {
    azure_login 'Shop Non-Prod'
    aws_profiles '2026-12-01T00:00:00Z'
    AWS_PROFILE=acme-prod run "$MM_BIN" cloud accounts
    [[ "$output" == *"! AWS"*"profile acme-prod · account 111122223333 · eu-west-1 · signed in · PRODUCTION"* ]]
    [[ "$output" == *"✓ Azure"* ]]
    AWS_PROFILE=acme-nonprod run "$MM_BIN" cloud accounts
    [[ "$output" == *"✓ AWS"*"account 444455556666"* ]]
    [[ "$output" != *"PRODUCTION"* ]]
}

@test "services are only contacted with --check" {
    azure_login 'Shop'
    run "$MM_BIN" cloud accounts
    [ ! -s "$MM_MOCK_LOG" ]
    run "$MM_BIN" cloud accounts --check
    [ "$status" -eq 0 ]
    [[ "$output" == *"access confirmed"* ]]
    fake_cli "$root/Cellar/azure-cli/2.90.0/bin/az" 'echo TOKEN; exit 1'
    run "$MM_BIN" cloud accounts --check
    [ "$status" -eq 1 ]
    [[ "$output" == *"! Azure"*"access not confirmed"* ]]
    [[ "$output" != *"TOKEN"* ]]
}

@test "account names never reach the cache, the logs, the snapshot or an AI" {
    azure_login 'Shop'
    aws_profiles '2026-09-01T00:00:00Z'
    run "$MM_BIN" cloud
    [[ "$output" == *"Contoso"* ]]
    run "$MM_BIN" internal daily
    [[ "$output" == *"CLOUD CLIS"* ]]
    [[ "$output" != *"Contoso"* && "$output" != *"acme"* ]]
    run "$MM_BIN" status --json
    [[ "$output" == *'"label":"Cloud CLIs","detail":"2 outdated"'* ]]
    [[ "$output" != *"Contoso"* && "$output" != *"acme"* ]]
    run "$MM_BIN" ask --with claude --preview 'why?'
    [[ "$output" == *"PROBLEM Cloud CLIs: 2 outdated"* ]]
    [[ "$output" != *"Contoso"* && "$output" != *"acme"* ]]
    ! grep -rEq 'Contoso|acme' "$HOME/Library"
}

@test "accounts as JSON for the menu extra" {
    azure_login 'a|b \"c\"'
    "$MM_BIN" cloud accounts --json | python3 -c '
import json,sys
rows={r["label"]:r for r in json.load(sys.stdin)}
assert rows["Azure"]["detail"].endswith("a/b \"c\""), rows
assert rows["AWS"]["state"]=="disabled", rows'
}

@test "security flags permanent keys and open login files without naming accounts" {
    mkdir -p "$HOME/.aws"
    printf '[acme]\naws_access_key_id = AKIAX\naws_secret_access_key = S3CRET\n[temp]\naws_secret_access_key = S3CRET\naws_session_token = T\n[empty]\naws_secret_access_key =\n' > "$HOME/.aws/credentials"
    chmod 644 "$HOME/.aws/credentials"
    run "$MM_BIN" security
    [[ "$output" == *"! AWS keys"*"1 permanent in plain text"* ]]
    [[ "$output" == *"! Cloud logins"*"chmod 600 ~/.aws/credentials"* ]]
    [[ "$output" != *"acme"* && "$output" != *"S3CRET"* ]]
    chmod 600 "$HOME/.aws/credentials"
    run "$MM_BIN" security
    [[ "$output" == *"✓ Cloud logins"* ]]
}

@test "people without a cloud CLI see no cloud line, and it can be turned off" {
    "$MM_BIN" cloud versions || true
    run "$MM_BIN" status
    [[ "$output" == *"! Cloud CLIs"*"2 outdated"* ]]
    "$MM_BIN" config set check_cloud false
    run "$MM_BIN" status
    [[ "$output" != *"Cloud CLIs"* ]]
    "$MM_BIN" config set check_cloud true
    printf '1\n' > "$HOME/Library/Caches/mm/cloud"
    run "$MM_BIN" status
    [[ "$output" != *"CLOUD"* ]]
}

@test "cloud rejects unknown options" {
    run "$MM_BIN" cloud --nope
    [ "$status" -eq 64 ]
    run "$MM_BIN" cloud versions --json
    [ "$status" -eq 64 ]
}
