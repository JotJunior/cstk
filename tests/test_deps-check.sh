#!/bin/sh
# test_deps-check.sh — cobre
# plugins/cstk/skills/execute-task/scripts/deps-check.sh (issue #311).
#
# As fixtures de lockfile sao recortes dos formatos reais conferidos em
# 2026-12-24 (gerados por npm 11, pnpm 12, uv 0.13, cargo e go, ou baixados
# de repositorios publicos para yarn, poetry, pdm, bundler, composer e
# pipenv). Nenhum cenario usa rede.

TESTS_ROOT="${TESTS_ROOT:-$(cd "$(dirname "$0")" && pwd)}"
REPO_ROOT="${REPO_ROOT:-$(cd "$TESTS_ROOT/.." && pwd)}"
. "$TESTS_ROOT/lib/harness.sh"

SCRIPT="$REPO_ROOT/plugins/cstk/skills/execute-task/scripts/deps-check.sh"

R="" # raiz do repositorio do cenario

# _repo -> repositorio git vazio em $TMPDIR_TEST/r (identidade local).
_repo() {
  R="$TMPDIR_TEST/r"
  mkdir -p "$R"
  git -C "$R" init -q
  git -C "$R" config user.email t@example.invalid
  git -C "$R" config user.name t
  git -C "$R" config commit.gpgsign false
}

_commit() {
  git -C "$R" add -A
  git -C "$R" commit -q --allow-empty -m "${1:-c}"
}

_pkg_json_with_deps() {
  printf '{"name":"sample","version":"1.0.0","dependencies":{"left-pad":"1.3.0"}}\n' > "$1"
}

_expect_exit() {
  [ "$_CAPTURED_EXIT" = "$1" ] || { _fail "exit" "esperado $1, obtido $_CAPTURED_EXIT"; return 1; }
}

# ==== lockfile ====

scenario_lockfile_versionado_ok() {
  _repo
  _pkg_json_with_deps "$R/package.json"
  printf '{"lockfileVersion":3,"packages":{}}\n' > "$R/package-lock.json"
  _commit
  capture "$SCRIPT" lockfile --root "$R"
  _expect_exit 0 || return 1
  assert_stdout_contains 'DEPS|lockfile|ok|package.json|package-lock.json' || return 1
  assert_stdout_contains 'DEPS|lockfile|summary|ok=1|missing=0|untracked=0|allowlisted=0' || return 1
}

scenario_lockfile_ausente_exit_1() {
  _repo
  _pkg_json_with_deps "$R/package.json"
  _commit
  capture "$SCRIPT" lockfile --root "$R"
  _expect_exit 1 || return 1
  assert_stdout_contains 'DEPS|lockfile|missing|package.json|-' || return 1
  assert_stdout_contains 'missing=1' || return 1
}

scenario_lockfile_fora_do_git_e_untracked() {
  _repo
  _pkg_json_with_deps "$R/package.json"
  printf 'package-lock.json\n' > "$R/.gitignore"
  _commit
  printf '{"lockfileVersion":3,"packages":{}}\n' > "$R/package-lock.json"
  capture "$SCRIPT" lockfile --root "$R"
  _expect_exit 1 || return 1
  assert_stdout_contains 'DEPS|lockfile|untracked|package.json|package-lock.json' || return 1
}

scenario_lockfile_de_workspace_no_diretorio_acima() {
  _repo
  mkdir -p "$R/apps/web"
  _pkg_json_with_deps "$R/package.json"
  _pkg_json_with_deps "$R/apps/web/package.json"
  printf 'lockfileVersion: 9.0\n' > "$R/pnpm-lock.yaml"
  _commit
  capture "$SCRIPT" lockfile --root "$R"
  _expect_exit 0 || return 1
  assert_stdout_contains 'DEPS|lockfile|ok|apps/web/package.json|pnpm-lock.yaml' || return 1
  assert_stdout_contains 'ok=2' || return 1
}

scenario_manifest_sem_dependencia_nao_e_cobrado() {
  _repo
  printf '{"name":"x","scripts":{"t":"true"},"dependencies":{}}\n' > "$R/package.json"
  mkdir -p "$R/py1" "$R/py2" "$R/rs" "$R/gomod"
  printf '[tool.ruff]\nline-length = 100\n' > "$R/py1/pyproject.toml"
  printf '[project]\nname = "x"\ndependencies = []\n' > "$R/py2/pyproject.toml"
  printf '[package]\nname = "x"\nversion = "0.1.0"\n' > "$R/rs/Cargo.toml"
  printf 'module example.test/x\n\ngo 1.22\n' > "$R/gomod/go.mod"
  _commit
  capture "$SCRIPT" lockfile --root "$R"
  _expect_exit 0 || return 1
  assert_stdout_contains 'DEPS|lockfile|summary|ok=0|missing=0|untracked=0|allowlisted=0' || return 1
}

