#!/usr/bin/env bash
set -eu

# WARNINGS:
# - I have an aversion to shell scripting, so what's below might upset you.
# - This is gameable by an adversarial file, our string check is really stupid.
# - This might be terribly slow if your cabal.project is fairly large.

# ASSUMPTIONS:
# - requires awk, bash, and yq
# - assumes the stack.yaml is the source of truth
# - does not check for extraneous repos in cabal.project
# - assumes git repositories only
# - assumes that you use the exact same URL in stack.yaml and cabal.project, even though
#   e.g. Github normalizes URLs whether you pur ".git" at the end or not
# - extra-deps in stack.yaml only contains fields "git" and "commit"
# - this exact format (to the spacing) in cabal.project:
# source-repository-package
#   type: git
#   location: <LOCATION>
#   tag: <TAG>

FALSE=0
TRUE=1

something_missing=$FALSE

while read -r l1 && read -r l2; do
  # If there are no extra-deps, the output looks like null
  if [[ $l1 == null ]]; then
    exit 0
  fi
  if [[ $l1 =~ -[[:space:]]git:[[:space:]](.*) ]]; then
    repo=${BASH_REMATCH[1]}
  else
    echo "Expected git key first in stack.yaml, please check" >&2
    exit 1
  fi
  if [[ $l2 =~ commit:[[:space:]](.*) ]]; then
    commit=${BASH_REMATCH[1]}
  else
    echo "Expected commit key second in stack.yaml, please check" >&2
    exit 1
  fi
  # Now we're looking for the same repo+commit pair in cabal.project
  matching_commit=$(gawk -v repo=$repo -v commit=$commit '
    BEGIN { success = 0 }
    $0=="source-repository-package" {
      getline; type_line = $0;
      getline; location_line = $0;
      getline; tag_line = $0;
      if (location_line == "  location: " repo) {
        if (match(tag_line, /  tag: ([0-9a-fA-F]+)/, m)) {
          print m[1]; success = 1; exit
        } else {
          print "NO TAG"
        }
      }
    }
    END { if (!success) { print "NO REPO" } }
  ' cabal.project)
  case $matching_commit in
    "NO REPO") echo "Could not find repository ${repo} in cabal.project"; something_missing=$TRUE;;
    "NO TAG") echo "Could not find the tag for repository ${repo} in cabal.project"; something_missing=$TRUE;;
    *)
      if [ ! $matching_commit == $commit ]; then
        echo "Commit for ${repo} listed in cabal.project does not match the one in stack.yaml"
        echo "Commit in stack.yaml:    ${commit}"
        echo "Commit in cabal.project: ${matching_commit}"
        something_missing=$TRUE
      fi;;
  esac
# Note: feeding the input this way, not as a pipe, so as to run the above in the same shell,
# allowing setting the something_missing variable.  A pipe would create a subshell and not propagate
# variable assignments.
done < <(yq -y '."extra-deps"' stack.yaml)

# Note: Using a variable, rather than exiting directly whenever we encounter something missing, so
# that we can report multiple problems in one run.
if [ $something_missing = $TRUE ]; then
  exit 1
fi
