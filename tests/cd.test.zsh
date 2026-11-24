#!/bin/zsh
# Run with macOS's stock shell: /bin/zsh -f tests/cd.test.zsh

cd_script=${0:A:h:h}/.zsh/cd
failures=0
assert_eq() {
    if [[ $2 == "$3" ]]; then
        print -r -- "ok   - $1"
    else
        print -r -- "FAIL - $1 (expected: '$2', actual: '$3')"
        (( failures++ ))
    fi
}

tmp_dir=$(mktemp -d) || exit 1
tmp_dir=${tmp_dir:A}
trap 'builtin cd /; rm -rf -- "$tmp_dir"' EXIT
mkdir -p "$tmp_dir"/{start,Alpha,'Beta space [x]',external,-dash,abbrev/apple/banana,abbrev/apricot/berry}
touch "$tmp_dir/Beta space [x]/file.txt"
CDHISTFILE=$tmp_dir/history
builtin cd "$tmp_dir/start"
CDHIST=("$PWD") # Do not read the user's real .cdpreload.
source "$cd_script"

cd "$tmp_dir/Alpha"
assert_eq 'cd succeeds with persistence enabled' 0 "$?"
cd "$tmp_dir/Beta space [x]"
assert_eq 'paths with spaces and glob characters' "$tmp_dir/Beta space [x]" "$PWD"
expected=$(printf '%3d %s\n' 2 "$tmp_dir/start" 1 "$tmp_dir/Alpha" 0 "$PWD")
assert_eq 'listing has Bash-compatible indices and order' "$expected" "$(cd -l)"
cd -2 >/dev/null
assert_eq 'numbered jump' "$tmp_dir/start" "$PWD"
cd - >/dev/null
assert_eq 'previous directory' "$tmp_dir/Beta space [x]" "$PWD"
cd -Alpha
assert_eq 'substring jump' "$tmp_dir/Alpha" "$PWD"
cd '-[x]'
assert_eq 'substring treats glob characters literally' "$tmp_dir/Beta space [x]" "$PWD"
assert_eq 'revisiting a directory does not duplicate history' 3 "${#CDHIST}"
cd "$tmp_dir/Beta space [x]/file.txt"
assert_eq 'absolute file path goes to its parent' "$tmp_dir/Beta space [x]" "$PWD"
cd file.txt
assert_eq 'relative filename goes to its parent' "$tmp_dir/Beta space [x]" "$PWD"

before=$(cat -- "$CDHISTFILE")
cd "$tmp_dir/missing" 2>/dev/null
assert_eq 'native failure returns nonzero' 1 "$?"
cd -missing 2>/dev/null
assert_eq 'unmatched substring returns nonzero' 1 "$?"
cd -999 2>/dev/null
assert_eq 'invalid index returns nonzero' 1 "$?"
assert_eq 'failures leave the current directory unchanged' "$tmp_dir/Beta space [x]" "$PWD"
assert_eq 'failures do not rewrite persistent history' "$before" "$(cat -- "$CDHISTFILE")"
cd -00 >/dev/null
assert_eq 'zero index with leading zeroes' "$tmp_dir/Beta space [x]" "$PWD"

cd -- "$tmp_dir/-dash"
assert_eq 'native -- supports option-like paths' "$tmp_dir/-dash" "$PWD"
cd -- ../start
cd start Alpha
assert_eq 'native two-argument substitution' "$tmp_dir/Alpha" "$PWD"
ln -s "$tmp_dir/Alpha" "$tmp_dir/link"
cd -P "$tmp_dir/link"
assert_eq 'native physical-directory option' "$tmp_dir/Alpha" "$PWD"

