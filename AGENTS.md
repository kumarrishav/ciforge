# ciforge

A Blood package (`package.blood` + `.blood` files). Run `blood guide` for syntax.
After edits: `blood check`, `blood test`, `blood build ciforge.main -o ./ciforge`, then `tests/e2e.sh`.
`std.sys.argv_command` drops stdout; use `ciforge.command` or `ciforge.run`.
