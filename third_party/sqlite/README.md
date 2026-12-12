# SQLite amalgamation

`sqlite3.c` is the unmodified SQLite 3.55.0 release amalgamation.
It is compiled by the Dart `sqlite3` native asset hook.

- [Official source archive](https://sqlite.org/2026/sqlite-amalgamation-3550000.zip)
- Archive SHA3-256: `d1ae05ff834bde94ce8d795034d3727ea12fae09711b96703539ba580b824214`
- `sqlite3.c` SHA-256: `d16663a4682aed21b2e595c68d94758b94c1efba655636093cf18f12b4c1df5a`

Update the runtime version expectation in `test/database/sqlite_engine_test.dart` when replacing the amalgamation.
