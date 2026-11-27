# Peacekeeper NNUE network verification

The Android source tree's original build script pins the active repository
network to SHA-256:

`4e65641f0a32034822d514f959a7ac101cc70491fb4dfdd4a8368a9c6e7524d8`

The successful Android build using that script necessarily passed this exact
check. Keep the repository's existing `src/default.nn` file intact; the
Android build scripts continue to require this hash and do not download or
replace model weights.

Important: the separately uploaded original-source ZIP contains a
`src/default.nn` file with SHA-256 `29b747e32c3e760af9ada91e42abc51383d9c1d9409508894fcf302d0e75c25b`. Inspecting every 16-bit value
shows that this file is entirely zero-filled. It is a placeholder, not a valid
trained NNUE, and must not be substituted for the repository model.
Another older source note mentions `13cc...`; that hash is not the working
network pin used by the successful Android workflow.