setopt autopushd pushdignoredups pushdminus
cd "$tmp_dir/start"
assert_eq 'cd preserves AUTO_PUSHD behavior' "$tmp_dir/Alpha" "$dirstack[1]"
assert_eq 'cd preserves caller options' on "$options[pushdminus]"
hook_calls=0
test_chpwd() { (( hook_calls++ )); return 0; }
add-zsh-hook chpwd test_chpwd
builtin cd "$tmp_dir/Alpha"
assert_eq 'builtin cd updates history through the hook' "$PWD" "$CDHIST[1]"
pushd "$tmp_dir/start" >/dev/null
assert_eq 'pushd updates history' "$PWD" "$CDHIST[1]"
popd >/dev/null
assert_eq 'popd updates history' "$PWD" "$CDHIST[1]"
assert_eq 'existing directory-change hooks still run' 3 "$hook_calls"

source "$cd_script"
hook_calls=0
cd "$tmp_dir/start"
history_hooks=("${(@M)chpwd_functions:#_cdhistory_chpwd}")
assert_eq 're-sourcing does not duplicate hook registration' 1 "${#history_hooks}"
assert_eq 're-sourcing keeps other hooks' 1 "$hook_calls"

# Another shell contributes a directory to the shared history file.
CDHISTFILE="$CDHISTFILE" /bin/zsh -f -c '
    CDHIST=("$PWD")
    source "$1"
    cd "$2"
' zsh "$cd_script" "$tmp_dir/external"
cd -external
assert_eq 'history from another shell is loaded' "$tmp_dir/external" "$PWD"
assert_eq 'successful jumps persist the new current directory' "$PWD" "$(head -n 1 "$CDHISTFILE")"

cd "$tmp_dir/abbrev"
cd ++ab <<<'y'
assert_eq 'ambiguous abbreviation accepts a selection' "$tmp_dir/abbrev/apple/banana" "$PWD"
cd "$tmp_dir/abbrev"
cd ++ab <<< $'n\ny'
assert_eq 'ambiguous abbreviation can skip a match' "$tmp_dir/abbrev/apricot/berry" "$PWD"
cd "$tmp_dir/abbrev/apple"
cd ++b
assert_eq 'unambiguous relative abbreviation' "$tmp_dir/abbrev/apple/banana" "$PWD"
cd +ub
assert_eq 'absolute abbreviation works on macOS' /usr/bin "$PWD"
cd "$tmp_dir/abbrev"
cd ++zz 2>/dev/null
assert_eq 'unmatched abbreviation fails' 1 "$?"
cd ++ab <<< $'n\nn'
assert_eq 'declining all matches fails' 1 "$?"
assert_eq 'declining matches leaves directory unchanged' "$tmp_dir/abbrev" "$PWD"

# Preload expansion is literal: no eval, word splitting, or command execution.
printf '%s\n' '~/with spaces' '$HOME/another place' '$(touch should-not-exist)' > "$tmp_dir/preload"
_cdload "$tmp_dir/preload"
assert_eq 'preload expands tilde and preserves spaces' "$HOME/with spaces" "$CDHIST[1]"
assert_eq 'preload expands HOME' "$HOME/another place" "$CDHIST[2]"
assert_eq 'preload leaves shell expressions literal' '$(touch should-not-exist)' "$CDHIST[3]"
assert_eq 'preload does not execute shell expressions' '' "$(print -r -- should-not-exist(N))"

# The historical maximum is index 200, including index 0 for PWD.
CDHIST=()
for (( i = 1; i <= 210; i++ )); do
    CDHIST+=("$tmp_dir/old-$i")
done
_cdins
assert_eq 'history is bounded' 201 "${#CDHIST}"
assert_eq 'oldest history entries are dropped' "$tmp_dir/old-200" "$CDHIST[-1]"

unset CDHISTFILE
cd "$tmp_dir/start"
assert_eq 'cd succeeds without a history file' 0 "$?"
assert_eq 'history still works without persistence' "$PWD" "$CDHIST[1]"
cd
assert_eq 'cd without arguments goes home' "$HOME" "$PWD"

(( failures == 0 )) && print 'all tests passed' || print "$failures test(s) failed"
exit $(( failures > 0 ))
