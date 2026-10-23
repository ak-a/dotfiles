#!/bin/zsh
#
# tests for .zsh/gwt being both executable and sourceable
# run: zsh tests/gwt.test.zsh

gwt_script=${0:A:h:h}/.zsh/gwt
failures=0

assert_eq() { # description expected actual
    if [[ $2 == "$3" ]]; then
        print "ok   - $1"
    else
        print "FAIL - $1\n       expected: '$2'\n       actual:   '$3'"
        (( failures++ ))
    fi
}

# build a bare repo with a default worktree and one feature worktree
tmp_dir=$(mktemp -d)
trap 'rm -rf ${tmp_dir}' EXIT
{
    git init --quiet -b main ${tmp_dir}/src
    git -C ${tmp_dir}/src commit --quiet --allow-empty -m init
    git clone --quiet --bare ${tmp_dir}/src ${tmp_dir}/repo
    echo main > ${tmp_dir}/repo/.gwt_default_branch # avoid 'git remote show origin'
    git -C ${tmp_dir}/repo worktree add --quiet ./main main
    git -C ${tmp_dir}/repo worktree add --quiet -b feature ./feature
} >/dev/null 2>&1
repo=${tmp_dir:A}/repo

# executed as a command
cd ${repo}/main
assert_eq "executed: list shows worktrees" "feature" "$(${gwt_script} list 2>/dev/null)"
assert_eq "executed: alias ls works" "feature" "$(${gwt_script} ls 2>/dev/null)"
assert_eq "executed: cd prints new directory" "${repo}/feature" "$(${gwt_script} cd feature 2>/dev/null)"
assert_eq "executed: caller directory unchanged" "${repo}/main" "${PWD}"
cd ${repo}/feature
assert_eq "executed: default prints default worktree" "${repo}/main" "$(${gwt_script} default 2>/dev/null)"
${gwt_script} nosuchcommand >/dev/null 2>&1
assert_eq "executed: unknown subcommand fails" "128" "$?"
${gwt_script} >/dev/null 2>&1
assert_eq "executed: no subcommand fails" "128" "$?"

# sourced into a shell
cd ${repo}/main
sourced_output=$(source ${gwt_script} 2>&1)
assert_eq "sourced: produces no output" "" "${sourced_output}"
assert_eq "sourced: defines gwt function" "gwt: function" \
    "$(source ${gwt_script} 2>/dev/null; whence -w gwt)"
assert_eq "sourced: gwt cd changes shell directory" "${repo}/feature" \
    "$(source ${gwt_script} 2>/dev/null; gwt cd feature >/dev/null 2>&1; print -r -- ${PWD})"

assert_eq "sourced: jira description sanitised for branch and directory" \
    "${USER}/feat-UPPI-1-Fix-foo.bar.baz. feat-UPPI-1-Fix-foo-bar-baz-" \
    "$(source ${gwt_script} 2>/dev/null; _gwt_jira_description2branch_directory feat UPPI-1 'Fix foo/bar: baz!')"

(( failures == 0 )) && print "all tests passed" || print "${failures} test(s) failed"
exit $(( failures > 0 ))