scenario_cada_ecossistema_ok_com_lockfile_e_missing_sem() {
  _repo
  mkdir -p "$R/py" "$R/pipenv" "$R/go" "$R/rs" "$R/rb" "$R/php"
  printf '[project]\nname = "x"\ndependencies = [\n    "idna==3.10",\n]\n' > "$R/py/pyproject.toml"
  printf '[packages]\nrequests = "*"\n' > "$R/pipenv/Pipfile"
  printf 'module example.test/x\n\ngo 1.22\n\nrequire golang.org/x/text v0.21.0\n' > "$R/go/go.mod"
  printf '[package]\nname = "x"\nversion = "0.1.0"\n\n[dependencies]\nitoa = "=1.0.11"\n' > "$R/rs/Cargo.toml"
  printf 'source "https://rubygems.org"\ngem "rake"\n' > "$R/rb/Gemfile"
  printf '{"require":{"monolog/monolog":"^3.0"}}\n' > "$R/php/composer.json"
  _commit
  capture "$SCRIPT" lockfile --root "$R"
  _expect_exit 1 || return 1
  assert_stdout_contains 'missing=6' || return 1
  for _m in py/pyproject.toml pipenv/Pipfile go/go.mod rs/Cargo.toml rb/Gemfile php/composer.json; do
    assert_stdout_contains "DEPS|lockfile|missing|$_m|-" || return 1
  done

  : > "$R/py/uv.lock"; : > "$R/pipenv/Pipfile.lock"; : > "$R/go/go.sum"
  : > "$R/rs/Cargo.lock"; : > "$R/rb/Gemfile.lock"; : > "$R/php/composer.lock"
  _commit
  capture "$SCRIPT" lockfile --root "$R"
  _expect_exit 0 || return 1
  assert_stdout_contains 'ok=6|missing=0' || return 1
  assert_stdout_contains 'DEPS|lockfile|ok|py/pyproject.toml|py/uv.lock' || return 1
  assert_stdout_contains 'DEPS|lockfile|ok|go/go.mod|go/go.sum' || return 1
}

scenario_poetry_e_grupos_contam_como_dependencia() {
  _repo
  mkdir -p "$R/a" "$R/b"
  printf '[tool.poetry.dependencies]\npython = "^3.11"\n' > "$R/a/pyproject.toml"
  printf '[project]\nname = "x"\n\n[dependency-groups]\ndev = ["pytest"]\n' > "$R/b/pyproject.toml"
  _commit
  capture "$SCRIPT" lockfile --root "$R"
  _expect_exit 1 || return 1
  assert_stdout_contains 'missing=2' || return 1
}

scenario_arquivo_de_excecao_libera_pelo_glob() {
  _repo
  mkdir -p "$R/libs/a" "$R/apps/b" "$R/.claude"
  _pkg_json_with_deps "$R/libs/a/package.json"
  _pkg_json_with_deps "$R/apps/b/package.json"
  printf '# biblioteca publicada\nlockfile libs/*\n' > "$R/.claude/deps-check-allow"
  _commit
  capture "$SCRIPT" lockfile --root "$R"
  _expect_exit 1 || return 1
  assert_stdout_contains 'DEPS|lockfile|allowlisted|libs/a/package.json|-' || return 1
  assert_stdout_contains 'DEPS|lockfile|missing|apps/b/package.json|-' || return 1
  assert_stdout_contains 'missing=1|untracked=0|allowlisted=1' || return 1

  printf '* apps/*\n' >> "$R/.claude/deps-check-allow"
  capture "$SCRIPT" lockfile --root "$R"
  _expect_exit 0 || return 1
  assert_stdout_contains 'allowlisted=2' || return 1
}

scenario_node_modules_e_vendor_ficam_de_fora() {
  _repo
  mkdir -p "$R/node_modules/x" "$R/vendor/y"
  _pkg_json_with_deps "$R/node_modules/x/package.json"
  printf '{"require":{"a/b":"1.0"}}\n' > "$R/vendor/y/composer.json"
  _commit
  capture "$SCRIPT" lockfile --root "$R"
  _expect_exit 0 || return 1
  assert_stdout_not_contains 'node_modules' || return 1
  assert_stdout_not_contains 'vendor' || return 1
}

scenario_fora_do_git_existir_conta_como_ok() {
  mkdir -p "$TMPDIR_TEST/plain/sub"
  _pkg_json_with_deps "$TMPDIR_TEST/plain/package.json"
  : > "$TMPDIR_TEST/plain/yarn.lock"
  _pkg_json_with_deps "$TMPDIR_TEST/plain/sub/package.json"
  # GIT_CEILING_DIRECTORIES impede o git de subir ate um repositorio acima.
  GIT_CEILING_DIRECTORIES="$TMPDIR_TEST" capture "$SCRIPT" lockfile --root "$TMPDIR_TEST/plain"
  _expect_exit 0 || return 1
  assert_stdout_contains 'DEPS|lockfile|ok|package.json|yarn.lock' || return 1
  assert_stderr_contains 'fora de um repositorio git' || return 1
}

