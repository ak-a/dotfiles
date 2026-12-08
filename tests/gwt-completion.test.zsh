#!/bin/zsh -f
# Run: /bin/zsh -f tests/gwt-completion.test.zsh
# Exercise real Tab completion without contacting GitHub or cloning anything.

zmodload zsh/zpty
zmodload zsh/zselect
gwt_script=${0:A:h:h}/.zsh/gwt
tmp_dir=$(mktemp -d) || exit 1
trap 'zpty -d gwt_test 2>/dev/null; rm -rf -- "$tmp_dir"' EXIT
failures=0

assert_eq() {
    if [[ $2 == "$3" ]]; then
        print -r -- "ok   - $1"
    else
        print -r -- "FAIL - $1 (expected: '$2', actual: '$3')"
        (( failures++ ))
    fi
}

mkdir "$tmp_dir/bin"
cat > "$tmp_dir/bin/gh" <<'GH'
#!/bin/zsh -f
[[ $1 == api && $* == *'--cache 15m'* ]] || exit 1
case "$*" in
    *'--hostname unavailable.test'*) exit 1 ;;
    *'--hostname github.com'*' user '*) print ak-a ;;
    *' user '*) print anking ;;
    *'--paginate user/orgs?'*) print -rl -- up-platform-infrastructure sample-org ;;
    *'--paginate graphql'*'owner=ak-a'*) print -rl -- dotfiles docs private-repo ;;
    *'--paginate graphql'*'owner=up-platform-infrastructure'*) print k8s-infra ;;
    *) exit 1 ;;
esac
GH
chmod +x "$tmp_dir/bin/gh"

cat > "$tmp_dir/init.zsh" <<'INIT'
PS1='test> '
autoload -Uz compinit
compinit -D
source "$GWT_TEST_SCRIPT"
zstyle ':completion:*' menu no
_gwt_test_dump() {
    print -r -- "$BUFFER" > "$GWT_TEST_DIR/buffer"
    BUFFER=''
    zle .accept-line
}
zle -N _gwt_test_dump
bindkey '^X' _gwt_test_dump
bindkey '^I' complete-word
print ready > "$GWT_TEST_DIR/ready"
INIT

export GWT_TEST_DIR=$tmp_dir GWT_TEST_SCRIPT=$gwt_script
export PATH="$tmp_dir/bin:$PATH"
zpty -b gwt_test env TERM=dumb /bin/zsh -f -i
zpty -w gwt_test "source ${(q)tmp_dir}/init.zsh"

wait_for_file() {
    local i output
    for i in {1..1000}; do
        [[ -f $1 ]] && return 0
        # Drain the terminal so the child cannot block while repainting.
        while zpty -r gwt_test output; do
            print -r -- "$output" >> "$tmp_dir/terminal"
        done
        zselect -t 1
    done
    print -r -- "timed out waiting for $1"
    cat "$tmp_dir/terminal"
    return 1
}
wait_for_file "$tmp_dir/ready" || exit 1

assert_completion() { # description input expected buffer
    rm -f "$tmp_dir/buffer"
    # ^X records and clears the buffer, so the clone command is never executed.
    zpty -w -n gwt_test "$2"$'\t\x18'
    wait_for_file "$tmp_dir/buffer" || exit 1
    assert_eq "$1" "$3" "$(< "$tmp_dir/buffer")"
}

assert_completion 'empty argument starts with HTTPS' \
    'gwt clone ' 'gwt clone https://git'
assert_completion 'host without a scheme gets HTTPS and a slash' \
    'gwt clone github.c' 'gwt clone https://github.com/'
assert_completion 'DRW host completes' \
    'gwt clone https://git.drwholdings.c' 'gwt clone https://git.drwholdings.com/'
assert_completion 'partially typed scheme completes' \
    'gwt clone https:/' 'gwt clone https://'
assert_completion 'signed-in GitHub user completes' \
    'gwt clone https://github.com/ak-' 'gwt clone https://github.com/ak-a/'
assert_completion 'organisation completes' \
    'gwt clone https://git.drwholdings.com/up-' 'gwt clone https://git.drwholdings.com/up-platform-infrastructure/'
assert_completion 'GitHub repository completes and finishes the argument' \
    'gwt clone https://github.com/ak-a/dot' 'gwt clone https://github.com/ak-a/dotfiles '
assert_completion 'DRW repository completes' \
    'gwt clone https://git.drwholdings.com/up-platform-infrastructure/k8' 'gwt clone https://git.drwholdings.com/up-platform-infrastructure/k8s-infra '
assert_completion 'private repository completes' \
    'gwt clone https://github.com/ak-a/priv' 'gwt clone https://github.com/ak-a/private-repo '
assert_completion 'full URL without a scheme gets HTTPS' \
    'gwt clone github.com/ak-a/dot' 'gwt clone https://github.com/ak-a/dotfiles '
assert_completion 'typed .git suffix is preserved' \
    'gwt clone https://github.com/ak-a/dot.git' 'gwt clone https://github.com/ak-a/dotfiles.git '
assert_completion 'API failures leave the argument intact' \
    'gwt clone https://unavailable.test/owner/repo' 'gwt clone https://unavailable.test/owner/repo'
assert_completion 'other schemes are left intact' \
    'gwt clone ssh://github.com/ak-a/dot' 'gwt clone ssh://github.com/ak-a/dot'
assert_completion 'completion only applies to the first clone argument' \
    'gwt clone https://github.com/ak-a/dotfiles second' 'gwt clone https://github.com/ak-a/dotfiles second'

(( failures == 0 )) && print 'all tests passed' || print "$failures test(s) failed"
exit $(( failures > 0 ))
