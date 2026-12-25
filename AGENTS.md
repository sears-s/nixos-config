# AGENTS.md

## Rules

- This repo is public. Never commit secrets, keys, password hashes, or backups.
- Work on a branch and open a pull request. Never push to `main`,
  force-push, or merge unless asked.
- Don't change existing behavior or automation unless asked.
- When fixing review comments, change only what the review asked for.

## Making changes

- Make the smallest diff that does the job. Don't reformat, reorder,
  or re-indent existing code.
- Keep existing comments, commented-out code, and blank-line grouping
  unless the code they describe is removed.
- Reuse before adding. Extend an existing module or list instead of
  creating a new file or structure.
- Reuse an existing attribute block rather than opening a duplicate
  dotted path for the same parent attrset.
- Changing or refactoring existing code is fine if Sears approved it
  or it is significantly better. Name every such change in the PR
  description.
- Unrequested docs are fine only if they follow the existing
  documentation layout and make sense there.
- Suggest new automation, behavior changes, or refactors you think are
  worthwhile in a "Suggestions" section of the PR description instead
  of making them, unless asked.

## Comment style

Follow the comment style already in the repo:

- Short sentence-case phrases with no ending period, on the line above
  what they describe.
- Packages in lists get a short lowercase inline comment, like
  `jq # JSON parsing`.
- TODOs look like `# TODO: ...`. Links go on their own comment line.
- Disabled entries stay as comments instead of being deleted.
- Comment why, not what the code already says.

## Before pushing

1. Run `nix flake check --accept-flake-config`. If you couldn't run it, say so.
2. Review the whole `git diff main...HEAD`, including deleted lines.
   Revert anything not requested and not a justified, named
   improvement.
3. In the PR description, list what was requested and done; every
   change or refactor of existing code and why; every deleted comment,
   new file, and doc change; what you verified or couldn't test; and
   any suggestions.