scenario_lockfile_changed_so_cobra_o_que_a_tarefa_tocou() {
  _repo
  mkdir -p "$R/old" "$R/svc" "$R/withlock"
  _pkg_json_with_deps "$R/old/package.json"
  _pkg_json_with_deps "$R/svc/package.json"
  _pkg_json_with_deps "$R/withlock/package.json"
  printf '{"lockfileVersion":3,"packages":{}}\n' > "$R/withlock/package-lock.json"
  _commit
  # Nada mudou: nenhum manifest e cobrado, mesmo os dois sem lockfile.
  capture "$SCRIPT" lockfile --root "$R" --changed
  _expect_exit 0 || return 1
  assert_stdout_contains 'DEPS|lockfile|summary|ok=0|missing=0|untracked=0|allowlisted=0' || return 1

  # A tarefa mexe em svc/package.json, no lockfile de withlock/ e cria new/.
  printf '{"name":"sample","dependencies":{"left-pad":"1.3.0","once":"1.4.0"}}\n' > "$R/svc/package.json"
  printf '{"lockfileVersion":3,"packages":{"node_modules/once":{"version":"1.4.0"}}}\n' > "$R/withlock/package-lock.json"
  mkdir -p "$R/new"
  printf 'module example.test/n\n\nrequire golang.org/x/text v0.21.0\n' > "$R/new/go.mod"
  capture "$SCRIPT" lockfile --root "$R" --changed
  _expect_exit 1 || return 1
  assert_stdout_contains 'DEPS|lockfile|missing|svc/package.json|-' || return 1
  assert_stdout_contains 'DEPS|lockfile|missing|new/go.mod|-' || return 1
  assert_stdout_contains 'DEPS|lockfile|ok|withlock/package.json|withlock/package-lock.json' || return 1
  assert_stdout_not_contains 'old/package.json' || return 1
  assert_stdout_contains 'ok=1|missing=2' || return 1

  # Sem --changed, o manifest antigo tambem aparece.
  capture "$SCRIPT" lockfile --root "$R"
  assert_stdout_contains 'DEPS|lockfile|missing|old/package.json|-' || return 1
}

scenario_lockfile_changed_com_merge_base_e_fora_do_git() {
  _repo
  _commit base
  git -C "$R" branch -M main
  git -C "$R" checkout -q -b feat
  _pkg_json_with_deps "$R/package.json"
  _commit feat
  capture "$SCRIPT" lockfile --root "$R" --changed
  _expect_exit 0 || return 1
  capture "$SCRIPT" lockfile --root "$R" --changed --merge-base main
  _expect_exit 1 || return 1
  assert_stdout_contains 'DEPS|lockfile|missing|package.json|-' || return 1
  capture "$SCRIPT" lockfile --root "$R" --changed --base nao-existe
  _expect_exit 2 || return 1
  mkdir -p "$TMPDIR_TEST/plain"
  GIT_CEILING_DIRECTORIES="$TMPDIR_TEST" capture "$SCRIPT" lockfile --root "$TMPDIR_TEST/plain" --changed
  _expect_exit 2 || return 1
}

# ==== diff ====

_npm_lock_v3() {
  # $1 arquivo  $2 versao de left-pad  $3 bloco extra (ou vazio)
  cat > "$1" <<EOF
{
  "name": "sample",
  "version": "1.0.0",
  "lockfileVersion": 3,
  "requires": true,
  "packages": {
    "": {
      "name": "sample",
      "version": "1.0.0",
      "dependencies": { "left-pad": "$2" }
    },
    "apps/web": {
      "name": "web",
      "version": "9.9.9"
    },
    "node_modules/web": {
      "resolved": "apps/web",
      "link": true
    },
    "node_modules/@types/node": {
      "version": "22.10.0",
      "resolved": "https://registry.npmjs.org/@types/node/-/node-22.10.0.tgz"
    },$3
    "node_modules/left-pad": {
      "version": "$2",
      "resolved": "https://registry.npmjs.org/left-pad/-/left-pad-$2.tgz"
    }
  }
}
EOF
}

scenario_diff_npm_v3_added_updated_removed() {
  _repo
  _npm_lock_v3 "$R/package-lock.json" 1.2.0 '
    "node_modules/once": { "version": "1.4.0" },'
  _commit
  _npm_lock_v3 "$R/package-lock.json" 1.3.0 '
    "node_modules/a/node_modules/wrappy": { "version": "1.0.2" },'
  capture "$SCRIPT" diff --root "$R"
  _expect_exit 0 || return 1
  assert_stdout_contains 'DEPS|diff|updated|package-lock.json|left-pad|1.2.0|1.3.0' || return 1
  assert_stdout_contains 'DEPS|diff|added|package-lock.json|wrappy|-|1.0.2' || return 1
  assert_stdout_contains 'DEPS|diff|removed|package-lock.json|once|1.4.0|-' || return 1
  assert_stdout_not_contains '|web|' || return 1
  assert_stdout_not_contains '@types/node' || return 1
  assert_stdout_contains 'DEPS|diff|summary|lockfiles=1|added=1|updated=1|removed=1|unparsed=0' || return 1
}

scenario_diff_npm_v1() {
  _repo
  printf '{"lockfileVersion":1,"dependencies":{"once":{"version":"1.3.0","requires":{"wrappy":"1"},"dependencies":{"wrappy":{"version":"1.0.1"}}}}}\n' > "$R/package-lock.json"
  _commit
  printf '{"lockfileVersion":1,"dependencies":{"once":{"version":"1.4.0","requires":{"wrappy":"1"},"dependencies":{"wrappy":{"version":"1.0.1"}}}}}\n' > "$R/package-lock.json"
  capture "$SCRIPT" diff --root "$R"
  assert_stdout_contains 'DEPS|diff|updated|package-lock.json|once|1.3.0|1.4.0' || return 1
  assert_stdout_contains 'added=0|updated=1|removed=0' || return 1
}

scenario_diff_duas_versoes_do_mesmo_pacote() {
  _repo
  _npm_lock_v3 "$R/package-lock.json" 1.3.0 '
    "node_modules/wrappy": { "version": "1.0.1" },'
  _commit
  _npm_lock_v3 "$R/package-lock.json" 1.3.0 '
    "node_modules/wrappy": { "version": "1.0.1" },
    "node_modules/a/node_modules/wrappy": { "version": "1.0.2" },'
  capture "$SCRIPT" diff --root "$R"
  assert_stdout_contains 'DEPS|diff|updated|package-lock.json|wrappy|1.0.1|1.0.1,1.0.2' || return 1
}

