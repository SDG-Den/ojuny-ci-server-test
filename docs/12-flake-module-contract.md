# 12 - Flake module contract

Ojuny tools find generated modules by their flake module name, not by a
directory under the template.

## Flake upstream

Every template declares its own upstream URL through `ojuny.flakeUpstream` in
its generated configuration module. Maintainers of a custom template set that
value to their own mainline repository; forks inherit it unchanged.

When non-empty, the shared configuration backend projects the value to
`/etc/ojuny/flake-upstream` as one URL followed by a newline, mode `0644`.
When empty, the file is omitted. The value is not a git remote and remains
available for plain file copies with no `.git` directory.

Tools resolve upstream as: explicit `upstream` git remote, host direct fork
parent metadata, `/etc/ojuny/flake-upstream` for the installed flake, saved
selection, then manual entry. No repository organization or template URL is
hardcoded.

`prepare-repo --upstream-url <url>` writes the value when creating a new
configuration module and preserves an existing assignment when the argument is
omitted.
