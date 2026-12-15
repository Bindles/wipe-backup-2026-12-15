# AUTH-01: `auth.v2` session envelope spec

**Status:** spec only at the time of the wipe. No code was written.

## Storage envelope

- One session key: `auth.v2`.
- Its value is one JSON string.
- Scopes are keyed by name under `scopes`.
- Shape:

```json
{
  "v": 2,
  "scopes": {
    "user": {
      "user_id": "…",
      "session_version": 1,
      "csrf": "…",
      "started_at": 0
    }
  }
}
```

- Additional authenticated scopes (for example `admin`) are separate entries under `scopes`, keyed by their scope name. They are not a shared table with a `scope` column. AUTH-01 uses per-scope tables.

## Read rules

1. Parse `auth.v2` as one JSON string.
2. If the value is missing, malformed, or has an unsupported version, fail closed. Treat the request as signed out. Never keep a partial parse.
3. Legacy flat keys map to the `user` scope.
4. All successful reads from legacy keys migrate on the next write. Writes use the `auth.v2` envelope only.

## Scope rules

- Sign-in and sign-out act on one named scope only. Other scopes in the envelope stay intact.
- Rotation snapshots the full envelope, regenerates the credential, then writes the updated envelope back. Other scopes are never dropped.
- Go `SignOut` destroys the whole session today. That must change under this spec or two scopes cannot survive a sign-out. Track it in the GSC cards.

## Test IDs

- **Unit:** U1–U17.
- **Integration:** T1–T10.
- **Cross-scope proof:** T1, T3 and T7 prove that two scopes survive sign-in and sign-out.
- Add `auth.scopes` vectors to both `conformance/vectors.json` copies and fail first in both ports.

## Implementation cards

- **C-01 to C-06** (Rust AUTH-01 session envelope).
- **GSC-00 to GSC-30** (Go parity work).
- **AUTH-11** (mail and i18n).