scenario_diff_pnpm_v9() {
  _repo
  cat > "$R/pnpm-lock.yaml" <<'EOF'
lockfileVersion: '9.0'

importers:

  .:
    dependencies:
      left-pad:
        specifier: 1.2.0
        version: 1.2.0

packages:

  '@types/node@22.10.0':
    resolution: {integrity: sha512-XC70}

  left-pad@1.2.0:
    resolution: {integrity: sha512-XI5M}
    deprecated: use String.prototype.padStart()

snapshots:

  '@types/node@22.10.0':
    dependencies:
      undici-types: 6.20.0

  left-pad@1.2.0: {}
EOF
  _commit
  sed -e 's/left-pad@1\.2\.0/left-pad@1.3.0/' -e "s/'@types\/node@22\.10\.0'/'@types\/node@22.10.1(peer@1.0.0)'/" \
    "$R/pnpm-lock.yaml" > "$R/pnpm-lock.yaml.new" && mv "$R/pnpm-lock.yaml.new" "$R/pnpm-lock.yaml"
  capture "$SCRIPT" diff --root "$R"
  assert_stdout_contains 'DEPS|diff|updated|pnpm-lock.yaml|left-pad|1.2.0|1.3.0' || return 1
  assert_stdout_contains 'DEPS|diff|updated|pnpm-lock.yaml|@types/node|22.10.0|22.10.1' || return 1
  # `undici-types` so aparece em snapshots, que nao e a secao lida.
  assert_stdout_not_contains 'undici-types' || return 1
  assert_stdout_contains 'updated=2' || return 1
}

scenario_diff_yarn_v1_e_berry() {
  _repo
  mkdir -p "$R/v1" "$R/berry"
  cat > "$R/v1/yarn.lock" <<'EOF'
# THIS IS AN AUTOGENERATED FILE. DO NOT EDIT THIS FILE DIRECTLY.
# yarn lockfile v1


"@ampproject/remapping@^2.1.0", "@ampproject/remapping@^2.2.0":
  version "2.2.0"
  resolved "https://registry.yarnpkg.com/@ampproject/remapping/-/remapping-2.2.0.tgz#aaaa"
  dependencies:
    "@jridgewell/gen-mapping" "^0.3.5"

once@^1.3.0:
  version "1.3.0"
  resolved "https://registry.yarnpkg.com/once/-/once-1.3.0.tgz#bbbb"
EOF
  cat > "$R/berry/yarn.lock" <<'EOF'
# This file is generated by running "yarn install" inside your project.

__metadata:
  version: 10
  cacheKey: 10

"@algolia/autocomplete-core@npm:1.17.8":
  version: 1.17.8
  resolution: "@algolia/autocomplete-core@npm:1.17.8"
  dependencies:
    "@algolia/autocomplete-shared": "npm:1.17.8"
  languageName: node
  linkType: hard

"root@workspace:.":
  version: 0.0.0-use.local
  resolution: "root@workspace:."
  languageName: unknown
  linkType: soft
EOF
  _commit
  sed -e 's/version "2\.2\.0"/version "2.3.0"/' "$R/v1/yarn.lock" > "$R/v1/y" && mv "$R/v1/y" "$R/v1/yarn.lock"
  sed -e 's/1\.17\.8/1.17.9/g' -e 's/0\.0\.0-use\.local/0.0.1-use.local/' "$R/berry/yarn.lock" > "$R/berry/y" && mv "$R/berry/y" "$R/berry/yarn.lock"
  capture "$SCRIPT" diff --root "$R"
  assert_stdout_contains 'DEPS|diff|updated|v1/yarn.lock|@ampproject/remapping|2.2.0|2.3.0' || return 1
  assert_stdout_contains 'DEPS|diff|updated|berry/yarn.lock|@algolia/autocomplete-core|1.17.8|1.17.9' || return 1
  assert_stdout_not_contains '|root|' || return 1
  assert_stdout_not_contains 'gen-mapping' || return 1
  assert_stdout_contains 'lockfiles=2|added=0|updated=2|removed=0|unparsed=0' || return 1
}

scenario_diff_uv_lock_pula_o_proprio_projeto() {
  _repo
  cat > "$R/uv.lock" <<'EOF'
version = 1
revision = 5
requires-python = ">=3.11"

[[package]]
name = "idna"
version = "3.9"
source = { registry = "https://pypi.org/simple" }
sdist = { url = "https://files.pythonhosted.org/packages/idna-3.9.tar.gz", hash = "sha256:aa", size = 1 }

[[package]]
name = "sample"
version = "0.1.0"
source = { virtual = "." }
dependencies = [
    { name = "idna" },
]

[package.metadata]
requires-dist = [
    { name = "idna", specifier = "==3.9" },
]
EOF
  _commit
  sed -e 's/3\.9/3.10/g' -e 's/version = "0\.1\.0"/version = "0.2.0"/' "$R/uv.lock" > "$R/u" && mv "$R/u" "$R/uv.lock"
  capture "$SCRIPT" diff --root "$R"
  assert_stdout_contains 'DEPS|diff|updated|uv.lock|idna|3.9|3.10' || return 1
  assert_stdout_not_contains '|sample|' || return 1
  assert_stdout_contains 'updated=1' || return 1
}

scenario_diff_cargo_lock_pula_crate_local() {
  _repo
  cat > "$R/Cargo.lock" <<'EOF'
# This file is automatically @generated by Cargo.
# It is not intended for manual editing.
version = 4

[[package]]
name = "cfg-if"
version = "1.0.0"
source = "registry+https://github.com/rust-lang/crates.io-index"
checksum = "baf1"

[[package]]
name = "sample"
version = "0.1.0"
dependencies = [
 "cfg-if",
]
EOF
  _commit
  cat >> "$R/Cargo.lock" <<'EOF'

[[package]]
name = "itoa"
version = "1.0.11"
source = "registry+https://github.com/rust-lang/crates.io-index"
checksum = "49f1"
EOF
  sed -e 's/^version = "0\.1\.0"/version = "0.2.0"/' "$R/Cargo.lock" > "$R/c" && mv "$R/c" "$R/Cargo.lock"
  capture "$SCRIPT" diff --root "$R"
  assert_stdout_contains 'DEPS|diff|added|Cargo.lock|itoa|-|1.0.11' || return 1
  assert_stdout_not_contains '|sample|' || return 1
  assert_stdout_contains 'added=1|updated=0' || return 1
}

scenario_diff_poetry_e_pdm_ignoram_subtabelas() {
  _repo
  mkdir -p "$R/po" "$R/pd"
  cat > "$R/po/poetry.lock" <<'EOF'
# This file is automatically @generated by Poetry 2.5.1 and should not be changed by hand.

[[package]]
name = "anyio"
version = "4.15.0"
description = "High-level concurrency"
optional = false
files = [
    {file = "anyio-4.15.0-py3-none-any.whl", hash = "sha256:61"},
]

[package.dependencies]
idna = ">=2.8"
typing_extensions = {version = ">=4.16.0", markers = "python_version < \"3.15\""}

[package.extras]
trio = ["trio (>=0.32.0)"]
EOF
  cat > "$R/pd/pdm.lock" <<'EOF'
# This file is @generated by PDM.

[metadata]
groups = ["default"]
lock_version = "4.5.1"

[[package]]
name = "anyio"
version = "4.13.0"
requires_python = ">=3.10"
summary = "High-level concurrency"
dependencies = [
    "idna>=2.8",
]
EOF
  _commit
  sed -e 's/4\.15\.0/4.15.1/g' "$R/po/poetry.lock" > "$R/po/p" && mv "$R/po/p" "$R/po/poetry.lock"
  sed -e 's/4\.13\.0/4.13.1/' "$R/pd/pdm.lock" > "$R/pd/p" && mv "$R/pd/p" "$R/pd/pdm.lock"
  capture "$SCRIPT" diff --root "$R"
  assert_stdout_contains 'DEPS|diff|updated|po/poetry.lock|anyio|4.15.0|4.15.1' || return 1
  assert_stdout_contains 'DEPS|diff|updated|pd/pdm.lock|anyio|4.13.0|4.13.1' || return 1
  assert_stdout_not_contains 'typing_extensions' || return 1
  assert_stdout_contains 'updated=2' || return 1
}

scenario_diff_go_mod_e_go_sum() {
  _repo
  cat > "$R/go.mod" <<'EOF'
module example.test/sample

go 1.22

require (
	github.com/google/uuid v1.5.0 // indirect
	golang.org/x/text v0.21.0
)

require github.com/pkg/errors v0.9.1
EOF
  printf 'github.com/google/uuid v1.5.0 h1:aaaa=\n' > "$R/go.sum"
  _commit
  sed -e 's/uuid v1\.5\.0/uuid v1.6.0/' -e 's/errors v0\.9\.1/errors v0.9.2/' "$R/go.mod" > "$R/g" && mv "$R/g" "$R/go.mod"
  printf 'github.com/google/uuid v1.6.0 h1:bbbb=\n' > "$R/go.sum"
  capture "$SCRIPT" diff --root "$R"
  assert_stdout_contains 'DEPS|diff|updated|go.mod|github.com/google/uuid|v1.5.0|v1.6.0' || return 1
  assert_stdout_contains 'DEPS|diff|updated|go.mod|github.com/pkg/errors|v0.9.1|v0.9.2' || return 1
  # go.sum mudou junto com o go.mod: nao vira unparsed nem conta como lockfile.
  assert_stdout_contains 'lockfiles=1|added=0|updated=2|removed=0|unparsed=0' || return 1

  _commit
  printf 'github.com/google/uuid v1.6.0 h1:cccc=\n' > "$R/go.sum"
  capture "$SCRIPT" diff --root "$R"
  assert_stdout_contains 'DEPS|diff|unparsed|go.sum|-|-|-' || return 1
  assert_stdout_contains 'unparsed=1' || return 1
}

scenario_diff_gemfile_lock() {
  _repo
  cat > "$R/Gemfile.lock" <<'EOF'
PATH
  remote: .
  specs:
    mygem (0.1.0)
      rake (>= 13.0)

GEM
  remote: https://rubygems.org/
  specs:
    nio4r (2.7.3)
    rake (13.2.0)
    websocket-driver (0.7.6)
      websocket-extensions (>= 0.1.0)

PLATFORMS
  ruby

DEPENDENCIES
  mygem!
  rake (~> 13.0)

BUNDLED WITH
   2.5.0
EOF
  _commit
  sed -e 's/rake (13\.2\.0)/rake (13.2.1)/' -e 's/mygem (0\.1\.0)/mygem (0.2.0)/' "$R/Gemfile.lock" > "$R/g" && mv "$R/g" "$R/Gemfile.lock"
  capture "$SCRIPT" diff --root "$R"
  assert_stdout_contains 'DEPS|diff|updated|Gemfile.lock|rake|13.2.0|13.2.1' || return 1
  assert_stdout_not_contains 'mygem' || return 1
  assert_stdout_not_contains 'websocket-extensions' || return 1
  assert_stdout_contains 'updated=1' || return 1
}

scenario_diff_composer_e_pipfile_lock() {
  _repo
  printf '{"packages":[{"name":"composer/ca-bundle","version":"1.6.1"}],"packages-dev":[{"name":"phpstan/phpstan","version":"1.12.33"}]}\n' > "$R/composer.lock"
  printf '{"_meta":{},"default":{"distlib":{"hashes":["sha256:ca"],"version":"==0.4.3"}},"develop":{"alabaster":{"version":"==1.0.0"}}}\n' > "$R/Pipfile.lock"
  _commit
  printf '{"packages":[{"name":"composer/ca-bundle","version":"1.6.2"}],"packages-dev":[]}\n' > "$R/composer.lock"
  printf '{"_meta":{},"default":{"distlib":{"hashes":["sha256:cf"],"version":"==0.4.4"}},"develop":{"alabaster":{"version":"==1.0.0"}}}\n' > "$R/Pipfile.lock"
  capture "$SCRIPT" diff --root "$R"
  assert_stdout_contains 'DEPS|diff|updated|composer.lock|composer/ca-bundle|1.6.1|1.6.2' || return 1
  assert_stdout_contains 'DEPS|diff|removed|composer.lock|phpstan/phpstan|1.12.33|-' || return 1
  assert_stdout_contains 'DEPS|diff|updated|Pipfile.lock|distlib|0.4.3|0.4.4' || return 1
  assert_stdout_not_contains 'alabaster' || return 1
}

scenario_diff_formato_nao_lido_vira_unparsed() {
  _repo
  printf '{"lockfileVersion":1}\n' > "$R/bun.lock"
  printf 'isto nao e um lockfile do pnpm\n' > "$R/pnpm-lock.yaml"
  _commit
  printf '{"lockfileVersion":2}\n' > "$R/bun.lock"
  printf 'continua sem ser\n' > "$R/pnpm-lock.yaml"
  capture "$SCRIPT" diff --root "$R"
  _expect_exit 0 || return 1
  assert_stdout_contains 'DEPS|diff|unparsed|bun.lock|-|-|-' || return 1
  assert_stdout_contains 'DEPS|diff|unparsed|pnpm-lock.yaml|-|-|-' || return 1
  assert_stdout_contains 'lockfiles=2|added=0|updated=0|removed=0|unparsed=2' || return 1
}

scenario_diff_lockfile_novo_e_lockfile_apagado() {
  _repo
  printf '{"packages":[{"name":"a/b","version":"1.0.0"}]}\n' > "$R/composer.lock"
  _commit
  rm "$R/composer.lock"
  _npm_lock_v3 "$R/package-lock.json" 1.3.0 ''
  capture "$SCRIPT" diff --root "$R"
  assert_stdout_contains 'DEPS|diff|removed|composer.lock|a/b|1.0.0|-' || return 1
  assert_stdout_contains 'DEPS|diff|added|package-lock.json|left-pad|-|1.3.0' || return 1
  assert_stdout_contains 'DEPS|diff|added|package-lock.json|@types/node|-|22.10.0' || return 1
  assert_stdout_contains 'lockfiles=2|added=2|updated=0|removed=1|unparsed=0' || return 1
}

scenario_diff_sem_mudanca_resumo_zerado() {
  _repo
  _npm_lock_v3 "$R/package-lock.json" 1.3.0 ''
  _commit
  capture "$SCRIPT" diff --root "$R"
  _expect_exit 0 || return 1
  [ "$_CAPTURED_STDOUT" = 'DEPS|diff|summary|lockfiles=0|added=0|updated=0|removed=0|unparsed=0' ] \
    || { _fail "stdout" "esperado so o resumo zerado"; return 1; }
}

scenario_diff_merge_base_pega_a_feature_inteira() {
  _repo
  _npm_lock_v3 "$R/package-lock.json" 1.1.0 ''
  _commit base
  git -C "$R" branch -M main
  git -C "$R" checkout -q -b feat
  _npm_lock_v3 "$R/package-lock.json" 1.2.0 ''
  _commit um
  _npm_lock_v3 "$R/package-lock.json" 1.3.0 ''
  _commit dois
  # Contra o HEAD nada mudou; contra o ancestral comum com main, sim.
  capture "$SCRIPT" diff --root "$R"
  assert_stdout_contains 'lockfiles=0' || return 1
  capture "$SCRIPT" diff --root "$R" --merge-base main
  assert_stdout_contains 'DEPS|diff|updated|package-lock.json|left-pad|1.1.0|1.3.0' || return 1
  capture "$SCRIPT" diff --root "$R" --base main
  assert_stdout_contains 'DEPS|diff|updated|package-lock.json|left-pad|1.1.0|1.3.0' || return 1
}

scenario_diff_raiz_em_subdiretorio_do_repositorio() {
  _repo
  mkdir -p "$R/svc" "$R/other"
  _npm_lock_v3 "$R/svc/package-lock.json" 1.2.0 ''
  _npm_lock_v3 "$R/other/package-lock.json" 1.2.0 ''
  _commit
  _npm_lock_v3 "$R/svc/package-lock.json" 1.3.0 ''
  _npm_lock_v3 "$R/other/package-lock.json" 1.3.0 ''
  capture "$SCRIPT" diff --root "$R/svc"
  assert_stdout_contains 'DEPS|diff|updated|package-lock.json|left-pad|1.2.0|1.3.0' || return 1
  assert_stdout_not_contains 'other/' || return 1
  assert_stdout_contains 'lockfiles=1' || return 1
}

scenario_diff_sem_jq_json_vira_unparsed() {
  _repo
  _npm_lock_v3 "$R/package-lock.json" 1.2.0 ''
  _commit
  _npm_lock_v3 "$R/package-lock.json" 1.3.0 ''
  # PATH so com o que o script usa, menos o jq.
  _bin="$TMPDIR_TEST/bin"
  mkdir -p "$_bin"
  for _t in sh git grep sort sed awk find mktemp rm cp cmp tail cat dirname; do
    _p=$(command -v "$_t") || { _error "prereq" "$_t ausente"; return 2; }
    ln -s "$_p" "$_bin/$_t"
  done
  PATH="$_bin" capture "$SCRIPT" diff --root "$R"
  _expect_exit 0 || return 1
  assert_stdout_contains 'DEPS|diff|unparsed|package-lock.json|-|-|-' || return 1
}

scenario_diff_referencia_invalida_e_fora_do_git() {
  _repo
  _commit
  capture "$SCRIPT" diff --root "$R" --base nao-existe
  _expect_exit 2 || return 1
  assert_stderr_contains 'referencia invalida' || return 1
  capture "$SCRIPT" diff --root "$R" --base --output=/tmp/x
  _expect_exit 2 || return 1
  capture "$SCRIPT" diff --root "$R" --base HEAD --merge-base main
  _expect_exit 2 || return 1
  assert_stderr_contains 'mutuamente exclusivos' || return 1
  mkdir -p "$TMPDIR_TEST/plain"
  GIT_CEILING_DIRECTORIES="$TMPDIR_TEST" capture "$SCRIPT" diff --root "$TMPDIR_TEST/plain"
  _expect_exit 2 || return 1
  assert_stderr_contains 'exige um repositorio git' || return 1
}

# ==== min-age ====

scenario_min_age_npm() {
  _repo
  : > "$R/package-lock.json"
  _commit
  capture "$SCRIPT" min-age --root "$R"
  _expect_exit 0 || return 1
  assert_stdout_contains 'DEPS|min-age|not-configured|npm|package-lock.json|-|-' || return 1

  printf 'registry=https://registry.npmjs.org/\nmin-release-age=7\n' > "$R/.npmrc"
  capture "$SCRIPT" min-age --root "$R"
  assert_stdout_contains 'DEPS|min-age|configured|npm|package-lock.json|.npmrc|7 days' || return 1

  printf 'min-release-age=3\n' > "$R/.npmrc"
  capture "$SCRIPT" min-age --root "$R"
  assert_stdout_contains 'DEPS|min-age|below|npm|package-lock.json|.npmrc|3 days' || return 1
  capture "$SCRIPT" min-age --root "$R" --min-days 2
  assert_stdout_contains 'DEPS|min-age|configured|npm|package-lock.json|.npmrc|3 days' || return 1
}

scenario_min_age_npmrc_ao_lado_do_lockfile() {
  _repo
  mkdir -p "$R/panel"
  : > "$R/panel/package-lock.json"
  printf 'min-release-age=10\n' > "$R/.npmrc"
  _commit
  capture "$SCRIPT" min-age --root "$R"
  # O .npmrc da raiz nao vale para o lockfile de panel/.
  assert_stdout_contains 'DEPS|min-age|not-configured|npm|panel/package-lock.json|-|-' || return 1
  printf 'min-release-age=10\n' > "$R/panel/.npmrc"
  capture "$SCRIPT" min-age --root "$R"
  assert_stdout_contains 'DEPS|min-age|configured|npm|panel/package-lock.json|panel/.npmrc|10 days' || return 1
}

scenario_min_age_pnpm_em_minutos() {
  _repo
  : > "$R/pnpm-lock.yaml"
  _commit
  capture "$SCRIPT" min-age --root "$R"
  assert_stdout_contains 'DEPS|min-age|not-configured|pnpm|pnpm-lock.yaml|-|-' || return 1
  printf 'packages:\n  - apps/*\nminimumReleaseAge: 10080\n' > "$R/pnpm-workspace.yaml"
  capture "$SCRIPT" min-age --root "$R"
  assert_stdout_contains 'DEPS|min-age|configured|pnpm|pnpm-lock.yaml|pnpm-workspace.yaml|10080 minutes' || return 1
  printf 'minimumReleaseAge: 1440 # um dia\n' > "$R/pnpm-workspace.yaml"
  capture "$SCRIPT" min-age --root "$R"
  assert_stdout_contains 'DEPS|min-age|below|pnpm|pnpm-lock.yaml|pnpm-workspace.yaml|1440 minutes' || return 1
}

scenario_min_age_uv() {
  _repo
  : > "$R/uv.lock"
  printf '[project]\nname = "x"\n\n[tool.ruff]\nexclude-newer = "nao conta"\n' > "$R/pyproject.toml"
  _commit
  capture "$SCRIPT" min-age --root "$R"
  assert_stdout_contains 'DEPS|min-age|not-configured|uv|uv.lock|-|-' || return 1

  printf '[project]\nname = "x"\n\n[tool.uv]\nexclude-newer = "7 days"\n' > "$R/pyproject.toml"
  capture "$SCRIPT" min-age --root "$R"
  assert_stdout_contains 'DEPS|min-age|configured|uv|uv.lock|pyproject.toml|7 days' || return 1

  printf '[tool.uv]\nexclude-newer = "P3D"\n' > "$R/pyproject.toml"
  capture "$SCRIPT" min-age --root "$R"
  assert_stdout_contains 'DEPS|min-age|below|uv|uv.lock|pyproject.toml|P3D' || return 1

  # Data fixa: configurado, sem comparacao com --min-days.
  printf '[tool.uv]\nexclude-newer = "2026-01-01T00:00:00Z"\n' > "$R/pyproject.toml"
  capture "$SCRIPT" min-age --root "$R"
  assert_stdout_contains 'DEPS|min-age|configured|uv|uv.lock|pyproject.toml|2026-01-01T00:00:00Z' || return 1

  # uv.toml vence o pyproject.toml.
  printf 'exclude-newer = "14 days"\n\n[pip]\nexclude-newer = "1 day"\n' > "$R/uv.toml"
  capture "$SCRIPT" min-age --root "$R"
  assert_stdout_contains 'DEPS|min-age|configured|uv|uv.lock|uv.toml|14 days' || return 1
}

scenario_min_age_gerenciador_sem_chave_conferida() {
  _repo
  mkdir -p "$R/a" "$R/b" "$R/c"
  : > "$R/a/yarn.lock"; : > "$R/b/Cargo.lock"; : > "$R/c/go.sum"; : > "$R/c/go.mod"
  _commit
  capture "$SCRIPT" min-age --root "$R"
  _expect_exit 0 || return 1
  assert_stdout_contains 'DEPS|min-age|not-checked|yarn|a/yarn.lock|-|-' || return 1
  assert_stdout_contains 'DEPS|min-age|not-checked|cargo|b/Cargo.lock|-|-' || return 1
  assert_stdout_contains 'DEPS|min-age|not-checked|go|c/go.sum|-|-' || return 1
  assert_stdout_contains 'DEPS|min-age|summary|configured=0|below=0|not-configured=0|not-checked=3' || return 1
}

# ==== uso ====

scenario_uso_incorreto_exit_2() {
  capture "$SCRIPT"
  _expect_exit 2 || return 1
  capture "$SCRIPT" nao-existe
  _expect_exit 2 || return 1
  capture "$SCRIPT" lockfile --root "$TMPDIR_TEST/nao-existe"
  _expect_exit 2 || return 1
  capture "$SCRIPT" lockfile --flag-desconhecida
  _expect_exit 2 || return 1
  capture "$SCRIPT" min-age --root "$TMPDIR_TEST" --min-days sete
  _expect_exit 2 || return 1
  capture "$SCRIPT" lockfile --root
  _expect_exit 2 || return 1
}

scenario_nao_escreve_no_projeto() {
  _repo
  _pkg_json_with_deps "$R/package.json"
  _npm_lock_v3 "$R/package-lock.json" 1.2.0 ''
  _commit
  _npm_lock_v3 "$R/package-lock.json" 1.3.0 ''
  _before=$(git -C "$R" status --porcelain)
  capture "$SCRIPT" lockfile --root "$R"
  capture "$SCRIPT" diff --root "$R"
  capture "$SCRIPT" min-age --root "$R"
  _after=$(git -C "$R" status --porcelain)
  [ "$_before" = "$_after" ] || { _fail "side-effect" "o script alterou o repositorio do projeto"; return 1; }
  assert_no_side_effect || return 1
}

# ==== integracao nas skills (texto) ====

scenario_skills_chamam_o_script() {
  _ex="$REPO_ROOT/plugins/cstk/skills/execute-task/SKILL.md"
  _rv="$REPO_ROOT/plugins/cstk/skills/review-task/SKILL.md"
  for _needle in \
    '### 6.3 Dependencias' \
    'skills/execute-task/scripts/deps-check.sh' \
    'lockfile --root . --changed' \
    '.claude/deps-check-allow' \
    'nao e achado por si' \
    'checagem de dependencias nao rodou'; do
    grep -qF -- "$_needle" "$_ex" || { _fail "execute-task" "SKILL.md sem: $_needle"; return 1; }
  done
  for _needle in \
    '### 4.11 Dependencias da feature' \
    'skills/execute-task/scripts/deps-check.sh' \
    '--merge-base "$DEFAULT"' \
    'deps-lockfile' \
    'nao e achado por si' \
    'ausencia de' \
    '## Dependencias'; do
    grep -qF -- "$_needle" "$_rv" || { _fail "review-task" "SKILL.md sem: $_needle"; return 1; }
  done
  # Os comandos citados na prosa existem no script, com as flags citadas.
  _repo
  _commit
  capture "$SCRIPT" lockfile --root "$R" --changed
  _expect_exit 0 || return 1
  capture "$SCRIPT" diff --root "$R" --merge-base HEAD
  _expect_exit 0 || return 1
  capture "$SCRIPT" min-age --root "$R"
  _expect_exit 0 || return 1
}

run_all_scenarios
